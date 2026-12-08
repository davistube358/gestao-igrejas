-- ATEND_WA_4_reverter: desfaz a ATEND_WA_4. Não apaga registro: aborta se já houver mensagem de culto/evento ou comunicado com origem/imagem.
begin;
do $r$
begin
  if to_regclass('app.church_event_messages') is null then raise exception 'ATEND_WA_4 não está aplicado'; end if;
  if exists (select 1 from app.church_event_messages) or exists (select 1 from app.atend_broadcasts where source_type is not null or image_path is not null)
     or exists (select 1 from app.atend_history where entity_type = 'event_message') then
    raise exception 'ATEND_WA_4_reverter: já há mensagens de culto/evento; mantenha a ATEND_WA_4.'; end if;

  drop function app.event_message_mark_manual(uuid, text, uuid, text, integer);
  drop function app.event_message_recipients(uuid, text, uuid);
  drop function app.event_message_send_now(uuid, text, uuid);
  drop function app.event_message_save(uuid, jsonb);
  drop function app.event_messages_list(uuid);
  drop function private.evmsg_json(app.church_event_messages);
  drop function private.evmsg_canal(uuid);
  drop function private.evmsg_source(uuid, text, uuid);
  drop function private.evmsg_need(uuid);

  -- Storage, fila, edição e lista do painel voltam ao anterior
  create or replace function private.v39_sto_pode(p_bucket text, p_name text, p_op text) returns boolean
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'storage' as $f$
  declare p text[] := storage.foldername(p_name); v_ig uuid;
    v_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  begin
    if app.current_user_account_id() is null or p is null or coalesce(array_length(p, 1), 0) < 2 or p[1] !~* v_re then return false; end if;
    v_ig := p[1]::uuid;
    if not app.can_access_storage_church(v_ig) then return false; end if;
    if p_bucket = '2gather-private' then
      if p[2] <> 'farmacia' then return false; end if;
      if p_op = 'select' then
        return private.v39_est_can_any(v_ig, array['pharmacy.prescriptions.view','pharmacy.deliveries.create','pharmacy.deliveries.complete','pharmacy.audit']);
      elsif p_op in ('insert','update') then
        return private.v39_est_can_any(v_ig, array['pharmacy.deliveries.create','pharmacy.deliveries.complete','pharmacy.prescriptions.manage']);
      end if;
      return false; -- delete
    elsif p_bucket = '2gather-media' then
      if p_op = 'select' then return true; end if;
      if p[2] = 'branding' then
        return p_op in ('insert','update') and private.has_active_profile_in_church(v_ig, array['master']);
      elsif p[2] = 'gcs' then
        return coalesce(array_length(p, 1), 0) >= 3 and p[3] ~* v_re and private.can_view_growth_group(p[3]::uuid)
          and exists (select 1 from app.growth_groups g where g.id = p[3]::uuid and g.church_id = v_ig);
      elsif p[2] = 'ministerios' then
        return true; -- a regra restritiva v39_min_media_* decide (KIDS)
      end if;
      return false;
    end if;
    return false;
  end $f$;

  create or replace function private.atend_broadcast_enqueue(p_b app.atend_broadcasts, p_k app.atend_channels, p_s app.atend_settings, p_person_id uuid) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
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
      if v_n >= coalesce(p_s.auto_max_per_person_day, 2) then v_res := 'limite_pessoa'; end if;
    end if;
    if v_res is null then
      v_body := replace(p_b.body, '{nome}', coalesce(v_name, ''));
      if not exists (select 1 from app.atend_auto_sends where church_id = p_b.church_id and contact_id = ct.id) then
        v_body := v_body || E'\n\nPara não receber mensagens automáticas, responda SAIR.'; end if;
      select * into cv from app.atend_conversations where channel_id = p_k.id and contact_id = ct.id and status <> 'closed' for update;
      if not found then
        insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic)
        values (p_b.church_id, p_k.id, ct.id, case when coalesce(p_s.ai_enabled, false) and p_k.ai_enabled then 'ai' else 'human' end, 'general') returning * into cv;
      end if;
      insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
      values (p_b.church_id, p_k.id, cv.id, 'out', 'system', 'text', left(v_body, 8000), 'pending', now() + make_interval(secs => floor(random() * 60)),
              jsonb_build_object('comunicado', p_b.id)) returning id into v_msg;
      insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id)
      values (p_b.church_id, p_k.id, 'comunicado_igreja', p_person_id, ct.id, 'bc:' || p_b.id || ':' || p_person_id, v_msg);
      v_res := 'enfileirada';
    end if;
    insert into app.atend_broadcast_recipients (broadcast_id, church_id, person_id, result, message_id) values (p_b.id, p_b.church_id, p_person_id, v_res, v_msg);
    return v_res;
  end $f$;

  create or replace function app.atend_broadcast_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_id uuid := nullif(p ->> 'id', '')::uuid; b app.atend_broadcasts;
    v_aud text := p ->> 'publico'; v_ref uuid := nullif(p ->> 'publicoRef', '')::uuid; v_when timestamptz := nullif(p ->> 'quando', '')::timestamptz;
  begin
    if length(btrim(coalesce(p ->> 'titulo', ''))) = 0 or length(btrim(coalesce(p ->> 'mensagem', ''))) = 0 then
      perform app.raise_domain_error('REQUIRED_FIELD', 'Titulo e mensagem obrigatorios'); end if;
    if char_length(p ->> 'mensagem') > 1000 or char_length(btrim(p ->> 'titulo')) > 120 then perform app.raise_domain_error('TEXT_INVALID', 'Texto longo demais'); end if;
    if v_aud not in ('gc','ministry') then v_ref := null; end if;
    perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);
    if v_when is null or v_when < now() - interval '2 minutes' then perform app.raise_domain_error('WHEN_INVALID', 'Data e hora no futuro'); end if;
    if v_id is null then
      insert into app.atend_broadcasts (church_id, title, body, audience, audience_ref, scheduled_at, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, btrim(p ->> 'titulo'), btrim(p ->> 'mensagem'), v_aud, v_ref, v_when, v_me, v_me) returning * into b;
    else
      select * into b from app.atend_broadcasts where id = v_id and church_id = p_church_id for update;
      if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
      if b.status <> 'scheduled' then perform app.raise_domain_error('BROADCAST_LOCKED', 'Comunicado ja comecou ou foi cancelado'); end if;
      update app.atend_broadcasts set title = btrim(p ->> 'titulo'), body = btrim(p ->> 'mensagem'), audience = v_aud, audience_ref = v_ref,
             scheduled_at = v_when, updated_at = now(), updated_by_user_account_id = v_me where id = b.id returning * into b;
    end if;
    perform private.atend_log(p_church_id, 'broadcast', b.id, case when v_id is null then 'created' else 'updated' end, null,
      jsonb_build_object('publico', b.audience, 'quando', b.scheduled_at));
    return jsonb_build_object('id', b.id);
  end $f$;

  create or replace function app.atend_broadcast_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((select jsonb_agg(x.j order by x.quando desc) from (
      select b.scheduled_at quando, jsonb_build_object('id', b.id, 'titulo', b.title, 'mensagem', b.body, 'publico', b.audience, 'publicoRef', b.audience_ref,
        'publicoNome', case b.audience when 'gc' then (select name from app.growth_groups where id = b.audience_ref)
                                       when 'ministry' then (select name from app.ministries where id = b.audience_ref) end,
        'quando', b.scheduled_at, 'status', b.status, 'inicio', b.started_at, 'fim', b.finished_at, 'motivoCancelamento', b.cancel_reason,
        'enfileiradas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = 'enfileirada'),
        'puladas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result <> 'enfileirada'),
        'entregues', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status in ('delivered','read')),
        'enviadas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status in ('sent','delivered','read')),
        'falhas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = 'failed')) j
        from app.atend_broadcasts b where b.church_id = p_church_id order by b.scheduled_at desc limit 100) x), '[]'::jsonb);
  end $f$;

  drop table app.church_event_messages;
  alter table app.atend_history drop constraint atend_history_entity_type_check;
  alter table app.atend_history add constraint atend_history_entity_type_check
    check (entity_type = any (array['channel','contact','conversation','message','knowledge','settings','automation','broadcast']));
  drop index app.atend_broadcasts_source_ativo_uq;
  alter table app.atend_broadcasts drop constraint atend_broadcasts_body_chk;
  alter table app.atend_broadcasts add constraint atend_broadcasts_body_check check (length(btrim(body)) > 0 and char_length(body) <= 1000);
  alter table app.atend_broadcasts drop constraint atend_broadcasts_source_chk, drop column image_path, drop column source_id, drop column source_type;
end $r$;
commit;

select to_regclass('app.church_event_messages') is null as sem_tabela,
       position('eventos' in pg_get_functiondef('private.v39_sto_pode(text,text,text)'::regprocedure)) = 0 as storage_anterior;
