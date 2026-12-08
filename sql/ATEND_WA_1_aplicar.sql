-- ATEND_WA_1_aplicar (06/12/2026): módulo Atendimento WhatsApp + IA (estrutura). Código idêntico ao testado em
-- sql/ATEND_WA_1_teste_rollback.sql (P0–T17 passaram em 06/12/2026).
-- Cria: 12 tabelas app.atend_* (configurações, canais, eventos, contatos, conversas, mensagens/fila, base de conhecimento,
--   uso de IA, histórico, catálogo e configuração de mensagens automáticas, registro de envios automáticos);
--   funções private.atend_*, RPCs app.edge_atend_* (só service_role) e app.atend_* (authenticated, com v39_pode);
--   4 permissões atend.*, módulo "atendimento" (pastor tudo; secretaria ver + responder; demais níveis desligados).
-- Não altera nenhuma função, tabela ou permissão existente. Nada fica ligado: IA e automações começam desligadas.
-- Ainda NÃO inclui: pg_net/pg_cron da fila, Edge Functions (webhook Zapster, fila, IA) e telas (próximas etapas).
-- Reverter: sql/ATEND_WA_1_reverter.sql.

begin;

do $a$
declare v_t text;
begin
  if to_regclass('app.atend_channels') is not null then raise exception 'ATEND_WA_1 já está aplicado'; end if;
  if exists (select 1 from app.access_modules where code = 'atendimento') or exists (select 1 from app.permissions where code like 'atend.%') then
    raise exception 'ATEND_WA_1: módulo ou permissões atend.* já existem';
  end if;

  -- 1. configuração por igreja (IA, franquia, pausa, SLA, retenção)
  create table app.atend_settings (
    church_id uuid primary key references app.churches(id),
    ai_enabled boolean not null default false,
    ai_tone text not null default 'acolhedor, respeitoso e objetivo' check (char_length(ai_tone) <= 300),
    ai_on_sensitive boolean not null default false,
    ai_pause_minutes integer not null default 30 check (ai_pause_minutes between 0 and 1440),
    monthly_ai_budget_usd numeric(10,2) not null default 0 check (monthly_ai_budget_usd >= 0),
    alert_80_month date, alert_100_at timestamptz,
    sla_team_minutes integer not null default 30 check (sla_team_minutes between 2 and 1440),
    audio_reply text check (audio_reply is null or char_length(audio_reply) <= 1000),
    retention_days integer not null default 365 check (retention_days between 30 and 3650),
    sensitive_retention_days integer not null default 180 check (sensitive_retention_days between 7 and 3650),
    -- mensagens automáticas: janela de envio (hora local da igreja) e no máximo N automáticas por pessoa em 24 h
    auto_window_start smallint not null default 8 check (auto_window_start between 6 and 12),
    auto_window_end smallint not null default 21 check (auto_window_end between 14 and 22),
    auto_max_per_person_day smallint not null default 2 check (auto_max_per_person_day between 1 and 5),
    updated_at timestamptz not null default now(),
    updated_by_user_account_id uuid references app.user_accounts(id));

  -- 2. canal (instância do provedor por igreja). Token do provedor: só referência ao Vault (secret_ref); webhook: só o hash.
  create table app.atend_channels (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    integration_id uuid references app.communication_integrations(id),
    provider text not null check (provider in ('zapster_qr', 'zapster_oficial', 'meta_cloud', 'simulador')),
    display_name text not null check (length(btrim(display_name)) > 0),
    external_instance_id text,
    secret_ref uuid,
    webhook_token_hash text,
    connection_status text not null default 'waiting' check (connection_status in ('waiting', 'connecting', 'connected', 'disconnected', 'blocked', 'restricted')),
    connected_number text, restricted_until timestamptz, status_reason text, disconnected_at timestamptz, last_event_at timestamptz,
    qrcode_current text, qrcode_updated_at timestamptz,
    unofficial_terms_version text, unofficial_terms_accepted_at timestamptz,
    unofficial_terms_accepted_by uuid references app.user_accounts(id),
    ai_enabled boolean not null default false,
    -- ritmo contra banimento: conexão por QR nunca abaixo de 3 s entre mensagens (+ até 50% aleatório na fila)
    send_interval_ms integer not null default 4000 check (send_interval_ms between 1000 and 60000),
    daily_auto_limit integer not null default 150 check (daily_auto_limit between 1 and 1000),
    next_send_at timestamptz,
    is_active boolean not null default true, deactivated_at timestamptz, deactivation_reason text,
    created_at timestamptz not null default now(), created_by_user_account_id uuid references app.user_accounts(id),
    updated_at timestamptz not null default now(), updated_by_user_account_id uuid references app.user_accounts(id),
    unique (church_id, id),
    check (is_active or (deactivated_at is not null and deactivation_reason is not null)),
    check (provider <> 'zapster_qr' or connection_status in ('waiting', 'connecting') or unofficial_terms_accepted_at is not null),
    check (provider <> 'zapster_qr' or send_interval_ms >= 3000));
  create unique index atend_channels_instance_uk on app.atend_channels (provider, external_instance_id) where external_instance_id is not null;
  create unique index atend_channels_webhook_uk on app.atend_channels (webhook_token_hash) where webhook_token_hash is not null;

  -- 3. eventos do canal (imutável; sem conteúdo de mensagem; QR não vai para o histórico)
  create table app.atend_channel_events (
    id bigint generated always as identity primary key,
    church_id uuid not null, channel_id uuid not null,
    event_type text not null, external_id text, payload jsonb not null default '{}'::jsonb,
    occurred_at timestamptz, received_at timestamptz not null default now(),
    foreign key (church_id, channel_id) references app.atend_channels (church_id, id));
  create unique index atend_channel_events_ext_uk on app.atend_channel_events (channel_id, external_id) where external_id is not null;
  create index atend_channel_events_channel_idx on app.atend_channel_events (channel_id, received_at desc);

  -- 4. contato do WhatsApp por igreja: NÃO é pessoa. Liga a app.people quando o telefone é de uma única pessoa da igreja.
  create table app.atend_contacts (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    phone_digits text not null check (phone_digits ~ '^\d{10,15}$'),
    wa_name text,
    person_id uuid references app.people(id),
    link_status text not null default 'unlinked' check (link_status in ('unlinked', 'linked', 'ambiguous')),
    link_method text check (link_method in ('auto_phone', 'manual', 'visitor_created')),
    linked_at timestamptz, linked_by_user_account_id uuid references app.user_accounts(id),
    opted_out_at timestamptz, opt_out_reason text,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    unique (church_id, phone_digits), unique (church_id, id),
    check ((link_status = 'linked') = (person_id is not null)));
  create index atend_contacts_person_idx on app.atend_contacts (person_id) where person_id is not null;

  -- 5. conversa
  create table app.atend_conversations (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null, channel_id uuid not null, contact_id uuid not null,
    status text not null default 'ai' check (status in ('ai', 'waiting', 'human', 'closed')),
    topic text not null default 'general' check (topic in ('general', 'visitor', 'event', 'gc', 'prayer', 'counseling', 'other_sensitive', 'other')),
    sensitivity text not null default 'standard' check (sensitivity in ('standard', 'sensitive')),
    assigned_user_account_id uuid references app.user_accounts(id),
    needs_human boolean not null default false, needs_human_reason text,
    ai_paused_until timestamptz, ai_running_until timestamptz, ai_context jsonb not null default '{}'::jsonb,
    last_message_at timestamptz, last_inbound_at timestamptz, last_preview text,
    unread_count integer not null default 0 check (unread_count >= 0),
    waiting_team_since timestamptz, sla_alerted_at timestamptz,
    prayer_request_id uuid references app.prayer_requests(id),
    closed_at timestamptz, closed_by_user_account_id uuid references app.user_accounts(id), close_reason text,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    unique (church_id, id),
    foreign key (church_id, channel_id) references app.atend_channels (church_id, id),
    foreign key (church_id, contact_id) references app.atend_contacts (church_id, id),
    check ((status = 'closed') = (closed_at is not null)),
    check (status <> 'closed' or close_reason is not null),
    check (sensitivity = 'sensitive' or topic not in ('prayer', 'counseling', 'other_sensitive')),
    check (sensitivity = 'standard' or last_preview is null));
  create unique index atend_conversations_open_uk on app.atend_conversations (channel_id, contact_id) where status <> 'closed';
  create index atend_conversations_inbox_idx on app.atend_conversations (church_id, status, last_message_at desc);
  create index atend_conversations_waiting_idx on app.atend_conversations (waiting_team_since) where waiting_team_since is not null;

  -- 6. mensagem (entrada e saída; a fila de saída são as mensagens 'out' pendentes, como no atendente-ia)
  create table app.atend_messages (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null, channel_id uuid not null, conversation_id uuid not null,
    direction text not null check (direction in ('in', 'out')),
    author text not null check (author in ('contact', 'ai', 'human', 'system')),
    author_user_account_id uuid references app.user_accounts(id),
    msg_type text not null default 'text' check (msg_type in ('text', 'image', 'audio', 'video', 'document', 'location', 'sticker', 'other')),
    body text check (body is null or char_length(body) <= 8000),
    media_ref text,
    is_internal boolean not null default false,
    external_id text,
    delivery_status text not null default 'pending' check (delivery_status in ('pending', 'sending', 'sent', 'delivered', 'read', 'failed', 'cancelled', 'internal')),
    send_after timestamptz not null default now(),
    attempts integer not null default 0 check (attempts >= 0),
    sent_at timestamptz, error text,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    redacted_at timestamptz, redaction_reason text,
    foreign key (church_id, conversation_id) references app.atend_conversations (church_id, id),
    foreign key (church_id, channel_id) references app.atend_channels (church_id, id),
    check ((direction = 'in') = (author = 'contact')),
    check (author <> 'human' or author_user_account_id is not null),
    check (not is_internal or (direction = 'out' and delivery_status = 'internal')),
    check (redacted_at is null or (body is null and media_ref is null and redaction_reason is not null)));
  create unique index atend_messages_ext_uk on app.atend_messages (channel_id, external_id) where external_id is not null;
  create index atend_messages_conv_idx on app.atend_messages (conversation_id, created_at);
  create index atend_messages_queue_idx on app.atend_messages (channel_id, send_after) where delivery_status = 'pending' and direction = 'out' and not is_internal;
  create index atend_messages_retention_idx on app.atend_messages (created_at) where redacted_at is null;

  -- 7. base de conhecimento da igreja (o que a IA pode responder)
  create table app.atend_knowledge (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    topic text, question text not null check (length(btrim(question)) > 0),
    answer text not null check (length(btrim(answer)) > 0 and char_length(answer) <= 4000),
    is_active boolean not null default true, valid_until date,
    created_at timestamptz not null default now(), created_by_user_account_id uuid references app.user_accounts(id),
    updated_at timestamptz not null default now(), updated_by_user_account_id uuid references app.user_accounts(id));
  create index atend_knowledge_fts on app.atend_knowledge using gin (to_tsvector('portuguese', coalesce(topic, '') || ' ' || question || ' ' || answer));

  -- 8. uso de IA por dia (franquia mensal = soma do mês x atend_settings.monthly_ai_budget_usd)
  create table app.atend_ai_usage (
    church_id uuid not null references app.churches(id), day date not null,
    calls integer not null default 0, tokens_in bigint not null default 0, tokens_out bigint not null default 0,
    tokens_cache_read bigint not null default 0, cost_usd numeric(12,6) not null default 0,
    updated_at timestamptz not null default now(),
    primary key (church_id, day));

  -- 9. histórico do módulo (imutável)
  create table app.atend_history (
    id bigint generated always as identity primary key,
    church_id uuid not null references app.churches(id),
    entity_type text not null check (entity_type in ('channel', 'contact', 'conversation', 'message', 'knowledge', 'settings', 'automation')),
    entity_id uuid not null, action text not null check (length(btrim(action)) > 0),
    reason text, performed_by_user_account_id uuid references app.user_accounts(id),
    occurred_at timestamptz not null default now(), metadata jsonb not null default '{}'::jsonb);
  create index atend_history_entity_idx on app.atend_history (church_id, entity_type, entity_id, occurred_at desc);

  -- 9b. mensagens automáticas (menu "quais ações mandam WhatsApp sozinhas e com que frequência")
  -- catálogo global: cada ação tem uma frequência mínima que a igreja não consegue baixar (proteção contra banimento)
  create table app.atend_automation_catalog (
    code text primary key,
    name text not null, description text, source_module text not null,
    default_template text not null,
    default_frequency text not null check (default_frequency in ('once', 'daily', 'weekly', 'monthly')),
    default_lead_hours integer not null default 0 check (default_lead_hours between 0 and 336),
    min_interval_hours integer not null check (min_interval_hours between 1 and 8760),
    sort_order integer not null default 100, is_active boolean not null default true);
  insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours, min_interval_hours, sort_order) values
    ('visitante_boas_vindas', 'Boas-vindas ao visitante', 'Depois do primeiro cadastro como visitante', 'pessoas', 'Oi, {nome}! Que alegria ter você com a gente. Qualquer dúvida, é só responder por aqui.', 'once', 0, 8760, 10),
    ('gc_falta_ausente', 'GC: sentimos sua falta', 'Para quem faltou ao encontro do GC', 'gcs', 'Oi, {nome}! Sentimos sua falta no GC. Está tudo bem?', 'weekly', 0, 144, 20),
    ('lv_visita_combinada', 'Lar de Vida: lembrete da visita', 'Antes da visita combinada', 'lar_de_vida', 'Oi, {nome}! Lembrando da nossa visita combinada.', 'once', 24, 24, 30),
    ('escala_lembrete', 'Escala: lembrete de servir', 'Antes do dia da escala', 'escala', 'Oi, {nome}! Lembrete: você está na escala.', 'once', 48, 24, 40),
    ('evento_lembrete', 'Eventos: lembrete de inscrição', 'Antes do evento em que a pessoa se inscreveu', 'eventos', 'Oi, {nome}! Lembrete do evento.', 'once', 24, 24, 50),
    ('kids_lembrete', 'Kids: aviso aos responsáveis', 'Avisos do Kids aos responsáveis', 'kids', 'Oi, {nome}! Aviso do Kids.', 'once', 0, 12, 60),
    ('treinamento_lembrete', 'Treinamentos: lembrete de aula', 'Antes da aula do treinamento', 'treinamentos', 'Oi, {nome}! Lembrete da aula.', 'once', 24, 24, 70),
    ('aniversario', 'Aniversário', 'No dia do aniversário', 'pessoas', 'Feliz aniversário, {nome}! Deus abençoe sua vida.', 'once', 0, 8000, 80),
    ('financeiro_compromisso', 'Financeiro: lembrete de compromisso', 'Antes do vencimento de um compromisso assumido', 'financeiro', 'Oi, {nome}! Lembrete do seu compromisso.', 'monthly', 72, 336, 90);

  -- configuração por igreja (desligada até a igreja ligar no menu)
  create table app.atend_automations (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    action_code text not null references app.atend_automation_catalog(code),
    enabled boolean not null default false,
    template text not null check (length(btrim(template)) > 0 and char_length(template) <= 1000),
    frequency text not null check (frequency in ('once', 'daily', 'weekly', 'monthly')),
    lead_hours integer not null default 0 check (lead_hours between 0 and 336),
    min_interval_hours integer not null check (min_interval_hours between 1 and 8760),
    updated_at timestamptz not null default now(), updated_by_user_account_id uuid references app.user_accounts(id),
    unique (church_id, action_code));

  -- registro de cada envio automático (dedupe por referência do módulo de origem; base dos limites)
  create table app.atend_auto_sends (
    id bigint generated always as identity primary key,
    church_id uuid not null references app.churches(id),
    channel_id uuid not null, action_code text not null references app.atend_automation_catalog(code),
    person_id uuid not null references app.people(id), contact_id uuid not null,
    ref_key text not null check (length(btrim(ref_key)) > 0),
    message_id uuid not null references app.atend_messages(id),
    created_at timestamptz not null default now(),
    unique (church_id, action_code, ref_key),
    foreign key (church_id, channel_id) references app.atend_channels (church_id, id),
    foreign key (church_id, contact_id) references app.atend_contacts (church_id, id));
  create index atend_auto_sends_person_idx on app.atend_auto_sends (church_id, person_id, created_at desc);
  create index atend_auto_sends_channel_idx on app.atend_auto_sends (channel_id, created_at desc);
  create trigger atend_auto_sends_prevent_update before update on app.atend_auto_sends for each row execute function audit.prevent_mutation();
  create trigger atend_auto_sends_prevent_delete before delete on app.atend_auto_sends for each row execute function audit.prevent_mutation();

  create trigger atend_history_prevent_update before update on app.atend_history for each row execute function audit.prevent_mutation();
  create trigger atend_history_prevent_delete before delete on app.atend_history for each row execute function audit.prevent_mutation();
  create trigger atend_channel_events_prevent_update before update on app.atend_channel_events for each row execute function audit.prevent_mutation();
  create trigger atend_channel_events_prevent_delete before delete on app.atend_channel_events for each row execute function audit.prevent_mutation();
  create trigger atend_messages_prevent_delete before delete on app.atend_messages for each row execute function audit.prevent_mutation();
  create trigger atend_conversations_prevent_delete before delete on app.atend_conversations for each row execute function audit.prevent_mutation();
  create trigger atend_contacts_prevent_delete before delete on app.atend_contacts for each row execute function audit.prevent_mutation();

  -- RLS ligado e nenhuma leitura/escrita direta: tudo por RPC
  foreach v_t in array array['atend_settings', 'atend_channels', 'atend_channel_events', 'atend_contacts', 'atend_conversations',
                             'atend_messages', 'atend_knowledge', 'atend_ai_usage', 'atend_history',
                             'atend_automation_catalog', 'atend_automations', 'atend_auto_sends'] loop
    execute format('alter table app.%I enable row level security', v_t);
    execute format('revoke all on app.%I from public, anon, authenticated', v_t);
  end loop;

  -- 10. permissões, módulo e níveis (ACESSO_MOD_1/2): pastor tudo; secretaria ver+responder; demais níveis desligados
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('atend.conversations.view', 'Ver conversas do WhatsApp', 'Caixa de entrada do atendimento (sem as sensíveis)', 'atendimento', 'view', 'personal'),
    ('atend.conversations.reply', 'Responder, assumir e encerrar conversas', 'Responder pelo número da igreja, vincular contato, promover a visitante', 'atendimento', 'update', 'personal'),
    ('atend.sensitive.view', 'Ver conversas sensíveis', 'Oração, aconselhamento e outros temas sensíveis', 'atendimento', 'view', 'sensitive'),
    ('atend.manage', 'Configurar atendimento', 'Canal, IA, franquia, base de conhecimento e mensagens automáticas', 'atendimento', 'manage', 'administrative');
  insert into app.access_modules (code, name, description, kind, sort_order, ready, profile_code, is_active)
  values ('atendimento', 'Atendimento WhatsApp', 'Conversas do WhatsApp da igreja com IA e equipe', 'nivel', 105, true, null, true);
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select 'atendimento', p.id, x.menu, x.ord, x.crit
    from (values ('atend.conversations.view', 'atendimento', 10, false), ('atend.conversations.reply', null, 20, false),
                 ('atend.sensitive.view', null, 30, true), ('atend.manage', 'atendimentoConfig', 40, true)) x(code, menu, ord, crit)
    join app.permissions p on p.code = x.code;
  insert into app.level_modules (church_id, level_code, module_code, enabled)
  select null::uuid, l, 'atendimento', l = 'pastor' from unnest(array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor']) l;
  -- uma linha por nível existente para cada permissão nova (padrão das 109 linhas por nível); liga só pastor e secretaria
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null::uuid, l.level_code, p.id,
         l.level_code = 'pastor' or (l.level_code = 'secretary' and p.code in ('atend.conversations.view', 'atend.conversations.reply')),
         'ATEND_WA_1 padrão'
    from (select distinct level_code from app.level_permission_defaults where church_id is null) l
    cross join app.permissions p
   where p.code like 'atend.%';

  -- 11. funções internas
  create function private.atend_phone_keys(p_raw text) returns text[] language sql immutable set search_path to 'pg_catalog' as $f$
    with d as (select regexp_replace(coalesce(p_raw, ''), '\D', '', 'g') x),
         l as (select case when length(x) in (12, 13) and left(x, 2) = '55' then substr(x, 3) else x end y from d)
    select array_remove(array[
             case when length(y) in (10, 11) then y end,
             case when length(y) = 10 then left(y, 2) || '9' || substr(y, 3) end,
             case when length(y) = 11 and substr(y, 3, 1) = '9' then left(y, 2) || substr(y, 4) end], null)
      from l
  $f$;

  create function private.atend_match(p_church_id uuid, p_phone text, out o_person uuid, out o_n integer)
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select case when count(distinct pc.person_id) = 1 then min(pc.person_id::text)::uuid end, count(distinct pc.person_id)::int
      from app.person_contacts pc
      join app.people p on p.id = pc.person_id and p.status = 'active' and p.anonymized_at is null
      join app.church_people cp on cp.person_id = pc.person_id and cp.church_id = p_church_id and cp.ended_at is null
                               and cp.status not in ('closed', 'transferred')
     where pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
       and pc.normalized_value = any (private.atend_phone_keys(p_phone))
  $f$;

  create function private.atend_need(p_church_id uuid, p_code text) returns uuid
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := app.current_user_account_id();
  begin
    if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) or not coalesce(private.v39_pode(p_church_id, p_code), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao: ' || coalesce(p_code, '?'));
    end if;
    return v_me;
  end $f$;

  create function private.atend_log(p_church_id uuid, p_type text, p_id uuid, p_action text, p_reason text, p_meta jsonb) returns void
  language sql security definer set search_path to 'pg_catalog', 'app' as $f$
    insert into app.atend_history (church_id, entity_type, entity_id, action, reason, performed_by_user_account_id, metadata)
    values (p_church_id, p_type, p_id, p_action, left(p_reason, 500), app.current_user_account_id(), coalesce(p_meta, '{}'::jsonb))
  $f$;

  create function private.atend_ai_situation(p_church_id uuid) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select jsonb_build_object('custoMes', x.c, 'limite', s.monthly_ai_budget_usd,
             'pct', case when coalesce(s.monthly_ai_budget_usd, 0) > 0 then round(100 * x.c / s.monthly_ai_budget_usd, 1) else 100 end)
      from (select coalesce(sum(u.cost_usd), 0) c from app.atend_ai_usage u
             where u.church_id = p_church_id and u.day >= date_trunc('month', current_date)::date) x
      left join app.atend_settings s on s.church_id = p_church_id
  $f$;

  create function private.atend_retention_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_n integer;
  begin
    update app.atend_messages m
       set body = null, media_ref = null, redacted_at = now(), redaction_reason = 'retencao'
      from app.atend_conversations c join app.atend_settings s on s.church_id = c.church_id
     where m.conversation_id = c.id and c.status = 'closed' and m.redacted_at is null
       and m.created_at < now() - make_interval(days => case when c.sensitivity = 'sensitive' then s.sensitive_retention_days else s.retention_days end);
    get diagnostics v_n = row_count;
    update app.atend_conversations c set ai_context = '{}'::jsonb, last_preview = null
     where c.status = 'closed' and (c.ai_context <> '{}'::jsonb or c.last_preview is not null);
    return v_n;
  end $f$;

  -- 12. RPCs das Edge Functions (service_role): webhook, fila, IA
  create function app.edge_atend_channel_by_hash(p_hash text) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select jsonb_build_object('id', k.id, 'igrejaId', k.church_id, 'instancia', k.external_instance_id, 'provedor', k.provider)
      from app.atend_channels k where k.webhook_token_hash = p_hash and k.is_active
  $f$;

  create function app.edge_atend_inbound(p_channel_id uuid, p_phone text, p_name text, p_external_id text, p_type text, p_body text, p_media_ref text default null)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    k app.atend_channels; s app.atend_settings; ct app.atend_contacts; cv app.atend_conversations;
    v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
    v_type text := coalesce(nullif(p_type, ''), 'text');
    v_ext text := nullif(btrim(coalesce(p_external_id, '')), '');
    v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb;
  begin
    select * into k from app.atend_channels where id = p_channel_id and is_active;
    if not found then perform app.raise_domain_error('CHANNEL_NOT_FOUND', 'Canal nao encontrado'); end if;
    if v_ext is not null and exists (select 1 from app.atend_messages where channel_id = k.id and external_id = v_ext) then
      return jsonb_build_object('duplicada', true);
    end if;
    if length(v_digits) not between 10 and 15 then perform app.raise_domain_error('PHONE_INVALID', 'Telefone invalido'); end if;
    if v_type not in ('text', 'image', 'audio', 'video', 'document', 'location', 'sticker', 'other') then v_type := 'other'; end if;
    select * into s from app.atend_settings where church_id = k.church_id;

    insert into app.atend_contacts (church_id, phone_digits, wa_name)
    values (k.church_id, v_digits, nullif(left(btrim(coalesce(p_name, '')), 120), ''))
    on conflict (church_id, phone_digits) do update set wa_name = coalesce(excluded.wa_name, app.atend_contacts.wa_name), updated_at = now()
    returning * into ct;

    if ct.link_status in ('unlinked', 'ambiguous') then
      select o_person, o_n into v_p, v_n from private.atend_match(k.church_id, v_digits);
      update app.atend_contacts
         set person_id = v_p,
             link_status = case when v_n = 1 then 'linked' when v_n > 1 then 'ambiguous' else 'unlinked' end,
             link_method = case when v_n = 1 then 'auto_phone' end,
             linked_at = case when v_n = 1 then now() end
       where id = ct.id returning * into ct;
    end if;

    select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
    if not found then
      v_ai := coalesce(s.ai_enabled, false) and k.ai_enabled;
      insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic, waiting_team_since)
      values (k.church_id, k.id, ct.id, case when v_ai then 'ai' else 'waiting' end,
              case when ct.person_id is null then 'visitor' else 'general' end, case when v_ai then null else now() end)
      returning * into cv;
    end if;

    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, media_ref, external_id, delivery_status)
    values (k.church_id, k.id, cv.id, 'in', 'contact', v_type, left(p_body, 8000), p_media_ref, v_ext, 'delivered')
    on conflict (channel_id, external_id) where external_id is not null do nothing
    returning id into v_msg;
    if v_msg is null then return jsonb_build_object('duplicada', true); end if;

    update app.atend_conversations
       set last_message_at = now(), last_inbound_at = now(), unread_count = unread_count + 1, updated_at = now(),
           last_preview = case when sensitivity = 'standard' then left(coalesce(nullif(btrim(p_body), ''), '[' || v_type || ']'), 140) end
     where id = cv.id returning * into cv;

    if lower(btrim(coalesce(p_body, ''))) ~ '^(sair|parar|pare|stop)[.!]*$' then
      update app.atend_contacts set opted_out_at = now(), opt_out_reason = 'pedido pelo WhatsApp', updated_at = now()
       where id = ct.id and opted_out_at is null;
    end if;

    v_sit := private.atend_ai_situation(k.church_id);
    v_ai := cv.status = 'ai' and (cv.sensitivity = 'standard' or coalesce(s.ai_on_sensitive, false))
            and (cv.ai_paused_until is null or cv.ai_paused_until < now())
            and coalesce(s.ai_enabled, false) and k.ai_enabled and coalesce((v_sit ->> 'pct')::numeric, 100) < 100;
    return jsonb_build_object('duplicada', false, 'mensagemId', v_msg, 'conversaId', cv.id, 'contatoId', ct.id, 'igrejaId', k.church_id,
                              'vinculo', ct.link_status, 'pessoaId', ct.person_id, 'statusConversa', cv.status, 'iaPode', v_ai,
                              'ultimaEntrada', cv.last_inbound_at);
  end $f$;

  create function app.edge_atend_channel_event(p_channel_id uuid, p_type text, p_external_id text, p_occurred_at timestamptz, p_data jsonb default '{}'::jsonb)
  returns text language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare k app.atend_channels; v_id bigint; v_q timestamptz := coalesce(p_occurred_at, now()); d jsonb := coalesce(p_data, '{}'::jsonb);
  begin
    if p_type is null or p_type not in ('qrcode', 'connected', 'disconnected', 'blocked', 'restricted', 'restriction_removed') then
      perform app.raise_domain_error('EVENT_INVALID', 'Tipo de evento invalido');
    end if;
    select * into k from app.atend_channels where id = p_channel_id for update;
    if not found then perform app.raise_domain_error('CHANNEL_NOT_FOUND', 'Canal nao encontrado'); end if;
    insert into app.atend_channel_events (church_id, channel_id, event_type, external_id, payload, occurred_at)
    values (k.church_id, k.id, p_type, nullif(btrim(coalesce(p_external_id, '')), ''), d - 'qrcode', v_q)
    on conflict (channel_id, external_id) where external_id is not null do nothing
    returning id into v_id;
    if v_id is null then return 'duplicado'; end if;
    if k.last_event_at is not null and v_q < k.last_event_at then return 'fora_de_ordem'; end if;
    update app.atend_channels c set
      connection_status = case p_type
          when 'qrcode' then case when c.connection_status = 'waiting' then 'connecting' else c.connection_status end
          when 'connected' then 'connected' when 'disconnected' then 'disconnected' when 'blocked' then 'blocked'
          when 'restricted' then 'restricted'
          else case when c.connection_status = 'restricted' then 'connected' else c.connection_status end end,
      qrcode_current = case when p_type = 'qrcode' then d ->> 'qrcode' when p_type = 'connected' then null else c.qrcode_current end,
      qrcode_updated_at = case when p_type = 'qrcode' then v_q when p_type = 'connected' then null else c.qrcode_updated_at end,
      connected_number = case when p_type = 'connected' then coalesce(d ->> 'numero', c.connected_number) else c.connected_number end,
      status_reason = case when p_type in ('disconnected', 'blocked', 'restricted') then d ->> 'motivo'
                           when p_type in ('connected', 'restriction_removed') then null else c.status_reason end,
      restricted_until = case when p_type = 'restricted' then (d ->> 'ate')::timestamptz when p_type = 'restriction_removed' then null else c.restricted_until end,
      disconnected_at = case when p_type in ('disconnected', 'blocked') then v_q when p_type = 'connected' then null else c.disconnected_at end,
      last_event_at = v_q, updated_at = now()
     where c.id = k.id;
    return 'aplicado';
  end $f$;

  create function app.edge_atend_claim_outbound(p_limit integer default 10) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v jsonb := '[]'::jsonb; r record; m record;
  begin
    update app.atend_messages set delivery_status = 'pending'
     where delivery_status = 'sending' and sent_at is null
       and coalesce((metadata ->> 'claimed_at')::timestamptz, created_at) < now() - interval '5 minutes';
    for r in select k.* from app.atend_channels k
              where k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())
              order by k.next_send_at nulls first limit greatest(1, least(coalesce(p_limit, 10), 50))
              for update skip locked loop
      select msg.* into m from app.atend_messages msg
       where msg.channel_id = r.id and msg.direction = 'out' and not msg.is_internal and msg.delivery_status = 'pending' and msg.send_after <= now()
       order by msg.send_after, msg.created_at limit 1 for update skip locked;
      if not found then continue; end if;
      update app.atend_messages set delivery_status = 'sending', attempts = attempts + 1, metadata = metadata || jsonb_build_object('claimed_at', now())
       where id = m.id;
      -- ritmo + até 50% aleatório (envio com cara de pessoa, não de robô)
      update app.atend_channels set next_send_at = now() + make_interval(secs => r.send_interval_ms * (1 + random() * 0.5) / 1000.0) where id = r.id;
      v := v || jsonb_build_array(jsonb_build_object('id', m.id, 'canalId', r.id, 'provedor', r.provider, 'instancia', r.external_instance_id,
             'telefone', (select ct.phone_digits from app.atend_conversations cv join app.atend_contacts ct on ct.id = cv.contact_id where cv.id = m.conversation_id),
             'texto', m.body, 'midia', m.media_ref, 'tentativas', m.attempts + 1));
    end loop;
    return v;
  end $f$;

  create function app.edge_atend_mark_outbound(p_message_id uuid, p_ok boolean, p_external_id text default null, p_error text default null) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_st text;
  begin
    update app.atend_messages m
       set delivery_status = case when p_ok then 'sent' when m.attempts >= 3 then 'failed' else 'pending' end,
           sent_at = case when p_ok then now() else null end,
           external_id = case when p_ok then coalesce(nullif(btrim(p_external_id), ''), m.external_id) else m.external_id end,
           send_after = case when p_ok then m.send_after else now() + make_interval(mins => m.attempts) end,
           error = case when p_ok then null else left(coalesce(nullif(btrim(p_error), ''), 'erro'), 500) end
     where m.id = p_message_id and m.delivery_status = 'sending'
    returning m.delivery_status into v_st;
    return coalesce(v_st, 'ignorado');
  end $f$;

  create function app.edge_atend_reserve_ai(p_conversation_id uuid, p_last_inbound timestamptz) returns boolean
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  begin
    update app.atend_conversations c set ai_running_until = now() + interval '90 seconds'
     where c.id = p_conversation_id and c.status = 'ai'
       and (c.ai_running_until is null or c.ai_running_until < now())
       and (p_last_inbound is null or c.last_inbound_at is null or c.last_inbound_at <= p_last_inbound);
    return found;
  end $f$;

  create function app.edge_atend_ai_usage(p_church_id uuid, p_in bigint, p_out bigint, p_cost numeric) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    insert into app.atend_ai_usage (church_id, day, calls, tokens_in, tokens_out, cost_usd)
    values (p_church_id, current_date, 1, greatest(coalesce(p_in, 0), 0), greatest(coalesce(p_out, 0), 0), greatest(coalesce(p_cost, 0), 0))
    on conflict (church_id, day) do update set calls = app.atend_ai_usage.calls + 1,
      tokens_in = app.atend_ai_usage.tokens_in + excluded.tokens_in, tokens_out = app.atend_ai_usage.tokens_out + excluded.tokens_out,
      cost_usd = app.atend_ai_usage.cost_usd + excluded.cost_usd, updated_at = now();
    return private.atend_ai_situation(p_church_id);
  end $f$;

  -- 13. RPCs do app (authenticated): sempre conta ativa + acesso ativo à igreja + permissão pela regra única v39_pode
  create function app.atend_inbox(p_church_id uuid, p_status text default null) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.view');
          v_sens boolean := coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false);
  begin
    return coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'status', c.status, 'tema', c.topic, 'sensivel', c.sensitivity = 'sensitive',
               'nome', coalesce(p.preferred_name, p.full_name, ct.wa_name), 'telefone', ct.phone_digits, 'vinculo', ct.link_status,
               'pessoaId', ct.person_id, 'previa', c.last_preview, 'naoLidas', c.unread_count, 'ultimaEm', c.last_message_at,
               'atendente', c.assigned_user_account_id, 'precisaHumano', c.needs_human) order by c.last_message_at desc nulls last)
        from app.atend_conversations c join app.atend_contacts ct on ct.id = c.contact_id
        left join app.people p on p.id = ct.person_id
       where c.church_id = p_church_id and (p_status is null or c.status = p_status)
         and (c.sensitivity = 'standard' or v_sens or c.assigned_user_account_id is not distinct from v_me and v_me is not null)), '[]'::jsonb);
  end $f$;

  create function app.atend_conversation_messages(p_church_id uuid, p_conversation_id uuid, p_limit integer default 100) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.view'); c app.atend_conversations;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id and church_id = p_church_id;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.sensitivity = 'sensitive' then
      if not (coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false) or c.assigned_user_account_id is not distinct from v_me and v_me is not null) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Conversa sensivel');
      end if;
      perform private.v39_audit_log(p_church_id, 'sensitive_access', 'atend_conversation_read', 'app', 'atend_conversations', c.id::text,
                                    (select person_id from app.atend_contacts where id = c.contact_id), 'sensitive', 'success', null, '{}'::jsonb);
    end if;
    return coalesce((
      select jsonb_agg(x.j order by x.created_at)
        from (select m.created_at, jsonb_build_object('id', m.id, 'direcao', m.direction, 'autor', m.author, 'tipo', m.msg_type,
                       'texto', case when m.redacted_at is null then m.body end, 'removida', m.redacted_at is not null,
                       'interna', m.is_internal, 'status', m.delivery_status, 'em', m.created_at) j
                from app.atend_messages m where m.conversation_id = c.id
               order by m.created_at desc limit greatest(1, least(coalesce(p_limit, 100), 500))) x), '[]'::jsonb);
  end $f$;

  create function app.atend_reply(p_church_id uuid, p_conversation_id uuid, p_text text, p_internal boolean default false) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); c app.atend_conversations; v_id uuid; v_pause integer;
          v_int boolean := coalesce(p_internal, false);
  begin
    select * into c from app.atend_conversations where id = p_conversation_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.sensitivity = 'sensitive' and not (coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false) or c.assigned_user_account_id is not distinct from v_me and v_me is not null) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Conversa sensivel');
    end if;
    if c.status = 'closed' then perform app.raise_domain_error('CONVERSATION_CLOSED', 'Conversa encerrada'); end if;
    if length(btrim(coalesce(p_text, ''))) = 0 or char_length(p_text) > 4000 then perform app.raise_domain_error('TEXT_INVALID', 'Texto vazio ou longo demais'); end if;
    select ai_pause_minutes into v_pause from app.atend_settings where church_id = p_church_id;
    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, author_user_account_id, msg_type, body, is_internal, delivery_status)
    values (p_church_id, c.channel_id, c.id, 'out', 'human', v_me, 'text', btrim(p_text), v_int, case when v_int then 'internal' else 'pending' end)
    returning id into v_id;
    if not v_int then
      update app.atend_conversations
         set status = 'human', assigned_user_account_id = coalesce(assigned_user_account_id, v_me), needs_human = false, waiting_team_since = null,
             ai_paused_until = now() + make_interval(mins => coalesce(v_pause, 30)), unread_count = 0, last_message_at = now(), updated_at = now()
       where id = c.id;
    end if;
    return jsonb_build_object('mensagemId', v_id);
  end $f$;

  create function app.atend_close(p_church_id uuid, p_conversation_id uuid, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); c app.atend_conversations;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into c from app.atend_conversations where id = p_conversation_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.sensitivity = 'sensitive' and not (coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false) or c.assigned_user_account_id is not distinct from v_me and v_me is not null) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Conversa sensivel');
    end if;
    if c.status = 'closed' then perform app.raise_domain_error('ALREADY_CLOSED', 'Conversa ja encerrada'); end if;
    update app.atend_conversations
       set status = 'closed', closed_at = now(), closed_by_user_account_id = v_me, close_reason = btrim(p_reason),
           ai_context = '{}'::jsonb, waiting_team_since = null, needs_human = false, updated_at = now()
     where id = c.id;
    perform private.atend_log(p_church_id, 'conversation', c.id, 'closed', btrim(p_reason), jsonb_build_object('status_anterior', c.status));
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.atend_mark_sensitive(p_church_id uuid, p_conversation_id uuid, p_topic text, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); c app.atend_conversations;
  begin
    if p_topic is null or p_topic not in ('prayer', 'counseling', 'other_sensitive') then perform app.raise_domain_error('TOPIC_INVALID', 'Tema invalido'); end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into c from app.atend_conversations where id = p_conversation_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    update app.atend_conversations
       set sensitivity = 'sensitive', topic = p_topic, last_preview = null,
           status = case when status = 'ai' then 'waiting' else status end,
           waiting_team_since = case when status = 'ai' then now() else waiting_team_since end, updated_at = now()
     where id = c.id;
    perform private.atend_log(p_church_id, 'conversation', c.id, 'marked_sensitive', btrim(p_reason), jsonb_build_object('topic', p_topic));
    perform private.v39_audit_log(p_church_id, 'privacy', 'atend_marked_sensitive', 'app', 'atend_conversations', c.id::text,
                                  (select person_id from app.atend_contacts where id = c.contact_id), 'sensitive', 'success', btrim(p_reason), '{}'::jsonb);
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.atend_contact_link(p_church_id uuid, p_contact_id uuid, p_person_id uuid, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); ct app.atend_contacts;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into ct from app.atend_contacts where id = p_contact_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Contato nao encontrado'); end if;
    if not exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id
                    where p.id = p_person_id and p.status = 'active' and p.anonymized_at is null
                      and cp.church_id = p_church_id and cp.ended_at is null and cp.status not in ('closed', 'transferred')) then
      perform app.raise_domain_error('PERSON_NOT_IN_CHURCH', 'Pessoa nao pertence a esta igreja');
    end if;
    update app.atend_contacts set person_id = p_person_id, link_status = 'linked', link_method = 'manual', linked_at = now(),
           linked_by_user_account_id = v_me, updated_at = now() where id = ct.id;
    perform private.atend_log(p_church_id, 'contact', ct.id, 'linked_manual', btrim(p_reason),
                              jsonb_build_object('person_id', p_person_id, 'anterior', ct.person_id, 'status_anterior', ct.link_status));
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.atend_contact_promote_visitor(p_church_id uuid, p_contact_id uuid, p_full_name text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); ct app.atend_contacts; v_j jsonb; v_p uuid;
  begin
    select * into ct from app.atend_contacts where id = p_contact_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Contato nao encontrado'); end if;
    if ct.person_id is not null then perform app.raise_domain_error('CONTACT_ALREADY_LINKED', 'Contato ja ligado a uma pessoa'); end if;
    -- mesmo caminho do cadastro normal: app.create_person confere people.create e duplicidade (CPF / nome + telefone)
    v_j := app.create_person(p_church_id, jsonb_build_object('full_name', btrim(coalesce(p_full_name, '')), 'church_status', 'visiting',
                                                             'whatsapp', (private.atend_phone_keys(ct.phone_digits))[1]));
    v_p := (v_j ->> 'person_id')::uuid;
    update app.atend_contacts set person_id = v_p, link_status = 'linked', link_method = 'visitor_created', linked_at = now(),
           linked_by_user_account_id = v_me, updated_at = now() where id = ct.id;
    perform private.atend_log(p_church_id, 'contact', ct.id, 'promoted_visitor', null, jsonb_build_object('person_id', v_p));
    return jsonb_build_object('personId', v_p);
  end $f$;

  create function app.atend_knowledge_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_id uuid := nullif(p ->> 'id', '')::uuid;
  begin
    if length(btrim(coalesce(p ->> 'pergunta', ''))) = 0 or length(btrim(coalesce(p ->> 'resposta', ''))) = 0 then
      perform app.raise_domain_error('REQUIRED_FIELD', 'Pergunta e resposta obrigatorias');
    end if;
    if v_id is null then
      insert into app.atend_knowledge (church_id, topic, question, answer, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, nullif(btrim(p ->> 'tema'), ''), btrim(p ->> 'pergunta'), btrim(p ->> 'resposta'), v_me, v_me) returning id into v_id;
    else
      update app.atend_knowledge set topic = nullif(btrim(p ->> 'tema'), ''), question = btrim(p ->> 'pergunta'), answer = btrim(p ->> 'resposta'),
             is_active = coalesce((p ->> 'ativo')::boolean, is_active), updated_at = now(), updated_by_user_account_id = v_me
       where id = v_id and church_id = p_church_id;
      if not found then perform app.raise_domain_error('NOT_FOUND', 'Item nao encontrado'); end if;
    end if;
    perform private.atend_log(p_church_id, 'knowledge', v_id, 'saved', null, '{}'::jsonb);
    return jsonb_build_object('id', v_id);
  end $f$;

  -- 13b. mensagens automáticas: menu (app) e enfileirar (Edge / jobs dos módulos)
  create function app.atend_automations_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((
      select jsonb_agg(jsonb_build_object('acao', c.code, 'nome', c.name, 'descricao', c.description, 'modulo', c.source_module,
               'ligada', coalesce(a.enabled, false), 'mensagem', coalesce(a.template, c.default_template),
               'frequencia', coalesce(a.frequency, c.default_frequency), 'antecedenciaHoras', coalesce(a.lead_hours, c.default_lead_hours),
               'intervaloMinimoHoras', coalesce(a.min_interval_hours, c.min_interval_hours), 'pisoIntervaloHoras', c.min_interval_hours,
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code
                                 and s.created_at > now() - interval '30 days')) order by c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active), '[]'::jsonb);
  end $f$;

  create function app.atend_automation_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); c app.atend_automation_catalog; a app.atend_automations;
          v_freq text; v_int integer; v_lead integer; v_tpl text;
  begin
    select * into c from app.atend_automation_catalog where code = p ->> 'acao' and is_active;
    if not found then perform app.raise_domain_error('ACTION_NOT_FOUND', 'Acao nao encontrada'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = c.code for update;
    v_freq := coalesce(nullif(p ->> 'frequencia', ''), a.frequency, c.default_frequency);
    v_int  := coalesce((p ->> 'intervaloMinimoHoras')::integer, a.min_interval_hours, c.min_interval_hours);
    v_lead := coalesce((p ->> 'antecedenciaHoras')::integer, a.lead_hours, c.default_lead_hours);
    v_tpl  := coalesce(nullif(btrim(p ->> 'mensagem'), ''), a.template, c.default_template);
    if v_freq not in ('once', 'daily', 'weekly', 'monthly') then perform app.raise_domain_error('FREQUENCY_INVALID', 'Frequencia invalida'); end if;
    if v_int < c.min_interval_hours then
      perform app.raise_domain_error('INTERVAL_TOO_SHORT', 'Intervalo minimo desta acao: ' || c.min_interval_hours || ' h (protege o numero contra bloqueio)');
    end if;
    if v_lead not between 0 and 336 then perform app.raise_domain_error('LEAD_INVALID', 'Antecedencia invalida'); end if;
    insert into app.atend_automations (church_id, action_code, enabled, template, frequency, lead_hours, min_interval_hours, updated_by_user_account_id)
    values (p_church_id, c.code, coalesce((p ->> 'ligada')::boolean, false), v_tpl, v_freq, v_lead, v_int, v_me)
    on conflict (church_id, action_code) do update set enabled = coalesce((p ->> 'ligada')::boolean, app.atend_automations.enabled),
       template = excluded.template, frequency = excluded.frequency, lead_hours = excluded.lead_hours,
       min_interval_hours = excluded.min_interval_hours, updated_at = now(), updated_by_user_account_id = v_me
    returning * into a;
    perform private.atend_log(p_church_id, 'automation', a.id, 'saved', null,
                              jsonb_build_object('acao', c.code, 'ligada', a.enabled, 'frequencia', a.frequency, 'intervalo_h', a.min_interval_hours));
    return jsonb_build_object('id', a.id, 'ligada', a.enabled);
  end $f$;

  -- quem chama (job do módulo de origem) informa a pessoa e uma referência única (ex.: 'gc:<encontro>:<pessoa>').
  -- Devolve: enfileirada | desligada | sem_canal | pessoa_fora | sem_telefone | sem_permissao | recusou | duplicada |
  --          frequencia | limite_pessoa | limite_canal
  create function app.edge_atend_enqueue_auto(p_church_id uuid, p_action text, p_person_id uuid, p_ref_key text,
                                              p_body text default null, p_when timestamptz default null) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; s app.atend_settings; k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations;
          v_phone text; v_allowed boolean; v_digits text; v_tz text; v_local timestamp; v_after timestamptz; v_body text; v_name text;
          v_msg uuid; v_p uuid; v_n integer;
  begin
    if length(btrim(coalesce(p_ref_key, ''))) = 0 then perform app.raise_domain_error('REF_REQUIRED', 'Referencia obrigatoria'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or not a.enabled then return 'desligada'; end if;
    select * into s from app.atend_settings where church_id = p_church_id;
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador'
     order by (connection_status = 'connected') desc, created_at limit 1;
    if not found then return 'sem_canal'; end if;
    select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_name
      from app.people p join app.church_people cp on cp.person_id = p.id
     where p.id = p_person_id and p.status = 'active' and p.anonymized_at is null
       and cp.church_id = p_church_id and cp.ended_at is null and cp.status not in ('closed', 'transferred')
     limit 1;
    if not found then return 'pessoa_fora'; end if;
    select pc.normalized_value, pc.contact_allowed into v_phone, v_allowed from app.person_contacts pc
     where pc.person_id = p_person_id and pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
       and length(regexp_replace(coalesce(pc.normalized_value, ''), '\D', '', 'g')) between 10 and 11
     order by (pc.contact_type = 'whatsapp') desc, pc.is_primary desc nulls last, pc.created_at desc limit 1;
    if v_phone is null then return 'sem_telefone'; end if;
    if not coalesce(v_allowed, false) then return 'sem_permissao'; end if;
    v_digits := '55' || regexp_replace(v_phone, '\D', '', 'g');
    select * into ct from app.atend_contacts
     where church_id = p_church_id and private.atend_phone_keys(phone_digits) && private.atend_phone_keys(v_digits)
     order by (person_id = p_person_id) desc nulls last, created_at limit 1;
    if not found then
      insert into app.atend_contacts (church_id, phone_digits, person_id, link_status, link_method, linked_at)
      values (p_church_id, v_digits, p_person_id, 'linked', 'auto_phone', now()) returning * into ct;
    end if;
    if ct.opted_out_at is not null then return 'recusou'; end if;
    if exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and ref_key = btrim(p_ref_key)) then
      return 'duplicada';
    end if;
    if exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and person_id = p_person_id
                 and created_at > now() - make_interval(hours => a.min_interval_hours)) then
      return 'frequencia';
    end if;
    select count(*) into v_n from app.atend_auto_sends where church_id = p_church_id and person_id = p_person_id and created_at > now() - interval '24 hours';
    if v_n >= coalesce(s.auto_max_per_person_day, 2) then return 'limite_pessoa'; end if;
    select count(*) into v_n from app.atend_auto_sends where channel_id = k.id and created_at > now() - interval '24 hours';
    if v_n >= k.daily_auto_limit then return 'limite_canal'; end if;

    -- janela de envio no fuso da igreja: antes do início vai para o início; depois do fim, para o início do dia seguinte
    select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = p_church_id;
    v_local := coalesce(p_when, now()) at time zone v_tz;
    if extract(hour from v_local) < coalesce(s.auto_window_start, 8) then
      v_local := date_trunc('day', v_local) + make_interval(hours => coalesce(s.auto_window_start, 8));
    elsif extract(hour from v_local) >= coalesce(s.auto_window_end, 21) then
      v_local := date_trunc('day', v_local) + interval '1 day' + make_interval(hours => coalesce(s.auto_window_start, 8));
    end if;
    v_after := (v_local at time zone v_tz) + make_interval(secs => floor(random() * 120));

    v_body := replace(coalesce(nullif(btrim(p_body), ''), a.template), '{nome}', coalesce(v_name, ''));
    if not exists (select 1 from app.atend_auto_sends where church_id = p_church_id and contact_id = ct.id) then
      v_body := v_body || E'\n\nPara não receber mensagens automáticas, responda SAIR.';
    end if;

    select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
    if not found then
      insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic)
      values (p_church_id, k.id, ct.id, case when coalesce(s.ai_enabled, false) and k.ai_enabled then 'ai' else 'human' end, 'general')
      returning * into cv;
    end if;
    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
    values (p_church_id, k.id, cv.id, 'out', 'system', 'text', left(v_body, 8000), 'pending', v_after,
            jsonb_build_object('automacao', p_action, 'ref', btrim(p_ref_key)))
    returning id into v_msg;
    insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id)
    values (p_church_id, k.id, p_action, p_person_id, ct.id, btrim(p_ref_key), v_msg);
    return 'enfileirada';
  end $f$;

  -- 14. grants: internas fechadas; Edge só service_role; app para authenticated (cada função confere tudo)
  revoke all on function app.edge_atend_enqueue_auto(uuid, text, uuid, text, text, timestamptz) from public, anon, authenticated;
  grant execute on function app.edge_atend_enqueue_auto(uuid, text, uuid, text, text, timestamptz) to service_role;
  revoke all on function app.atend_automations_list(uuid), app.atend_automation_save(uuid, jsonb) from public, anon;
  grant execute on function app.atend_automations_list(uuid), app.atend_automation_save(uuid, jsonb) to authenticated;
  revoke all on function private.atend_phone_keys(text), private.atend_match(uuid, text), private.atend_need(uuid, text),
                         private.atend_log(uuid, text, uuid, text, text, jsonb), private.atend_ai_situation(uuid), private.atend_retention_run()
    from public, anon, authenticated;
  revoke all on function app.edge_atend_channel_by_hash(text), app.edge_atend_inbound(uuid, text, text, text, text, text, text),
                         app.edge_atend_channel_event(uuid, text, text, timestamptz, jsonb), app.edge_atend_claim_outbound(integer),
                         app.edge_atend_mark_outbound(uuid, boolean, text, text), app.edge_atend_reserve_ai(uuid, timestamptz),
                         app.edge_atend_ai_usage(uuid, bigint, bigint, numeric)
    from public, anon, authenticated;
  grant execute on function app.edge_atend_channel_by_hash(text), app.edge_atend_inbound(uuid, text, text, text, text, text, text),
                            app.edge_atend_channel_event(uuid, text, text, timestamptz, jsonb), app.edge_atend_claim_outbound(integer),
                            app.edge_atend_mark_outbound(uuid, boolean, text, text), app.edge_atend_reserve_ai(uuid, timestamptz),
                            app.edge_atend_ai_usage(uuid, bigint, bigint, numeric)
    to service_role;
  revoke all on function app.atend_inbox(uuid, text), app.atend_conversation_messages(uuid, uuid, integer), app.atend_reply(uuid, uuid, text, boolean),
                         app.atend_close(uuid, uuid, text), app.atend_mark_sensitive(uuid, uuid, text, text), app.atend_contact_link(uuid, uuid, uuid, text),
                         app.atend_contact_promote_visitor(uuid, uuid, text), app.atend_knowledge_save(uuid, jsonb)
    from public, anon;
  grant execute on function app.atend_inbox(uuid, text), app.atend_conversation_messages(uuid, uuid, integer), app.atend_reply(uuid, uuid, text, boolean),
                            app.atend_close(uuid, uuid, text), app.atend_mark_sensitive(uuid, uuid, text, text), app.atend_contact_link(uuid, uuid, uuid, text),
                            app.atend_contact_promote_visitor(uuid, uuid, text), app.atend_knowledge_save(uuid, jsonb)
    to authenticated;

end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from pg_tables where schemaname = 'app' and tablename like 'atend\_%') = 12 as tabelas_12,
       (select bool_and(rowsecurity) from pg_tables where schemaname = 'app' and tablename like 'atend\_%') as rls_ligado,
       (select count(*) from app.permissions where code like 'atend.%') = 4 as permissoes_4,
       exists (select 1 from app.access_modules where code = 'atendimento') as modulo_criado,
       (select count(*) from app.atend_automation_catalog) = 9 as catalogo_automacoes_9,
       not has_function_privilege('authenticated', 'app.edge_atend_inbound(uuid,text,text,text,text,text,text)', 'execute') as edge_fechada,
       has_function_privilege('authenticated', 'app.atend_inbox(uuid,text)', 'execute') as app_liberado;
