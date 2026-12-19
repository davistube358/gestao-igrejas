-- KIDS_17_teste_rollback: cria a função, usa como um usuário real e desfaz tudo.
do $t$
declare k app.kids_checkins; v_uid uuid; v_r jsonb; v_n integer; v_para jsonb; v_body text; v_msg text;
begin
  -- ===== KIDS_17 · corpo: mensagem aos responsáveis de uma criança que está no Kids =====
  execute $f$
  create function app.v39_kids_message(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
  declare
    v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId', '')::uuid; m app.ministries;
    c app.kids_checkins; k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations;
    v_txt text := btrim(coalesce(p->>'texto', '')); v_crianca text; v_digits text; v_res text; v_body text; v_pause integer;
    r record; v_lista jsonb := '[]'::jsonb; v_ids uuid[]; v_env integer := 0;
  begin
    m := private.v39_kids_need(p_church_id, v_min, 'kids.checkin');
    select * into c from app.kids_checkins where id = nullif(p->>'checkinId', '')::uuid and church_id = p_church_id and ministry_id = v_min;
    if c.id is null then perform app.raise_domain_error('KIDS_CHECKIN_NOT_FOUND', 'Entrada nao encontrada'); end if;
    if c.status <> 'present' then perform app.raise_domain_error('KIDS_NOT_PRESENT', 'A crianca nao esta mais na sala'); end if;
    select coalesce(nullif(btrim(preferred_name), ''), split_part(full_name, ' ', 1)) into v_crianca from app.people where id = c.child_person_id;
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' and connection_status = 'connected'
     order by created_at limit 1;
    if p ? 'para' then
      select array_agg(x::uuid) into v_ids from jsonb_array_elements_text(p->'para') x;
      if v_ids is null then perform app.raise_domain_error('KIDS_MSG_RECIPIENT', 'Escolha quem vai receber'); end if;
      if length(v_txt) = 0 or char_length(v_txt) > 1000 then perform app.raise_domain_error('KIDS_MSG_TEXT', 'Escreva a mensagem (ate 1000 letras)'); end if;
      select ai_pause_minutes into v_pause from app.atend_settings where church_id = p_church_id;
      v_body := 'Kids · sobre ' || v_crianca || E':\n' || v_txt;
    end if;

    -- destinatários: adultos ativos da família e quem trouxe a criança
    for r in
      select pe.id, pe.full_name nome, fm.role papel, private.v39_kids_whatsapp(pe.id) fone, pe.id = c.brought_by_person_id trouxe
        from app.family_members fm join app.people pe on pe.id = fm.person_id
       where fm.church_id = p_church_id and fm.family_id = c.family_id and fm.status = 'active' and fm.role <> 'crianca'
       order by (fm.role = 'responsavel') desc, pe.full_name
    loop
      v_res := null;
      if v_ids is not null and r.id = any (v_ids) then
        v_digits := regexp_replace(coalesce(r.fone, ''), '\D', '', 'g');
        if length(v_digits) not between 10 and 13 then v_res := 'sem_telefone';
        elsif k.id is null then v_res := 'sem_canal';
        else
          if length(v_digits) <= 11 then v_digits := '55' || v_digits; end if;
          select * into ct from app.atend_contacts
           where church_id = p_church_id and private.atend_phone_keys(phone_digits) && private.atend_phone_keys(v_digits)
           order by (person_id = r.id) desc nulls last, created_at limit 1;
          if not found then
            insert into app.atend_contacts (church_id, phone_digits, person_id, link_status, link_method, linked_at)
            values (p_church_id, v_digits, r.id, 'linked', 'auto_phone', now()) returning * into ct;
          end if;
          if ct.opted_out_at is not null then v_res := 'recusou';
          else
            select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
            if not found then
              insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic)
              values (p_church_id, k.id, ct.id, 'human', 'general') returning * into cv;
            end if;
            if exists (select 1 from app.atend_messages where conversation_id = cv.id and direction = 'out' and body = v_body and created_at > now() - interval '1 minute') then
              v_res := 'repetida';
            else
              insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, author_user_account_id, msg_type, body, delivery_status, send_after, metadata)
              values (p_church_id, k.id, cv.id, 'out', 'human', v_me, 'text', v_body, 'pending', now(), jsonb_build_object('kids_checkin', c.id));
              update app.atend_conversations set ai_paused_until = now() + make_interval(mins => coalesce(v_pause, 30)), last_message_at = now(), updated_at = now() where id = cv.id;
              v_res := 'enviada'; v_env := v_env + 1;
            end if;
          end if;
        end if;
      end if;
      v_lista := v_lista || jsonb_build_object('pessoaId', r.id, 'nome', r.nome, 'papel', r.papel, 'fone', r.fone, 'trouxe', r.trouxe, 'resultado', v_res);
    end loop;

    if v_env > 0 then
      perform private.v39_kids_audit(p_church_id, 'data_change', 'kids_message', 'kids_checkins', c.id, c.child_person_id, 'minor', null,
                                     jsonb_build_object('event_id', c.event_id, 'recipients', v_env));
    end if;
    return jsonb_build_object('crianca', v_crianca, 'canal', k.id is not null, 'enviadas', v_env, 'pessoas', v_lista);
  end $b$
  $f$;
  execute 'revoke all on function app.v39_kids_message(uuid, jsonb) from public, anon';
  execute 'grant execute on function app.v39_kids_message(uuid, jsonb) to authenticated';

  -- ===== teste =====
  select * into k from app.kids_checkins where church_id in (select church_id from app.atend_channels where is_active and provider <> 'simulador' and connection_status = 'connected')
   order by checked_in_at desc limit 1;
  if k.id is null then raise exception 'FALHOU T0: sem entrada do Kids numa igreja com número conectado'; end if;
  update app.kids_checkins set status = 'present', picked_up_at = null, picked_up_by_person_id = null, picked_up_by_user_account_id = null, pickup_method = null, pickup_reason = null where id = k.id;
  select auth_user_id into v_uid from app.user_accounts where id = k.checked_in_by_user_account_id;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_uid::text, true);

  v_r := app.v39_kids_message(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', k.id));
  if jsonb_array_length(v_r->'pessoas') = 0 or (v_r->>'enviadas')::int <> 0 then raise exception 'FALHOU T1: lista %', v_r; end if;
  select jsonb_agg(x->>'pessoaId') into v_para from jsonb_array_elements(v_r->'pessoas') x where coalesce(x->>'fone', '') <> '';
  v_r := app.v39_kids_message(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', k.id, 'para', v_para, 'texto', 'Teste de mensagem'));
  if (v_r->>'enviadas')::int < 1 then raise exception 'FALHOU T2: %', (select jsonb_agg(x->>'resultado') from jsonb_array_elements(v_r->'pessoas') x); end if;
  v_n := (v_r->>'enviadas')::int;
  select body into v_body from app.atend_messages where metadata->>'kids_checkin' = k.id::text limit 1;
  v_r := app.v39_kids_message(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', k.id, 'para', v_para, 'texto', 'Teste de mensagem'));
  if (v_r->>'enviadas')::int <> 0 then raise exception 'FALHOU T3: duplo toque enviou de novo'; end if;
  begin perform app.v39_kids_message(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', k.id, 'para', v_para, 'texto', '  '));
    raise exception 'FALHOU T4: texto vazio passou'; exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  begin perform app.v39_kids_message(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', k.id));
    raise exception 'FALHOU T5: sem permissão passou'; exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_msg := sqlerrm; end;

  raise exception 'TESTE KIDS_17 CONCLUIDO (nada foi gravado): OK enviadas=% sem_acesso=[%] texto=[%]', v_n, v_msg, v_body;
end $t$;
