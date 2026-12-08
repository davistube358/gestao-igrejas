-- ATEND_WA_2_aplicar: pontos de envio por módulo (manual / automático / agendado) e comunicados programados.
-- Rode só depois do ATEND_WA_2_teste_rollback passar. Corpo idêntico ao do teste.
begin;
do $a$
begin
  if to_regprocedure('app.atend_channel_create(uuid,text,text)') is null then raise exception 'ATEND_WA_2: falta a ATEND_WA_1C'; end if;
  if to_regclass('app.atend_broadcasts') is not null then raise exception 'ATEND_WA_2 já está aplicado'; end if;
  -- ===== ATEND_WA_2 · corpo (igual no teste e no aplicar) =====
  -- 1) catálogo dos pontos de envio: modos permitidos, modo padrão, onde fica o botão manual
  alter table app.atend_automation_catalog
    add column modes_allowed text[] not null default array['manual','automatic']::text[],
    add column default_mode text not null default 'manual',
    add column trigger_kind text not null default 'event',
    add column manual_where text,
    add column default_send_hour smallint,
    add column listed boolean not null default true;

  update app.atend_automation_catalog set modes_allowed = x.m, trigger_kind = x.t, manual_where = x.w, default_send_hour = x.h
    from (values
      ('visitante_boas_vindas', array['manual','automatic'], 'event', 'Ficha da pessoa › WhatsApp', null::smallint),
      ('gc_falta_ausente', array['manual','automatic'], 'event', 'GC › Início › Quem precisa de contato', null),
      ('lv_visita_combinada', array['manual','scheduled'], 'date', 'Lar de Vida › casa › Lembrar o combinado', null),
      ('escala_lembrete', array['manual','automatic','scheduled'], 'date', 'GC › Encontro › Avisar a escala', null),
      ('evento_lembrete', array['manual','scheduled'], 'date', 'Cultos e eventos › Enviar mensagem', null),
      ('kids_lembrete', array['manual','automatic'], 'event', 'Kids › Entrada registrada › WhatsApp ao responsável', null),
      ('treinamento_lembrete', array['manual','scheduled'], 'date', 'Treinamentos › Lembretes pelo WhatsApp', null),
      ('aniversario', array['manual','scheduled'], 'date', 'Avisos › Aniversários', 9),
      ('financeiro_compromisso', array['manual','scheduled'], 'date', 'Financeiro › Campanhas › Mensagens', null)
    ) as x(c, m, t, w, h) where code = x.c;

  insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours, min_interval_hours, sort_order,
                                            modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed)
  values
    ('lv_convite_visita', 'Lar de Vida: convite para a visita', 'Primeiro contato para combinar a visita na casa.', 'lar_de_vida',
     'Oi, {nome}! Aqui é da equipe do GC. Podemos passar na sua casa esta semana para uma visita rápida?', 'once', 0, 168, 31,
     array['manual','automatic'], 'manual', 'event', 'Lar de Vida › casa › WhatsApp', null, true),
    ('lv_cheguei', 'Lar de Vida: avisar que cheguei', 'Aviso na hora da visita. Só faz sentido manual.', 'lar_de_vida',
     'Oi, {nome}! Cheguei para a visita.', 'once', 0, 1, 32,
     array['manual'], 'manual', 'manual_only', 'Lar de Vida › casa › Avisar que cheguei', null, true),
    ('kids_escala', 'Kids: escala dos professores', 'Aviso ao professor escalado numa sala do Kids.', 'kids',
     'Olá, {nome}! Você está na escala do Kids. Confirme pelo app 2Gather, em "Minhas escalas".', 'once', 24, 12, 61,
     array['manual','automatic','scheduled'], 'manual', 'date', 'Kids › Salas › WhatsApp do professor', null, true),
    ('treinamento_convite', 'Treinamentos: convite', 'Convite a quem foi incluído num treinamento, reunião ou curso.', 'treinamentos',
     'Olá, {nome}! Você foi convidado(a) para um treinamento da igreja. Os detalhes estão no app 2Gather.', 'once', 0, 24, 71,
     array['manual','automatic'], 'manual', 'event', 'Treinamentos › participantes › Enviar', null, true),
    ('evento_mensagem', 'Cultos e eventos: mensagem um a um', 'Mensagem do evento enviada pessoa por pessoa. Para envio programado use Comunicados.', 'eventos',
     'Olá, {nome}! 👋', 'once', 0, 24, 51,
     array['manual'], 'manual', 'manual_only', 'Cultos e eventos › Enviar mensagem › Enviar um a um', null, true),
    ('inst_agendamento', 'Instituto: comprovante do agendamento', 'Confirmação do atendimento agendado no Instituto.', 'instituto',
     'Olá, {nome}! Seu atendimento no Instituto foi agendado. Guarde esta mensagem.', 'once', 0, 1, 91,
     array['manual','automatic'], 'manual', 'event', 'Instituto › Agenda › Enviar comprovante', null, true),
    ('inst_acesso_profissional', 'Instituto: acesso do profissional', 'Usuário de acesso do profissional. Fica manual porque leva dados de login.', 'instituto',
     'Olá, {nome}! Seu acesso ao app foi criado.', 'once', 0, 1, 92,
     array['manual'], 'manual', 'manual_only', 'Instituto › Novo profissional › WhatsApp', null, true),
    ('est_comprovante', 'Mercado e Farmácia: comprovante da retirada', 'Comprovante dos itens retirados no Mercado ou na Farmácia solidária.', 'instituto',
     'Olá, {nome}! Segue o comprovante da sua retirada.', 'once', 0, 1, 93,
     array['manual','automatic'], 'manual', 'event', 'Mercado/Farmácia › Entrega › Enviar comprovante', null, true),
    ('comunicado_igreja', 'Comunicado da igreja', 'Envio programado pelo painel de Comunicados.', 'atendimento',
     'Comunicado da igreja', 'once', 0, 1, 999,
     array['scheduled'], 'scheduled', 'date', null, null, false);

  alter table app.atend_automation_catalog
    add constraint atend_catalog_modes_chk check (modes_allowed <@ array['manual','automatic','scheduled']::text[] and cardinality(modes_allowed) > 0),
    add constraint atend_catalog_default_mode_chk check (default_mode = any (modes_allowed)),
    add constraint atend_catalog_trigger_chk check (trigger_kind in ('event','date','manual_only')),
    add constraint atend_catalog_hour_chk check (default_send_hour is null or default_send_hour between 0 and 23);

  -- 2) escolha da igreja por ponto: manual, automático (no fato) ou agendado (antes de uma data / hora do dia)
  alter table app.atend_automations
    add column mode text not null default 'manual',
    add column send_hour smallint;
  update app.atend_automations a set mode = case when not a.enabled then 'manual'
           when 'automatic' = any (c.modes_allowed) then 'automatic' else 'scheduled' end
    from app.atend_automation_catalog c where c.code = a.action_code;
  alter table app.atend_automations
    add constraint atend_automations_mode_chk check (mode in ('manual','automatic','scheduled')),
    add constraint atend_automations_mode_enabled_chk check (enabled = (mode <> 'manual')),
    add constraint atend_automations_hour_chk check (send_hour is null or send_hour between 0 and 23);

  create or replace function app.atend_automations_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((
      select jsonb_agg(jsonb_build_object('acao', c.code, 'nome', c.name, 'descricao', c.description, 'modulo', c.source_module,
               'modo', coalesce(a.mode, 'manual'), 'modosPermitidos', to_jsonb(c.modes_allowed), 'gatilho', c.trigger_kind, 'ondeManual', c.manual_where,
               'ligada', coalesce(a.enabled, false), 'mensagem', coalesce(a.template, c.default_template),
               'frequencia', coalesce(a.frequency, c.default_frequency), 'antecedenciaHoras', coalesce(a.lead_hours, c.default_lead_hours),
               'intervaloMinimoHoras', coalesce(a.min_interval_hours, c.min_interval_hours), 'pisoIntervaloHoras', c.min_interval_hours,
               'horaEnvio', coalesce(a.send_hour, c.default_send_hour),
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code and s.created_at > now() - interval '30 days'))
             order by c.source_module, c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active and c.listed), '[]'::jsonb);
  end $f$;

  create or replace function app.atend_automation_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
    c app.atend_automation_catalog; a app.atend_automations; v_freq text; v_int integer; v_lead integer; v_tpl text; v_modo text; v_hora smallint;
  begin
    select * into c from app.atend_automation_catalog where code = p ->> 'acao' and is_active and listed;
    if not found then perform app.raise_domain_error('ACTION_NOT_FOUND', 'Acao nao encontrada'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = c.code for update;
    v_modo := coalesce(nullif(p ->> 'modo', ''),
                       case when p ? 'ligada' then case when (p ->> 'ligada')::boolean
                         then (select m from unnest(c.modes_allowed) m where m <> 'manual' limit 1) else 'manual' end end,
                       a.mode, c.default_mode);
    if v_modo is null or not (v_modo = any (c.modes_allowed)) then
      perform app.raise_domain_error('MODE_NOT_ALLOWED', 'Este ponto nao aceita esse modo de envio'); end if;
    v_hora := case when p ? 'horaEnvio' then nullif(p ->> 'horaEnvio', '')::smallint else coalesce(a.send_hour, c.default_send_hour) end;
    if v_hora is not null and v_hora not between 0 and 23 then perform app.raise_domain_error('HOUR_INVALID', 'Hora invalida'); end if;
    v_freq := coalesce(nullif(p ->> 'frequencia', ''), a.frequency, c.default_frequency);
    v_int := coalesce((p ->> 'intervaloMinimoHoras')::integer, a.min_interval_hours, c.min_interval_hours);
    v_lead := coalesce((p ->> 'antecedenciaHoras')::integer, a.lead_hours, c.default_lead_hours);
    v_tpl := coalesce(nullif(btrim(p ->> 'mensagem'), ''), a.template, c.default_template);
    if v_freq not in ('once', 'daily', 'weekly', 'monthly') then perform app.raise_domain_error('FREQUENCY_INVALID', 'Frequencia invalida'); end if;
    if v_int < c.min_interval_hours then
      perform app.raise_domain_error('INTERVAL_TOO_SHORT', 'Intervalo minimo desta acao: ' || c.min_interval_hours || ' h (protege o numero contra bloqueio)'); end if;
    if v_lead not between 0 and 336 then perform app.raise_domain_error('LEAD_INVALID', 'Antecedencia invalida'); end if;
    insert into app.atend_automations (church_id, action_code, enabled, mode, send_hour, template, frequency, lead_hours, min_interval_hours, updated_by_user_account_id)
    values (p_church_id, c.code, v_modo <> 'manual', v_modo, v_hora, v_tpl, v_freq, v_lead, v_int, v_me)
    on conflict (church_id, action_code) do update set enabled = excluded.enabled, mode = excluded.mode, send_hour = excluded.send_hour,
      template = excluded.template, frequency = excluded.frequency, lead_hours = excluded.lead_hours, min_interval_hours = excluded.min_interval_hours,
      updated_at = now(), updated_by_user_account_id = v_me
    returning * into a;
    perform private.atend_log(p_church_id, 'automation', a.id, 'saved', null,
      jsonb_build_object('acao', c.code, 'modo', a.mode, 'frequencia', a.frequency, 'intervalo_h', a.min_interval_hours, 'hora', a.send_hour));
    return jsonb_build_object('id', a.id, 'ligada', a.enabled, 'modo', a.mode);
  end $f$;

  -- 3) comunicados programados para a igreja (nada é apagado: cancelar pede motivo)
  create table app.atend_broadcasts (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    title text not null check (length(btrim(title)) between 1 and 120),
    body text not null check (length(btrim(body)) > 0 and char_length(body) <= 1000),
    audience text not null check (audience in ('all','members','visitors','gc','ministry')),
    audience_ref uuid,
    scheduled_at timestamptz not null,
    status text not null default 'scheduled' check (status in ('scheduled','sending','sent','cancelled')),
    started_at timestamptz, finished_at timestamptz,
    cancelled_at timestamptz, cancel_reason text, cancelled_by_user_account_id uuid references app.user_accounts(id),
    created_by_user_account_id uuid references app.user_accounts(id), updated_by_user_account_id uuid references app.user_accounts(id),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    check ((audience in ('gc','ministry')) = (audience_ref is not null)),
    check ((status = 'cancelled') = (cancelled_at is not null and cancel_reason is not null))
  );
  create index atend_broadcasts_due_idx on app.atend_broadcasts (scheduled_at) where status in ('scheduled','sending');
  create index atend_broadcasts_church_idx on app.atend_broadcasts (church_id, scheduled_at desc);
  create table app.atend_broadcast_recipients (
    id bigint generated always as identity primary key,
    broadcast_id uuid not null references app.atend_broadcasts(id),
    church_id uuid not null references app.churches(id),
    person_id uuid not null references app.people(id),
    result text not null check (result in ('enfileirada','sem_telefone','sem_permissao','recusou','limite_pessoa','pessoa_fora')),
    message_id uuid references app.atend_messages(id),
    created_at timestamptz not null default now(),
    unique (broadcast_id, person_id)
  );
  create index atend_broadcast_recipients_msg_idx on app.atend_broadcast_recipients (message_id) where message_id is not null;
  alter table app.atend_broadcasts enable row level security;
  alter table app.atend_broadcast_recipients enable row level security;
  revoke all on app.atend_broadcasts, app.atend_broadcast_recipients from public, anon, authenticated;
  alter table app.atend_history drop constraint atend_history_entity_type_check;
  alter table app.atend_history add constraint atend_history_entity_type_check
    check (entity_type = any (array['channel','contact','conversation','message','knowledge','settings','automation','broadcast']));

  -- público do comunicado (mesma base única de pessoas; só ativos, sem anonimizados)
  create or replace function private.atend_broadcast_people(p_church_id uuid, p_audience text, p_ref uuid) returns setof uuid
  language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select distinct p.id
      from app.people p
      join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id and cp.ended_at is null
     where p.status = 'active' and p.anonymized_at is null
       and case p_audience
             when 'all' then cp.status in ('visiting','active','integrated','member')
             when 'members' then cp.status in ('active','integrated','member')
             when 'visitors' then cp.status = 'visiting'
             when 'gc' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                where m.person_id = p.id and m.growth_group_id = p_ref and g.church_id = p_church_id and m.status = 'active' and m.ended_at is null)
             when 'ministry' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.ministry_memberships mm
                where mm.person_id = p.id and mm.ministry_id = p_ref and mm.church_id = p_church_id and mm.status = 'active' and mm.ended_at is null)
             else false end
  $f$;

  -- telefone que a fila usa (o mesmo critério do envio automático)
  create or replace function private.atend_person_phone(p_person_id uuid, out digits text, out allowed boolean)
  language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select '55' || regexp_replace(pc.normalized_value, '\D', '', 'g'), coalesce(pc.contact_allowed, false)
      from app.person_contacts pc
     where pc.person_id = p_person_id and pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
       and length(regexp_replace(coalesce(pc.normalized_value, ''), '\D', '', 'g')) between 10 and 11
     order by (pc.contact_type = 'whatsapp') desc, pc.is_primary desc nulls last, pc.created_at desc
     limit 1
  $f$;

  create or replace function private.atend_broadcast_check_audience(p_church_id uuid, p_audience text, p_ref uuid) returns void
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if p_audience is null or p_audience not in ('all','members','visitors','gc','ministry') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Publico invalido'); end if;
    if p_audience = 'gc' and not exists (select 1 from app.growth_groups where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'GC nao encontrado'); end if;
    if p_audience = 'ministry' and not exists (select 1 from app.ministries where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Ministerio nao encontrado'); end if;
  end $f$;

  create or replace function app.atend_broadcast_audiences(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return jsonb_build_object(
      'gcs', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'nome', g.name) order by g.name) from app.growth_groups g where g.church_id = p_church_id and g.status = 'active'), '[]'::jsonb),
      'ministerios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name) order by m.name) from app.ministries m where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb));
  end $f$;

  create or replace function app.atend_broadcast_preview(p_church_id uuid, p_audience text, p_ref uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_lim integer; j jsonb;
  begin
    perform private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref);
    select daily_auto_limit into v_lim from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    with g as (select x.pid, f.digits, f.allowed from private.atend_broadcast_people(p_church_id, p_audience, p_ref) x(pid) left join lateral private.atend_person_phone(x.pid) f on true),
         r as (select g.*, exists (select 1 from app.atend_contacts ct where ct.church_id = p_church_id and ct.opted_out_at is not null
                                     and g.digits is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(g.digits)) recusou from g)
    select jsonb_build_object('pessoas', count(*), 'semTelefone', count(*) filter (where digits is null),
             'semPermissao', count(*) filter (where digits is not null and not allowed),
             'recusaram', count(*) filter (where digits is not null and allowed and recusou),
             'alcancaveis', count(*) filter (where digits is not null and allowed and not recusou))
      into j from r;
    return j || jsonb_build_object('limiteDiario', v_lim,
      'dias', case when coalesce(v_lim, 0) > 0 then ceil(((j ->> 'alcancaveis')::numeric) / v_lim) else null end);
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

  create or replace function app.atend_broadcast_cancel(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; v_n integer;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status not in ('scheduled','sending') then perform app.raise_domain_error('BROADCAST_LOCKED', 'Comunicado ja terminou ou foi cancelado'); end if;
    update app.atend_broadcasts set status = 'cancelled', cancelled_at = now(), cancel_reason = btrim(p_reason), cancelled_by_user_account_id = v_me,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
    update app.atend_messages set delivery_status = 'cancelled', error = 'comunicado cancelado'
     where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text;
    get diagnostics v_n = row_count;
    perform private.atend_log(p_church_id, 'broadcast', b.id, 'cancelled', btrim(p_reason), jsonb_build_object('pendentes_canceladas', v_n));
    return jsonb_build_object('ok', true, 'canceladas', v_n);
  end $f$;

  -- uma pessoa do comunicado entra na fila (mesmas travas do envio automático: autorização de contato, SAIR, limite por pessoa)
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

  -- agendador: a cada minuto (atend_tick) solta o próximo lote dentro da janela de horário e do limite diário do número
  create or replace function private.atend_broadcast_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare b app.atend_broadcasts; k app.atend_channels; s app.atend_settings; v_tz text; v_h numeric; v_cap integer; v_p uuid; v_tot integer := 0;
  begin
    for b in select * from app.atend_broadcasts where status in ('scheduled','sending') and scheduled_at <= now() order by scheduled_at for update skip locked loop
      select * into k from app.atend_channels where church_id = b.church_id and is_active and provider <> 'simulador' and connection_status = 'connected' order by created_at limit 1;
      continue when not found;
      select * into s from app.atend_settings where church_id = b.church_id;
      select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = b.church_id;
      v_h := extract(hour from now() at time zone v_tz);
      continue when v_h < coalesce(s.auto_window_start, 8) or v_h >= coalesce(s.auto_window_end, 21);
      v_cap := least(100, k.daily_auto_limit - (select count(*) from app.atend_auto_sends where channel_id = k.id and created_at > now() - interval '24 hours'));
      continue when v_cap <= 0;
      if b.status = 'scheduled' then
        update app.atend_broadcasts set status = 'sending', started_at = now(), updated_at = now() where id = b.id;
        b.status := 'sending';
      end if;
      for v_p in select x from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref) x
                  where not exists (select 1 from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.person_id = x) order by x limit v_cap loop
        if private.atend_broadcast_enqueue(b, k, s, v_p) = 'enfileirada' then v_tot := v_tot + 1; end if;
      end loop;
      if not exists (select 1 from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref) x
                      where not exists (select 1 from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.person_id = x)) then
        update app.atend_broadcasts set status = 'sent', finished_at = now(), updated_at = now() where id = b.id;
        perform private.atend_log(b.church_id, 'broadcast', b.id, 'finished', null,
          jsonb_build_object('enfileiradas', (select count(*) from app.atend_broadcast_recipients where broadcast_id = b.id and result = 'enfileirada')));
      end if;
    end loop;
    return v_tot;
  end $f$;

  -- tick do pg_cron: igual ao da ATEND_WA_1B, com os comunicados antes de conferir a fila
  create or replace function private.atend_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'extensions' as $f$
  declare c private.atend_cfg; v_key text;
  begin
    select * into c from private.atend_cfg where id for update;
    if not found or not c.ativo then return 'desligado'; end if;
    update private.atend_cfg set ultimo_tick = now(), dia = current_date,
           chamadas_hoje = case when dia = current_date then chamadas_hoje else 0 end where id;
    begin perform private.atend_broadcast_run();
    exception when others then raise warning 'ATEND_WA_2: comunicados (%)', sqlerrm; end;
    if not exists (select 1 from app.atend_messages m join app.atend_channels k on k.id = m.channel_id
                    where m.direction = 'out' and not m.is_internal and m.delivery_status = 'pending' and m.send_after <= now()
                      and k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())) then
      return 'sem_trabalho'; end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'atend_chave_interna' limit 1;
    begin
      perform net.http_post(url := c.edge_url, body := jsonb_build_object('acao', 'processarFila'),
        headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key, 'Authorization', 'Bearer ' || c.edge_key, 'x-atend-chave', v_key),
        timeout_milliseconds := 25000);
    exception when others then raise warning 'ATEND_WA_1B: pg_net indisponivel (%)', sqlerrm; return 'erro_pg_net'; end;
    update private.atend_cfg set ultima_chamada = now(), chamadas_hoje = chamadas_hoje + 1 where id;
    return 'chamou';
  end $f$;

  revoke all on function private.atend_broadcast_people(uuid, text, uuid), private.atend_person_phone(uuid), private.atend_broadcast_check_audience(uuid, text, uuid),
    private.atend_broadcast_enqueue(app.atend_broadcasts, app.atend_channels, app.atend_settings, uuid), private.atend_broadcast_run() from public, anon, authenticated;
  revoke all on function app.atend_broadcast_audiences(uuid), app.atend_broadcast_preview(uuid, text, uuid), app.atend_broadcast_list(uuid),
    app.atend_broadcast_save(uuid, jsonb), app.atend_broadcast_cancel(uuid, uuid, text) from public, anon;
  grant execute on function app.atend_broadcast_audiences(uuid), app.atend_broadcast_preview(uuid, text, uuid), app.atend_broadcast_list(uuid),
    app.atend_broadcast_save(uuid, jsonb), app.atend_broadcast_cancel(uuid, uuid, text) to authenticated;
  -- ===== fim do corpo =====
end $a$;
commit;

-- conferência (tudo deve vir true)
select (select count(*) from app.atend_automation_catalog where listed and is_active) = 17 as pontos_17,
       to_regclass('app.atend_broadcasts') is not null as tabela_comunicados,
       to_regprocedure('private.atend_broadcast_run()') is not null as agendador,
       position('atend_broadcast_run' in pg_get_functiondef('private.atend_tick()'::regprocedure)) > 0 as tick_chama_comunicados,
       not has_function_privilege('anon', 'app.atend_broadcast_list(uuid)', 'execute') and has_function_privilege('authenticated', 'app.atend_broadcast_save(uuid,jsonb)', 'execute') as permissoes;
