-- ATEND_LIMITE_TESTE_1_teste_rollback: a exceção final desfaz tudo (inclusive a mensagem de teste); nada fica gravado.
begin;
-- ATEND_LIMITE_TESTE_1 (18/12/2026): lista de pessoas de teste que não batem no limite diário de mensagens automáticas.
-- Só a pessoa do Diogo entra na lista; o limite continua valendo para todo o resto. Nenhuma outra regra muda.
alter table app.atend_settings add column auto_limit_livre uuid[] not null default '{}';
create or replace function private.atend_broadcast_enqueue(p_b app.atend_broadcasts, p_k app.atend_channels, p_s app.atend_settings, p_person_id uuid)
 returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_name text; v_digits text; v_allowed boolean; ct app.atend_contacts; cv app.atend_conversations; v_n integer; v_body text; v_msg uuid; v_res text;
  begin
    select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_name from app.people p where p.id = p_person_id and p.status = 'active' and p.anonymized_at is null;
    if not found then v_res := 'pessoa_fora'; end if;
    if v_res is null then
      select f.digits, f.allowed into v_digits, v_allowed from private.atend_person_phone(p_person_id) f;
      if v_digits is null then v_res := 'sem_telefone'; elsif not v_allowed then v_res := 'sem_permissao'; end if;
    end if;
    if v_res is null then
      select * into ct from app.atend_contacts where church_id = p_b.church_id and private.atend_phone_keys(phone_digits) && private.atend_phone_keys(v_digits)
       order by (person_id = p_person_id) desc nulls last, created_at limit 1;
      if not found then
        insert into app.atend_contacts (church_id, phone_digits, person_id, link_status, link_method, linked_at)
        values (p_b.church_id, v_digits, p_person_id, 'linked', 'auto_phone', now()) returning * into ct;
      end if;
      if ct.opted_out_at is not null then v_res := 'recusou'; end if;
    end if;
    if v_res is null then
      select count(*) into v_n from app.atend_auto_sends where church_id = p_b.church_id and person_id = p_person_id and created_at > now() - interval '24 hours';
      -- ATEND_LIMITE_TESTE_1: pessoa de teste liberada pelo Master (auto_limit_livre) não bate no limite diário
      if v_n >= coalesce(p_s.auto_max_per_person_day, 2) and not (p_person_id = any (p_s.auto_limit_livre)) then v_res := 'limite_pessoa'; end if;
    end if;
    if v_res is null then
      v_body := replace(p_b.body, '{nome}', coalesce(v_name, '')) || private.rsvp_texto(p_b);   -- CONFIRMA_1
      if not exists (select 1 from app.atend_auto_sends where church_id = p_b.church_id and contact_id = ct.id) then
        v_body := v_body || E'\n\nPara não receber mensagens automáticas, responda SAIR.'; end if;
      select * into cv from app.atend_conversations where channel_id = p_k.id and contact_id = ct.id and status <> 'closed' for update;
      if not found then
        insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic)
        values (p_b.church_id, p_k.id, ct.id, case when coalesce(p_s.ai_enabled, false) and p_k.ai_enabled then 'ai' else 'human' end, 'general') returning * into cv;
      end if;
      insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, media_ref, delivery_status, send_after, metadata)
      values (p_b.church_id, p_k.id, cv.id, 'out', 'system', case when p_b.media_kind is not null then p_b.media_kind when p_b.image_path is null then 'text' else 'image' end, left(v_body, 8000),
              case when p_b.media_path is not null then 'sto:2gather-comunicados/' || p_b.media_path when p_b.image_path is not null then 'sto:2gather-media/' || p_b.image_path end, 'pending', now() + make_interval(secs => floor(random() * 60)),
              jsonb_build_object('comunicado', p_b.id) || private.rsvp_meta(p_b)) returning id into v_msg;
      insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id)
      values (p_b.church_id, p_k.id, 'comunicado_igreja', p_person_id, ct.id, 'bc:' || p_b.id || ':' || p_person_id, v_msg);
      v_res := 'enfileirada';
    end if;
    insert into app.atend_broadcast_recipients (broadcast_id, church_id, person_id, result, message_id) values (p_b.id, p_b.church_id, p_person_id, v_res, v_msg);
    return v_res;
  end $f$;
update app.atend_settings set auto_limit_livre = array['e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid] where church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
do $t$
declare b app.atend_broadcasts; k app.atend_channels; s app.atend_settings; r1 text; r2 text;
begin
  select * into b from app.atend_broadcasts where id = '825f44e4-3a43-48ec-ad1c-54914e5898b4';
  select * into k from app.atend_channels where church_id = b.church_id limit 1;
  select * into s from app.atend_settings where church_id = b.church_id;
  if b.id is null or k.id is null or s.church_id is null then raise exception 'ATEND_LIMITE_TESTE_1: faltam dados do teste'; end if;
  if not ('e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid = any (s.auto_limit_livre)) then raise exception 'T1 FALHOU: pessoa nao entrou na lista'; end if;
  delete from app.atend_broadcast_recipients where broadcast_id = b.id and person_id = 'e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid;   -- só no teste (rollback): libera o par já usado
  r1 := private.atend_broadcast_enqueue(b, k, s, 'e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid);
  if r1 <> 'enfileirada' then raise exception 'T2 FALHOU: pessoa liberada deveria enfileirar, deu %', r1; end if;
  -- quem NAO esta na lista continua barrado pelo limite: zera a lista e repete (a pessoa ja tem 2+ envios em 24 h)
  s.auto_limit_livre := '{}';
  delete from app.atend_broadcast_recipients where broadcast_id = b.id and person_id = 'e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid;
  r2 := private.atend_broadcast_enqueue(b, k, s, 'e8a71c7a-a04c-452e-b843-9f847328ad91'::uuid);
  if r2 <> 'limite_pessoa' then raise exception 'T3 FALHOU: sem a liberacao o limite deveria valer, deu %', r2; end if;
  raise exception 'TESTE ATEND_LIMITE_TESTE_1 CONCLUIDO (nada foi gravado): liberada=%, sem liberacao=%', r1, r2;
end $t$;
