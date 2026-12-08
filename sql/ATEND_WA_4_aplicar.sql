-- ATEND_WA_4_aplicar: mensagem do culto/evento ligada aos Comunicados (imagem, público, envio programado, envio manual).
-- Rode só depois da ATEND_WA_2 aplicada e do ATEND_WA_4_teste_rollback passar. Corpo idêntico ao do teste.
-- Não depende da ATEND_WA_3 (pode vir antes ou depois dela).
begin;
do $a$
begin
  if to_regclass('app.atend_broadcasts') is null then raise exception 'ATEND_WA_4: aplique antes a ATEND_WA_2'; end if;
  if to_regclass('app.church_event_messages') is not null then raise exception 'ATEND_WA_4 já está aplicado'; end if;
  -- ═══ ATEND_WA_4: mensagem do culto/evento ligada aos Comunicados (08/12/2026) ═══
  -- Na v38 o evento tinha "Mensagem para os membros" (imagem, texto, público, envio programado). Na v39 esses campos
  -- não eram gravados. Agora: o conteúdo fica em app.church_event_messages; o envio programado vira um Comunicado
  -- (app.atend_broadcasts) ligado ao evento, com a imagem e as mesmas travas da fila (janela, limites, SAIR, chave geral).
  -- Quem administra cultos e eventos (worship.create) edita a mensagem; o módulo Mensagens vê e pode cancelar o Comunicado.

  -- 1) comunicado: origem (culto/evento) e imagem; o texto pode ficar vazio quando há imagem
  alter table app.atend_broadcasts
    add column source_type text check (source_type in ('church_event','worship_service')),
    add column source_id uuid,
    add column image_path text check (image_path is null or image_path ~ '^[0-9a-f-]{36}/eventos/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$'),
    add constraint atend_broadcasts_source_chk check ((source_type is null) = (source_id is null));
  execute (select format('alter table app.atend_broadcasts drop constraint %I', conname) from pg_constraint
            where conrelid = 'app.atend_broadcasts'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%char_length(body)%');
  alter table app.atend_broadcasts add constraint atend_broadcasts_body_chk
    check (char_length(body) <= 1000 and (length(btrim(body)) > 0 or image_path is not null));
  create unique index atend_broadcasts_source_ativo_uq on app.atend_broadcasts (source_type, source_id) where status in ('scheduled','sending');

  alter table app.atend_history drop constraint atend_history_entity_type_check;
  alter table app.atend_history add constraint atend_history_entity_type_check
    check (entity_type = any (array['channel','contact','conversation','message','knowledge','settings','automation','broadcast','event_message']));

  -- 2) conteúdo da mensagem do culto/evento (uma por culto/evento; nada é apagado: editar troca o conteúdo e fica no histórico)
  create table app.church_event_messages (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    source_type text not null check (source_type in ('church_event','worship_service')),
    source_id uuid not null,
    body text not null default '' check (char_length(body) <= 1000),
    image_path text check (image_path is null or image_path ~ '^[0-9a-f-]{36}/eventos/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$'),
    audience text not null default 'members' check (audience in ('all','members','visitors','gc','ministry')),
    audience_ref uuid,
    broadcast_id uuid references app.atend_broadcasts(id),
    manual_sent_at timestamptz, manual_sent_by_user_account_id uuid references app.user_accounts(id),
    manual_mode text check (manual_mode in ('lista','um_a_um')), manual_count integer check (manual_count >= 0),
    created_by_user_account_id uuid references app.user_accounts(id), updated_by_user_account_id uuid references app.user_accounts(id),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    unique (source_type, source_id),
    check ((audience in ('gc','ministry')) = (audience_ref is not null))
  );
  create index church_event_messages_church_idx on app.church_event_messages (church_id, updated_at desc);
  alter table app.church_event_messages enable row level security;
  revoke all on app.church_event_messages from public, anon, authenticated;

  -- 3) imagem da mensagem no Storage: 2gather-media/<igreja>/eventos/<culto ou evento>/<arquivo>
  --    (igual à regra atual + a pasta "eventos": grava quem administra cultos e eventos, só na pasta de um culto/evento da igreja)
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
      elsif p[2] = 'eventos' then
        return p_op in ('insert','update') and coalesce(array_length(p, 1), 0) >= 3 and p[3] ~* v_re
          and private.v39_pode(v_ig, 'worship.create')
          and (exists (select 1 from app.church_events e where e.id = p[3]::uuid and e.church_id = v_ig)
               or exists (select 1 from app.worship_services w where w.id = p[3]::uuid and w.church_id = v_ig));
      end if;
      return false;
    end if;
    return false;
  end $f$;

  -- 4) envio de uma pessoa do comunicado: igual à ATEND_WA_2, agora com a imagem (a Edge assina o link na hora de enviar)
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
      insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, media_ref, delivery_status, send_after, metadata)
      values (p_b.church_id, p_k.id, cv.id, 'out', 'system', case when p_b.image_path is null then 'text' else 'image' end, left(v_body, 8000),
              case when p_b.image_path is not null then 'sto:2gather-media/' || p_b.image_path end, 'pending', now() + make_interval(secs => floor(random() * 60)),
              jsonb_build_object('comunicado', p_b.id)) returning id into v_msg;
      insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id)
      values (p_b.church_id, p_k.id, 'comunicado_igreja', p_person_id, ct.id, 'bc:' || p_b.id || ':' || p_person_id, v_msg);
      v_res := 'enfileirada';
    end if;
    insert into app.atend_broadcast_recipients (broadcast_id, church_id, person_id, result, message_id) values (p_b.id, p_b.church_id, p_person_id, v_res, v_msg);
    return v_res;
  end $f$;

  -- 5) comunicado vindo de um culto/evento só se edita pela tela do evento (o módulo Mensagens pode cancelar)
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
      if b.source_type is not null then perform app.raise_domain_error('BROADCAST_FROM_EVENT', 'Este comunicado vem de um culto/evento: edite pela tela do evento'); end if;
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
        'origem', case when b.source_type is not null then jsonb_build_object('tipo', b.source_type, 'id', b.source_id) end, 'imagem', b.image_path is not null,
        'enfileiradas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = 'enfileirada'),
        'puladas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result <> 'enfileirada'),
        'entregues', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status in ('delivered','read')),
        'enviadas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status in ('sent','delivered','read')),
        'falhas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = 'failed')) j
        from app.atend_broadcasts b where b.church_id = p_church_id order by b.scheduled_at desc limit 100) x), '[]'::jsonb);
  end $f$;

  -- 6) RPCs da mensagem do culto/evento (permissão: administrar cultos e eventos, a mesma de salvar o evento)
  create or replace function private.evmsg_need(p_church_id uuid) returns uuid
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v uuid := app.current_user_account_id();
  begin
    if v is null then raise exception 'PERMISSION_DENIED: usuario nao autenticado'; end if;
    if p_church_id is null or not private.v39_pode(p_church_id, 'worship.create') then
      raise exception 'PERMISSION_DENIED: sem permissao para administrar cultos e eventos'; end if;
    return v;
  end $f$;

  -- confere que o culto/evento é da igreja e devolve o título
  create or replace function private.evmsg_source(p_church_id uuid, p_type text, p_id uuid) returns text
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v text;
  begin
    if p_type = 'church_event' then
      select coalesce(nullif(btrim(name), ''), 'Evento') into v from app.church_events where id = p_id and church_id = p_church_id;
    elsif p_type = 'worship_service' then
      select coalesce(nullif(btrim(title), ''), nullif(btrim(theme), ''), 'Culto') into v from app.worship_services where id = p_id and church_id = p_church_id;
    else
      perform app.raise_domain_error('SOURCE_INVALID', 'Origem invalida');
    end if;
    if v is null then perform app.raise_domain_error('NOT_FOUND', 'Culto ou evento nao encontrado'); end if;
    return v;
  end $f$;

  create or replace function private.evmsg_canal(p_church_id uuid) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select jsonb_build_object(
      'numeroConectado', exists (select 1 from app.atend_channels k where k.church_id = p_church_id and k.is_active
                                   and k.provider <> 'simulador' and k.connection_status = 'connected'),
      'pausada', coalesce((select (to_jsonb(s) ->> 'auto_paused')::boolean from app.atend_settings s where s.church_id = p_church_id), false),
      'filaLigada', coalesce((select c.ativo from private.atend_cfg c limit 1), false))
  $f$;

  create or replace function private.evmsg_json(m app.church_event_messages) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select jsonb_build_object('origem', m.source_type, 'id', m.source_id, 'texto', m.body, 'imagem', m.image_path,
      'publico', m.audience, 'publicoRef', m.audience_ref,
      'publicoNome', case m.audience when 'gc' then (select name from app.growth_groups where id = m.audience_ref)
                                     when 'ministry' then (select name from app.ministries where id = m.audience_ref) end,
      'programado', (select jsonb_build_object('id', b.id, 'quando', b.scheduled_at, 'status', b.status, 'inicio', b.started_at, 'fim', b.finished_at,
          'motivoCancelamento', b.cancel_reason,
          'enfileiradas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = 'enfileirada'),
          'puladas', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result <> 'enfileirada'),
          'enviadas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages x on x.id = r.message_id
                        where r.broadcast_id = b.id and x.delivery_status in ('sent','delivered','read')),
          'falhas', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages x on x.id = r.message_id
                      where r.broadcast_id = b.id and x.delivery_status = 'failed'))
        from app.atend_broadcasts b where b.id = m.broadcast_id),
      'manual', case when m.manual_sent_at is not null then jsonb_build_object('em', m.manual_sent_at, 'modo', m.manual_mode, 'quantidade', m.manual_count) end,
      'atualizado', m.updated_at)
  $f$;

  create or replace function app.event_messages_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.evmsg_need(p_church_id);
  begin
    return private.evmsg_canal(p_church_id) || jsonb_build_object('itens', coalesce((
      select jsonb_agg(private.evmsg_json(m) order by m.updated_at desc)
        from app.church_event_messages m where m.church_id = p_church_id and m.updated_at > now() - interval '400 days'), '[]'::jsonb));
  end $f$;

  -- p: {origem, id, texto, imagem (ausente = mantém, '' = tira, caminho = nova), publico, publicoRef, programar, quando}
  create or replace function app.event_message_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.evmsg_need(p_church_id);
    v_type text := p ->> 'origem'; v_src uuid := nullif(p ->> 'id', '')::uuid; v_title text;
    v_body text := coalesce(btrim(p ->> 'texto'), ''); v_aud text := coalesce(nullif(p ->> 'publico', ''), 'members');
    v_ref uuid := nullif(p ->> 'publicoRef', '')::uuid; v_prog boolean := coalesce((p ->> 'programar')::boolean, false);
    v_when timestamptz := nullif(p ->> 'quando', '')::timestamptz;
    v_img text; m app.church_event_messages; b app.atend_broadcasts; v_novo boolean := false; v_acao text;
  begin
    if v_src is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Culto ou evento obrigatorio'); end if;
    v_title := left(private.evmsg_source(p_church_id, v_type, v_src), 120);
    if char_length(v_body) > 1000 then perform app.raise_domain_error('TEXT_INVALID', 'Texto longo demais (ate 1000 caracteres)'); end if;
    if v_aud not in ('gc','ministry') then v_ref := null; end if;
    perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);
    select * into m from app.church_event_messages where source_type = v_type and source_id = v_src for update;
    if m.id is not null and m.church_id <> p_church_id then perform app.raise_domain_error('NOT_FOUND', 'Culto ou evento nao encontrado'); end if;
    if p ? 'imagem' then
      v_img := nullif(btrim(p ->> 'imagem'), '');
      if v_img is not null then
        if v_img !~ ('^' || p_church_id::text || '/eventos/' || v_src::text || '/[A-Za-z0-9._-]{1,80}$') then
          perform app.raise_domain_error('IMAGE_INVALID', 'Imagem fora da pasta do evento'); end if;
        if not exists (select 1 from storage.objects o where o.bucket_id = '2gather-media' and o.name = v_img) then
          perform app.raise_domain_error('IMAGE_NOT_FOUND', 'Imagem nao encontrada; envie de novo'); end if;
      end if;
    else
      v_img := m.image_path;
    end if;
    if v_prog and v_body = '' and v_img is null then
      perform app.raise_domain_error('REQUIRED_FIELD', 'Escreva o texto ou escolha uma imagem para a mensagem'); end if;

    if m.id is null then
      if v_body = '' and v_img is null then  -- nada para guardar
        return jsonb_build_object('ok', true, 'acao', null, 'mensagem', null) || private.evmsg_canal(p_church_id);
      end if;
      insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, audience_ref,
                                             created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_me, v_me) returning * into m;
      v_novo := true;
    else
      update app.church_event_messages set body = v_body, image_path = v_img, audience = v_aud, audience_ref = v_ref,
             updated_at = now(), updated_by_user_account_id = v_me where id = m.id returning * into m;
    end if;

    if m.broadcast_id is not null then select * into b from app.atend_broadcasts where id = m.broadcast_id for update; end if;
    if v_prog then
      if v_when is null or v_when < now() - interval '2 minutes' then
        perform app.raise_domain_error('WHEN_INVALID', 'Informe data e hora do envio no futuro'); end if;
      if b.id is not null and b.status = 'scheduled' then
        update app.atend_broadcasts set title = v_title, body = v_body, image_path = v_img, audience = v_aud, audience_ref = v_ref,
               scheduled_at = v_when, updated_at = now(), updated_by_user_account_id = v_me where id = b.id returning * into b;
        v_acao := 'reprogramado';
      elsif b.id is not null and b.status = 'sending' then
        v_acao := 'enviando';  -- já está saindo: o que mudou não vale para este envio
      else
        insert into app.atend_broadcasts (church_id, title, body, audience, audience_ref, scheduled_at, source_type, source_id, image_path,
                                          created_by_user_account_id, updated_by_user_account_id)
        values (p_church_id, v_title, v_body, v_aud, v_ref, v_when, v_type, v_src, v_img, v_me, v_me) returning * into b;
        update app.church_event_messages set broadcast_id = b.id where id = m.id returning * into m;
        v_acao := 'programado';
      end if;
      if v_acao <> 'enviando' then
        perform private.atend_log(p_church_id, 'broadcast', b.id, case v_acao when 'programado' then 'created' else 'updated' end, null,
          jsonb_build_object('publico', b.audience, 'quando', b.scheduled_at, 'origem', v_type, 'evento', v_src, 'imagem', b.image_path is not null));
      end if;
    elsif b.id is not null and b.status in ('scheduled','sending') then
      update app.atend_broadcasts set status = 'cancelled', cancelled_at = now(), cancel_reason = 'Envio programado desligado na tela do evento',
             cancelled_by_user_account_id = v_me, updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
      update app.atend_messages set delivery_status = 'cancelled', error = 'comunicado cancelado'
       where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text;
      perform private.atend_log(p_church_id, 'broadcast', b.id, 'cancelled', 'Envio programado desligado na tela do evento',
        jsonb_build_object('origem', v_type, 'evento', v_src));
      v_acao := 'cancelado';
    end if;
    perform private.atend_log(p_church_id, 'event_message', m.id, case when v_novo then 'created' else 'updated' end, null,
      jsonb_build_object('origem', v_type, 'evento', v_src, 'imagem', m.image_path is not null, 'publico', m.audience, 'envio', v_acao));
    return jsonb_build_object('ok', true, 'acao', v_acao, 'mensagem', private.evmsg_json(m)) || private.evmsg_canal(p_church_id);
  end $f$;

  -- "Enviar agora pelo número da igreja": o Comunicado do evento passa para agora (mesmas travas; sai em lotes)
  create or replace function app.event_message_send_now(p_church_id uuid, p_origem text, p_id uuid) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); m app.church_event_messages;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    select * into m from app.church_event_messages where source_type = p_origem and source_id = p_id and church_id = p_church_id;
    if m.id is null or (m.body = '' and m.image_path is null) then
      perform app.raise_domain_error('REQUIRED_FIELD', 'Salve o texto ou a imagem da mensagem antes de enviar'); end if;
    if not (private.evmsg_canal(p_church_id) ->> 'numeroConectado')::boolean then
      perform app.raise_domain_error('NO_CHANNEL', 'Nenhum numero de WhatsApp conectado no modulo Atendimento'); end if;
    return app.event_message_save(p_church_id, jsonb_build_object('origem', p_origem, 'id', p_id, 'texto', m.body,
      'publico', m.audience, 'publicoRef', m.audience_ref, 'programar', true, 'quando', now()));
  end $f$;

  -- lista para o envio um a um (só quem autorizou contato, tem telefone e não pediu SAIR); a consulta fica no histórico
  create or replace function app.event_message_recipients(p_church_id uuid, p_origem text, p_id uuid) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); m app.church_event_messages; v jsonb; v_tot integer;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    select * into m from app.church_event_messages where source_type = p_origem and source_id = p_id and church_id = p_church_id;
    if m.id is null then perform app.raise_domain_error('NOT_FOUND', 'Salve a mensagem do evento antes'); end if;
    with g as (select x.pid, f.digits, f.allowed from private.atend_broadcast_people(p_church_id, m.audience, m.audience_ref) x(pid)
                 left join lateral private.atend_person_phone(x.pid) f on true)
    select jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.full_name, 'apelido', p.preferred_name, 'fone', g.digits) order by p.full_name),
           (select count(*) from g)
      into v, v_tot
      from g join app.people p on p.id = g.pid
     where g.digits is not null and g.allowed
       and not exists (select 1 from app.atend_contacts ct where ct.church_id = p_church_id and ct.opted_out_at is not null
                         and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(g.digits));
    perform private.atend_log(p_church_id, 'event_message', m.id, 'recipients_viewed', null,
      jsonb_build_object('quantidade', jsonb_array_length(coalesce(v, '[]'::jsonb))));
    return jsonb_build_object('itens', coalesce(v, '[]'::jsonb), 'publico', m.audience, 'pessoasNoPublico', coalesce(v_tot, 0))
           || private.evmsg_canal(p_church_id);
  end $f$;

  -- "Conseguiu enviar? Marcar como enviada" (lista de transmissão ou um a um)
  create or replace function app.event_message_mark_manual(p_church_id uuid, p_origem text, p_id uuid, p_modo text, p_qtd integer) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); m app.church_event_messages;
  begin
    if p_modo is null or p_modo not in ('lista','um_a_um') then perform app.raise_domain_error('MODE_INVALID', 'Modo de envio invalido'); end if;
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    update app.church_event_messages set manual_sent_at = now(), manual_sent_by_user_account_id = v_me, manual_mode = p_modo,
           manual_count = greatest(0, coalesce(p_qtd, 0)), updated_at = now(), updated_by_user_account_id = v_me
     where source_type = p_origem and source_id = p_id and church_id = p_church_id returning * into m;
    if m.id is null then perform app.raise_domain_error('NOT_FOUND', 'Salve a mensagem do evento antes'); end if;
    perform private.atend_log(p_church_id, 'event_message', m.id, 'manual_sent', null, jsonb_build_object('modo', p_modo, 'quantidade', m.manual_count));
    return jsonb_build_object('ok', true, 'mensagem', private.evmsg_json(m));
  end $f$;

  revoke all on function private.evmsg_need(uuid), private.evmsg_source(uuid, text, uuid), private.evmsg_canal(uuid),
    private.evmsg_json(app.church_event_messages) from public, anon, authenticated;
  revoke all on function app.event_messages_list(uuid), app.event_message_save(uuid, jsonb), app.event_message_send_now(uuid, text, uuid),
    app.event_message_recipients(uuid, text, uuid), app.event_message_mark_manual(uuid, text, uuid, text, integer) from public, anon;
  grant execute on function app.event_messages_list(uuid), app.event_message_save(uuid, jsonb), app.event_message_send_now(uuid, text, uuid),
    app.event_message_recipients(uuid, text, uuid), app.event_message_mark_manual(uuid, text, uuid, text, integer) to authenticated;

end $a$;
commit;

select to_regclass('app.church_event_messages') is not null as mensagem_evento,
       exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'image_path') as imagem_comunicado,
       to_regprocedure('app.event_message_save(uuid,jsonb)') is not null as rpc_salvar,
       position('eventos' in pg_get_functiondef('private.v39_sto_pode(text,text,text)'::regprocedure)) > 0 as storage_eventos;
