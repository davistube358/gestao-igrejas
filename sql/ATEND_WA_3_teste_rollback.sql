-- ATEND_WA_3_teste_rollback: módulo Mensagens — o painel decide (manual/automático/agendado) e o banco dispara a partir dos módulos.
-- Testa dentro de uma transação e desfaz tudo. Se a ATEND_WA_2 ainda não estiver aplicada, aplica o corpo dela antes (também desfeito).
--   T1 catálogo com variáveis; T2 "desde quando" o ponto está automático; T3 troca das variáveis;
--   T4 disparo de ponta a ponta (aniversário agendado), uma vez só por fato, ponto manual não dispara, fato antigo não dispara;
--   T5 chave geral da igreja (só Configurar, motivo, não enfileira, Edge segura a fila, religar, histórico);
--   T6 todas as consultas dos módulos rodam, tick e cron; T7 permissões.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_WA_3 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sec text; v_k uuid; v_p uuid; v_msg uuid; v_j jsonb; v_r text; v_res text := ''; v_n int; v_hoje date; v_ref text;
  v_code text; v_mode text;
begin
  if to_regprocedure('app.atend_channel_create(uuid,text,text)') is null then raise exception 'TESTE ATEND_WA_3: falta a ATEND_WA_1C'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'auto_paused') then
    raise exception 'ATEND_WA_3 já está aplicado'; end if;

  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au,
           coalesce((select string_agg(ap.code, ',') from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())), '') perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  select au into v_sec from t_us where perfis like '%secretary%' and perfis not similar to '%(master|pastor)%' limit 1;
  if v_master is null then raise exception 'TESTE ATEND_WA_3: falta master'; end if;

  -- ATEND_WA_2 ainda não aplicada: roda o corpo dela aqui (desfeito no fim)
  if to_regclass('app.atend_broadcasts') is null then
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

  end if;

  -- ===== ATEND_WA_3 · corpo (igual no teste e no aplicar) =====
  -- Módulo Mensagens: o painel decide (manual / automático / agendado) e o banco dispara a partir dos módulos.
  -- Os módulos não são alterados: o despachante só LÊ os fatos deles a cada 5 minutos e põe na fila com as travas do número.

  -- 1) chave geral da igreja: pausa todos os envios automáticos e agendados (e segura o que já está na fila)
  alter table app.atend_settings
    add column auto_paused boolean not null default false,
    add column auto_paused_at timestamptz,
    add column auto_paused_by_user_account_id uuid references app.user_accounts(id),
    add column auto_pause_reason text,
    add constraint atend_settings_pause_chk check (not auto_paused or (auto_paused_at is not null and length(btrim(coalesce(auto_pause_reason, ''))) > 0));

  -- 2) desde quando o ponto está automático: fatos anteriores à escolha nunca disparam
  alter table app.atend_automations add column active_since timestamptz;
  update app.atend_automations set active_since = now() where mode <> 'manual';
  create or replace function private.atend_automations_since() returns trigger
  language plpgsql set search_path to 'pg_catalog' as $f$
  begin
    if new.mode = 'manual' then new.active_since := null;
    elsif tg_op = 'INSERT' then new.active_since := now();
    elsif old.mode is distinct from new.mode then new.active_since := now();
    end if;
    return new;
  end $f$;
  create trigger atend_automations_since before insert or update of mode on app.atend_automations
    for each row execute function private.atend_automations_since();

  -- 3) variáveis de cada ponto ({nome}, {data}, {hora}...) e textos padrão com elas (texto já salvo pela igreja não muda)
  alter table app.atend_automation_catalog add column variables text[] not null default array['nome']::text[];
  update app.atend_automation_catalog c set variables = x.v, default_template = coalesce(x.t, c.default_template)
    from (values
      ('visitante_boas_vindas', array['nome'], null::text),
      ('gc_falta_ausente', array['nome','gc'], 'Oi, {nome}! Sentimos sua falta no GC {gc}. Está tudo bem? Se precisar de algo, é só responder.'),
      ('lv_convite_visita', array['nome'], null),
      ('lv_visita_combinada', array['nome','data','hora'], 'Oi, {nome}! Lembrando da nossa visita combinada para {data} às {hora}.'),
      ('escala_lembrete', array['nome','gc','funcao','data','hora'], 'Oi, {nome}! Lembrete: você está na escala do GC {gc} ({funcao}) em {data} às {hora}.'),
      ('kids_escala', array['nome','sala','data','hora'], 'Olá, {nome}! Você está na escala do Kids ({sala}) em {data} às {hora}. Confirme pelo app 2Gather, em "Minhas escalas".'),
      ('kids_lembrete', array['nome','crianca','hora'], 'Oi, {nome}! A entrada de {crianca} no Kids foi registrada às {hora}.'),
      ('evento_lembrete', array['nome','evento','data','hora','local'], 'Oi, {nome}! Lembrete: {evento} em {data} às {hora}.'),
      ('treinamento_convite', array['nome','treinamento','data','hora'], 'Olá, {nome}! Você foi convidado(a) para {treinamento}, em {data} às {hora}. Os detalhes estão no app 2Gather.'),
      ('treinamento_lembrete', array['nome','treinamento','data','hora'], 'Oi, {nome}! Lembrete: {treinamento} em {data} às {hora}.'),
      ('inst_agendamento', array['nome','data','hora'], 'Olá, {nome}! Seu atendimento no Instituto foi agendado para {data} às {hora}. Guarde esta mensagem.'),
      ('est_comprovante', array['nome','data'], 'Olá, {nome}! Registramos a sua retirada em {data}. Qualquer dúvida, responda por aqui.'),
      ('aniversario', array['nome'], null),
      ('financeiro_compromisso', array['nome','data','valor'], 'Oi, {nome}! Lembrete: a parcela do seu compromisso vence em {data}.')
    ) as x(code, v, t) where c.code = x.code;

  -- 4) fatos já tratados por ponto (um fato nunca dispara duas vezes; guarda o motivo de não ter ido)
  create table app.atend_dispatch_facts (
    id bigint generated always as identity primary key,
    church_id uuid not null references app.churches(id),
    action_code text not null references app.atend_automation_catalog(code),
    ref_key text not null,
    person_id uuid references app.people(id),
    result text not null check (result in ('enfileirada','duplicada','frequencia','sem_telefone','sem_permissao','recusou','pessoa_fora')),
    created_at timestamptz not null default now(),
    unique (church_id, action_code, ref_key));
  create index atend_dispatch_facts_church_dt on app.atend_dispatch_facts (church_id, created_at desc);
  alter table app.atend_dispatch_facts enable row level security;
  revoke all on table app.atend_dispatch_facts from public, anon, authenticated;

  -- 5) fila: com a chave geral pausada, enfileirar responde 'pausada' (resto igual à ATEND_WA_1)
  create or replace function app.edge_atend_enqueue_auto(p_church_id uuid, p_action text, p_person_id uuid, p_ref_key text, p_body text default null, p_when timestamptz default null)
  returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; s app.atend_settings; k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations;
          v_phone text; v_allowed boolean; v_digits text; v_tz text; v_local timestamp; v_after timestamptz; v_body text; v_name text;
          v_msg uuid; v_n integer;
  begin
    if length(btrim(coalesce(p_ref_key, ''))) = 0 then perform app.raise_domain_error('REF_REQUIRED', 'Referencia obrigatoria'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or not a.enabled then return 'desligada'; end if;
    select * into s from app.atend_settings where church_id = p_church_id;
    if coalesce(s.auto_paused, false) then return 'pausada'; end if;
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

  -- 6) a Edge não pega mensagem automática (author 'system') de igreja pausada; respostas da equipe e da IA continuam
  create or replace function app.edge_atend_claim_outbound(p_limit integer default 10) returns jsonb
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
         and not (msg.author = 'system' and exists (select 1 from app.atend_settings st where st.church_id = msg.church_id and st.auto_paused))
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

  -- comunicados: igreja com a chave geral pausada não solta lote (resto igual à ATEND_WA_2)
  create or replace function private.atend_broadcast_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare b app.atend_broadcasts; k app.atend_channels; s app.atend_settings; v_tz text; v_h numeric; v_cap integer; v_p uuid; v_tot integer := 0;
  begin
    for b in select * from app.atend_broadcasts where status in ('scheduled','sending') and scheduled_at <= now() order by scheduled_at for update skip locked loop
      select * into k from app.atend_channels where church_id = b.church_id and is_active and provider <> 'simulador' and connection_status = 'connected' order by created_at limit 1;
      continue when not found;
      select * into s from app.atend_settings where church_id = b.church_id;
      continue when coalesce(s.auto_paused, false);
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

  -- tick: mensagem automática de igreja pausada não conta como trabalho (resto igual à ATEND_WA_2)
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
                      and not (m.author = 'system' and exists (select 1 from app.atend_settings st where st.church_id = m.church_id and st.auto_paused))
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

  -- 7) texto: troca as variáveis do ponto; {nome} fica para a fila (ela sabe o nome da pessoa); variável sem valor some
  create or replace function private.atend_render(p_tpl text, p_vars jsonb) returns text
  language plpgsql immutable set search_path to 'pg_catalog' as $f$
  declare v text := coalesce(p_tpl, ''); k text; x text;
  begin
    for k, x in select e.key, e.value from jsonb_each_text(coalesce(p_vars, '{}'::jsonb)) e loop
      continue when k = 'nome';
      v := replace(v, '{' || k || '}', coalesce(x, ''));
    end loop;
    return regexp_replace(v, '\{(?!nome\})[a-z_]+\}', '', 'g');
  end $f$;

  -- 8) despachante único: confere o modo escolhido no painel, monta o texto e chama a fila (com todas as travas)
  create or replace function private.atend_dispatch(p_church_id uuid, p_action text, p_person_id uuid, p_ref text, p_vars jsonb, p_when timestamptz default null)
  returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; v_tpl text; v_r text;
  begin
    if p_person_id is null or length(btrim(coalesce(p_ref, ''))) = 0 then return 'sem_pessoa'; end if;
    if exists (select 1 from app.atend_dispatch_facts where church_id = p_church_id and action_code = p_action and ref_key = p_ref) then return 'ja_tratado'; end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or a.mode = 'manual' then return 'manual'; end if;
    select coalesce(nullif(btrim(a.template), ''), c.default_template) into v_tpl from app.atend_automation_catalog c where c.code = p_action;
    v_r := app.edge_atend_enqueue_auto(p_church_id, p_action, p_person_id, p_ref, private.atend_render(v_tpl, p_vars), p_when);
    if v_r in ('enfileirada','duplicada','frequencia','sem_telefone','sem_permissao','recusou','pessoa_fora') then
      insert into app.atend_dispatch_facts (church_id, action_code, ref_key, person_id, result)
      values (p_church_id, p_action, p_ref, p_person_id, v_r) on conflict do nothing;
    end if;
    return v_r;
  end $f$;

  -- 9) o que cada módulo informa: automático = fato novo (desde a escolha, até 48 h); agendado = data futura menos a antecedência
  create or replace function private.atend_dispatch_candidates(a app.atend_automations)
  returns table (pessoa uuid, ref text, vars jsonb, quando timestamptz)
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  #variable_conflict use_column
  declare v_tz text; v_since timestamptz; v_lead interval; v_hour integer; v_today date; v_now_local timestamp; c app.atend_automation_catalog;
  begin
    select coalesce(nullif(ch.timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches ch where ch.id = a.church_id;
    v_tz := coalesce(v_tz, 'America/Sao_Paulo');
    select * into c from app.atend_automation_catalog where code = a.action_code;
    v_since := greatest(coalesce(a.active_since, now()), now() - interval '48 hours');
    v_lead := make_interval(hours => coalesce(a.lead_hours, c.default_lead_hours, 0));
    v_hour := coalesce(a.send_hour, c.default_send_hour, 9);
    v_now_local := now() at time zone v_tz;
    v_today := v_now_local::date;

    if a.mode = 'automatic' then
      if a.action_code = 'visitante_boas_vindas' then
        return query select cp.person_id, 'cp:' || cp.id, '{}'::jsonb, null::timestamptz
          from app.church_people cp
         where cp.church_id = a.church_id and cp.status = 'visiting' and cp.ended_at is null and cp.created_at >= v_since;
      elsif a.action_code = 'gc_falta_ausente' then
        return query select f.person_id, 'gcf:' || f.id,
            jsonb_build_object('gc', regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i')), null::timestamptz
          from app.gc_absence_followups f left join app.growth_groups g on g.id = f.growth_group_id
         where f.church_id = a.church_id and f.status = 'contacting' and f.created_at >= v_since;
      elsif a.action_code = 'kids_lembrete' then
        return query select k.brought_by_person_id, 'kc:' || k.id,
            jsonb_build_object('crianca', coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)),
                               'hora', to_char(k.checked_in_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_checkins k join app.people p on p.id = k.child_person_id
         where k.church_id = a.church_id and k.status = 'present' and k.brought_by_person_id is not null and k.checked_in_at >= v_since;
      elsif a.action_code = 'lv_convite_visita' then
        return query select j.person_id, 'lvj:' || j.id, '{}'::jsonb, null::timestamptz
          from app.life_home_journeys j
         where j.church_id = a.church_id and j.status in ('waiting_assignment','assigned','in_progress') and j.accepts_home_visit and j.created_at >= v_since;
      elsif a.action_code = 'treinamento_convite' then
        return query select tp.person_id, 'trn:' || m.id || ':' || tp.person_id,
            jsonb_build_object('treinamento', m.title,
              'data', to_char(case when m.recurrence = 'semanal' and m.first_date < v_today
                                   then m.first_date + (7 * ceil((v_today - m.first_date) / 7.0))::integer else m.first_date end, 'DD/MM'),
              'hora', coalesce(to_char(m.start_time, 'HH24:MI'), '')), null::timestamptz
          from app.training_meeting_participants tp join app.training_meetings m on m.id = tp.meeting_id
         where m.church_id = a.church_id and not coalesce(m.deleted, false) and tp.person_id is not null and tp.created_at >= v_since;
      elsif a.action_code = 'inst_agendamento' then
        return query select i.patient_person_id, 'ia:' || i.id,
            jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', coalesce(to_char(i.start_time, 'HH24:MI'), '')), null::timestamptz
          from app.institute_appointments i
         where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.patient_person_id is not null
           and i.appointment_date >= v_today and i.created_at >= v_since;
      elsif a.action_code = 'est_comprovante' then
        return query
          select d.beneficiary_person_id, 'sd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.solidarity_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.patient_person_id, 'pd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.pharmacy_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.beneficiary_person_id, 'md:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.market_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since;
      elsif a.action_code = 'escala_lembrete' then
        return query select s.person_id, 'gma:' || s.id,
            jsonb_build_object('gc', regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i'),
              'funcao', case s.assignment_type when 'worship' then 'louvor' when 'preacher' then 'palavra' when 'final_prayer' then 'oração final'
                          when 'tithes_offerings' then 'dízimos e ofertas' when 'announcements' then 'avisos' when 'activity' then 'atividade'
                          else coalesce(nullif(btrim(s.title), ''), 'escala') end,
              'data', to_char(m.meeting_date, 'DD/MM'), 'hora', coalesce(to_char(m.starts_at, 'HH24:MI'), '')), null::timestamptz
          from app.growth_group_meeting_assignments s join app.growth_group_meetings m on m.id = s.meeting_id
          left join app.growth_groups g on g.id = m.growth_group_id
         where m.church_id = a.church_id and s.status = 'assigned' and s.person_id is not null and m.status in ('planned','open')
           and m.meeting_date >= v_today and s.created_at >= v_since;
      elsif a.action_code = 'kids_escala' then
        return query select st.person_id, 'kes:' || st.id,
            jsonb_build_object('sala', r.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id join app.church_events e on e.id = r.event_id
         where st.church_id = a.church_id and st.status = 'active' and e.status in ('planned','open') and e.starts_at > now() and st.created_at >= v_since;
      end if;

    elsif a.mode = 'scheduled' then
      if a.action_code = 'lv_visita_combinada' then
        return query select x.person_id, 'lvc:' || x.id || ':' || x.agreed_next_date,
            jsonb_build_object('data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select j.id, j.person_id, j.agreed_next_date, ((j.agreed_next_date + coalesce(j.agreed_next_time, time '19:00')) at time zone v_tz) ts
                  from app.life_home_journeys j
                 where j.church_id = a.church_id and j.status in ('assigned','in_progress') and j.agreed_next_date is not null) x
         where x.ts > now() and x.ts - v_lead <= now();
      elsif a.action_code = 'escala_lembrete' then
        return query select x.person_id, 'gmal:' || x.id,
            jsonb_build_object('gc', x.gc, 'funcao', x.funcao, 'data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select s.id, s.person_id, regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i') gc,
                       case s.assignment_type when 'worship' then 'louvor' when 'preacher' then 'palavra' when 'final_prayer' then 'oração final'
                         when 'tithes_offerings' then 'dízimos e ofertas' when 'announcements' then 'avisos' when 'activity' then 'atividade'
                         else coalesce(nullif(btrim(s.title), ''), 'escala') end funcao,
                       ((m.meeting_date + coalesce(m.starts_at, time '19:30')) at time zone v_tz) ts
                  from app.growth_group_meeting_assignments s join app.growth_group_meetings m on m.id = s.meeting_id
                  left join app.growth_groups g on g.id = m.growth_group_id
                 where m.church_id = a.church_id and s.status = 'assigned' and s.person_id is not null and m.status in ('planned','open')
                   and m.meeting_date >= v_today) x
         where x.ts > now() and x.ts - v_lead <= now();
      elsif a.action_code = 'kids_escala' then
        return query select st.person_id, 'kesl:' || st.id,
            jsonb_build_object('sala', r.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id join app.church_events e on e.id = r.event_id
         where st.church_id = a.church_id and st.status = 'active' and e.status in ('planned','open') and e.starts_at > now() and e.starts_at - v_lead <= now();
      elsif a.action_code = 'evento_lembrete' then
        return query select p.person_id, 'cep:' || p.id,
            jsonb_build_object('evento', e.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI'),
                               'local', coalesce(e.location_text, '')), null::timestamptz
          from app.church_event_participants p join app.church_events e on e.id = p.event_id
         where e.church_id = a.church_id and e.status in ('planned','open') and p.registration_status in ('registered','confirmed') and p.person_id is not null
           and e.starts_at > now() and e.starts_at - v_lead <= now();
      elsif a.action_code = 'treinamento_lembrete' then
        return query select tp.person_id, 'trnl:' || o.mid || ':' || tp.person_id || ':' || o.d,
            jsonb_build_object('treinamento', o.title, 'data', to_char(o.d, 'DD/MM'), 'hora', to_char(o.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select m.id mid, m.title, gs::date d, ((gs::date + coalesce(m.start_time, time '19:30')) at time zone v_tz) ts
                  from app.training_meetings m
                  cross join lateral generate_series(m.first_date::timestamp,
                         (case when m.recurrence = 'semanal'
                               then least(coalesce(m.until_date, m.first_date + 371), m.first_date + 7 * (coalesce(nullif(m.occurrence_count, 0), 53) - 1), v_today + 15)
                               else m.first_date end)::timestamp,
                         interval '7 days') gs
                 where m.church_id = a.church_id and not coalesce(m.deleted, false) and m.first_date is not null) o
          join app.training_meeting_participants tp on tp.meeting_id = o.mid and tp.person_id is not null
         where o.ts > now() and o.ts - v_lead <= now();
      elsif a.action_code = 'aniversario' then
        if v_now_local >= v_today + make_interval(hours => v_hour) then
          return query select distinct p.id, 'aniv:' || p.id || ':' || extract(year from v_today)::integer, '{}'::jsonb, null::timestamptz
            from app.people p join app.church_people cp on cp.person_id = p.id
           where cp.church_id = a.church_id and cp.status = 'active' and cp.ended_at is null
             and p.status = 'active' and p.anonymized_at is null and p.birth_date is not null
             and extract(month from p.birth_date) = extract(month from v_today) and extract(day from p.birth_date) = extract(day from v_today);
        end if;
      elsif a.action_code = 'financeiro_compromisso' then
        return query select fc.person_id, 'fci:' || i.id,
            jsonb_build_object('data', to_char(i.due_on, 'DD/MM'),
                               'valor', replace(to_char(i.expected_amount - i.received_amount, 'FM9999999990.00'), '.', ',')), null::timestamptz
          from app.financial_commitment_installments i join app.financial_commitments fc on fc.id = i.commitment_id
         where fc.church_id = a.church_id and i.status in ('pending','due_soon') and i.due_on >= v_today
           and ((i.due_on - ceil(extract(epoch from v_lead) / 86400.0)::integer) + make_interval(hours => v_hour)) <= v_now_local;
      end if;
    end if;
    return;
  end $f$;

  -- 10) rodada: para cada ponto automático/agendado de igreja não pausada e com número conectado
  create or replace function private.atend_dispatch_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; r record; v_tot integer := 0; v_n integer; v_r text;
  begin
    for a in select x.* from app.atend_automations x
               join app.atend_automation_catalog c on c.code = x.action_code and c.is_active and c.listed and c.trigger_kind <> 'manual_only'
               left join app.atend_settings s on s.church_id = x.church_id
              where x.mode <> 'manual' and x.mode = any (c.modes_allowed) and not coalesce(s.auto_paused, false)
                and exists (select 1 from app.atend_channels k where k.church_id = x.church_id and k.is_active and k.provider <> 'simulador'
                              and k.connection_status = 'connected')
              order by x.church_id, c.sort_order loop
      v_n := 0;
      begin
        for r in select cd.* from private.atend_dispatch_candidates(a) cd
                  where cd.pessoa is not null
                    and not exists (select 1 from app.atend_dispatch_facts f where f.church_id = a.church_id and f.action_code = a.action_code and f.ref_key = cd.ref) loop
          exit when v_n >= 200;
          v_r := private.atend_dispatch(a.church_id, a.action_code, r.pessoa, r.ref, r.vars, r.quando);
          if v_r = 'enfileirada' then v_tot := v_tot + 1; end if;
          exit when v_r in ('limite_canal', 'sem_canal', 'pausada', 'desligada', 'manual');
          v_n := v_n + 1;
        end loop;
      exception when others then
        raise warning 'ATEND_WA_3: disparo % da igreja % (%)', a.action_code, a.church_id, sqlerrm;
      end;
    end loop;
    return v_tot;
  end $f$;

  -- pg_cron a cada 5 min; respeita a fila geral (private.atend_cfg.ativo) e não roda duas vezes ao mesmo tempo
  create or replace function private.atend_dispatch_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare c private.atend_cfg;
  begin
    select * into c from private.atend_cfg where id;
    if not found or not c.ativo then return 'desligado'; end if;
    if not pg_try_advisory_xact_lock(hashtext('atend_dispatch_run')) then return 'ocupado'; end if;
    return 'enfileiradas:' || private.atend_dispatch_run();
  end $f$;

  -- 11) telas: chave geral, resumo do que foi e do que não foi, e o modo de cada ponto para os módulos mostrarem a etiqueta
  create or replace function app.atend_dispatch_summary(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings;
  begin
    select * into s from app.atend_settings where church_id = p_church_id;
    return jsonb_build_object(
      'pausada', coalesce(s.auto_paused, false), 'pausadaEm', s.auto_paused_at, 'motivoPausa', s.auto_pause_reason,
      'pausadaPor', (select coalesce(nullif(btrim(p.preferred_name), ''), p.full_name) from app.user_accounts ua join app.people p on p.id = ua.person_id
                      where ua.id = s.auto_paused_by_user_account_id),
      'filaLigada', coalesce((select ativo from private.atend_cfg where id), false),
      'numeroConectado', exists (select 1 from app.atend_channels k where k.church_id = p_church_id and k.is_active and k.provider <> 'simulador'
                                   and k.connection_status = 'connected'),
      'naFila', (select count(*) from app.atend_messages m where m.church_id = p_church_id and m.author = 'system' and m.delivery_status = 'pending'),
      'pontos', coalesce((select jsonb_object_agg(x.action_code, x.j) from (
          select f.action_code, jsonb_build_object(
                   'enfileiradas', count(*) filter (where f.result = 'enfileirada'),
                   'naoEnviadas', count(*) filter (where f.result <> 'enfileirada'),
                   'ultimo', max(f.created_at),
                   'motivos', coalesce((select jsonb_object_agg(g.result, g.n) from (
                       select f2.result, count(*) n from app.atend_dispatch_facts f2
                        where f2.church_id = p_church_id and f2.action_code = f.action_code and f2.result <> 'enfileirada'
                          and f2.created_at > now() - interval '30 days' group by f2.result) g), '{}'::jsonb)) j
            from app.atend_dispatch_facts f
           where f.church_id = p_church_id and f.created_at > now() - interval '30 days'
           group by f.action_code) x), '{}'::jsonb));
  end $f$;

  create or replace function app.atend_auto_pause(p_church_id uuid, p_paused boolean, p_reason text default null) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    if p_paused is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe se liga ou pausa os envios'); end if;
    if p_paused and length(btrim(coalesce(p_reason, ''))) < 3 then
      perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo da pausa'); end if;
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    update app.atend_settings set auto_paused = p_paused,
           auto_paused_at = case when p_paused then now() end,
           auto_paused_by_user_account_id = case when p_paused then v_me end,
           auto_pause_reason = case when p_paused then left(btrim(p_reason), 300) end,
           updated_at = now(), updated_by_user_account_id = v_me
     where church_id = p_church_id;
    perform private.atend_log(p_church_id, 'settings', p_church_id, case when p_paused then 'auto_paused' else 'auto_resumed' end,
                              case when p_paused then left(btrim(p_reason), 300) end, jsonb_build_object('pausada', p_paused));
    return app.atend_dispatch_summary(p_church_id);
  end $f$;

  -- qualquer usuário ativo da igreja lê o modo de cada ponto (etiqueta "Envio automático ligado" nos módulos); não vê textos nem números
  create or replace function app.atend_points_mode(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if app.current_user_account_id() is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a igreja'); end if;
    return jsonb_build_object(
      'pausada', coalesce((select auto_paused from app.atend_settings where church_id = p_church_id), false),
      'pontos', coalesce((select jsonb_object_agg(c.code, coalesce(a.mode, 'manual'))
                            from app.atend_automation_catalog c
                            left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
                           where c.is_active and c.listed), '{}'::jsonb));
  end $f$;

  -- lista do painel: igual à ATEND_WA_2 + variáveis do ponto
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
               'horaEnvio', coalesce(a.send_hour, c.default_send_hour), 'variaveis', to_jsonb(c.variables),
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code and s.created_at > now() - interval '30 days'))
             order by c.source_module, c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active and c.listed), '[]'::jsonb);
  end $f$;

  revoke all on function private.atend_automations_since(), private.atend_render(text, jsonb),
    private.atend_dispatch(uuid, text, uuid, text, jsonb, timestamptz), private.atend_dispatch_candidates(app.atend_automations),
    private.atend_dispatch_run(), private.atend_dispatch_tick() from public, anon, authenticated;
  revoke all on function app.edge_atend_enqueue_auto(uuid, text, uuid, text, text, timestamptz), app.edge_atend_claim_outbound(integer) from public, anon, authenticated;
  revoke all on function app.atend_dispatch_summary(uuid), app.atend_auto_pause(uuid, boolean, text), app.atend_points_mode(uuid) from public, anon;
  grant execute on function app.atend_dispatch_summary(uuid), app.atend_auto_pause(uuid, boolean, text), app.atend_points_mode(uuid) to authenticated;

  -- 12) agendamento: rodada dos módulos a cada 5 minutos
  perform cron.schedule('v39-atend-disparos', '*/5 * * * *', 'select private.atend_dispatch_tick()');
  -- ===== fim do corpo =====

  -- ===== testes ATEND_WA_3 =====
  -- T1 catálogo com variáveis por ponto; a lista do painel mostra as variáveis
  v_r := pg_temp.g_como(v_master, format('select app.atend_automations_list(%L)::text', v_ch));
  if v_r like 'X:%' then raise exception 'T1 lista: %', v_r; end if;
  if not exists (select 1 from jsonb_array_elements(v_r::jsonb) e where e ->> 'acao' = 'lv_visita_combinada' and (e -> 'variaveis') ? 'data') then
    raise exception 'T1: variáveis do ponto não vieram'; end if;
  if (select default_template from app.atend_automation_catalog where code = 'escala_lembrete') not like '%{funcao}%' then raise exception 'T1: texto padrão'; end if;
  v_res := v_res || 'T1 ';

  -- T2 "desde quando": ligar marca a hora; voltar para manual limpa (fatos antigos nunca disparam)
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"aniversario","modo":"scheduled","horaEnvio":0}'));
  if v_r like 'X:%' then raise exception 'T2 salvar: %', v_r; end if;
  if (select active_since from app.atend_automations where church_id = v_ch and action_code = 'aniversario') is null then raise exception 'T2: sem active_since'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"kids_lembrete","modo":"automatic"}'));
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"kids_lembrete","modo":"manual"}'));
  if (select active_since from app.atend_automations where church_id = v_ch and action_code = 'kids_lembrete') is not null then raise exception 'T2: manual com active_since'; end if;
  v_res := v_res || 'T2 ';

  -- T3 texto: troca variáveis, some com variável sem valor, deixa {nome} para a fila
  if private.atend_render('Oi {nome}, {data} às {hora}{xyz}', '{"data":"01/02","hora":"19:30","nome":"ZZ"}'::jsonb) <> 'Oi {nome}, 01/02 às 19:30' then
    raise exception 'T3: %', private.atend_render('Oi {nome}, {data} às {hora}{xyz}', '{"data":"01/02","hora":"19:30","nome":"ZZ"}'::jsonb); end if;
  v_res := v_res || 'T3 ';

  -- T4 disparo de ponta a ponta (aniversário agendado): número conectado, pessoa alcançável, uma vez só por fato
  insert into app.atend_channels (church_id, provider, display_name, connection_status, unofficial_terms_version, unofficial_terms_accepted_at, daily_auto_limit, ai_enabled)
  values (v_ch, 'zapster_qr', 'Teste', 'connected', 'teste', now(), 50, false) returning id into v_k;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  update app.atend_settings set auto_window_start = 6, auto_window_end = 22, auto_max_per_person_day = 5 where church_id = v_ch;
  select cp.person_id into v_p from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.status = 'active' and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and (select f.allowed from private.atend_person_phone(cp.person_id) f)
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null
                       and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys((select f.digits from private.atend_person_phone(cp.person_id) f)))
   limit 1;
  if v_p is null then raise exception 'TESTE ATEND_WA_3: nenhuma pessoa com WhatsApp e permissão de contato na igreja de teste'; end if;
  v_hoje := (now() at time zone 'America/Sao_Paulo')::date;
  update app.people set birth_date = make_date(case when extract(month from v_hoje) = 2 and extract(day from v_hoje) = 29 then 1992 else 1990 end,
                                               extract(month from v_hoje)::integer, extract(day from v_hoje)::integer) where id = v_p;
  v_ref := 'aniv:' || v_p || ':' || extract(year from v_hoje)::integer;
  v_n := private.atend_dispatch_run();
  select message_id into v_msg from app.atend_auto_sends where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref;
  if v_msg is null then raise exception 'T4: aniversário não entrou na fila (rodada=%; fato=%)', v_n,
    (select result from app.atend_dispatch_facts where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref); end if;
  if (select author || '/' || delivery_status from app.atend_messages where id = v_msg) <> 'system/pending' then raise exception 'T4: mensagem fora da fila'; end if;
  if exists (select 1 from app.atend_messages where id = v_msg and body ~ '\{[a-z_]+\}') then raise exception 'T4: variável não trocada'; end if;
  if (select result from app.atend_dispatch_facts where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref) <> 'enfileirada' then raise exception 'T4: fato'; end if;
  v_n := private.atend_dispatch_run();
  if (select count(*) from app.atend_auto_sends where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref) <> 1 then raise exception 'T4: disparou duas vezes'; end if;
  if private.atend_dispatch(v_ch, 'aniversario', v_p, v_ref, '{}'::jsonb) <> 'ja_tratado' then raise exception 'T4: fato repetido'; end if;
  if private.atend_dispatch(v_ch, 'visitante_boas_vindas', v_p, 'teste:manual', '{}'::jsonb) <> 'manual' then raise exception 'T4: ponto manual disparou'; end if;
  -- visitante automático: só fato novo (depois de ligar)
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"visitante_boas_vindas","modo":"automatic"}'));
  if v_r like 'X:%' then raise exception 'T4 visitante: %', v_r; end if;
  select count(*) into v_n from private.atend_dispatch_candidates(
    (select x from app.atend_automations x where x.church_id = v_ch and x.action_code = 'visitante_boas_vindas'));
  if v_n > 0 then raise exception 'T4: visitante antigo virou fato novo (%)', v_n; end if;
  v_res := v_res || 'T4 ';

  -- T5 chave geral: só "Configurar"; pausa exige motivo; pausada não enfileira, não roda e segura a fila; religar volta
  if v_sec is not null then
    v_r := pg_temp.g_como(v_sec, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, 'teste'));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T5: secretaria pausou: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, ''));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T5 sem motivo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, 'número em manutenção'));
  if v_r like 'X:%' or not (v_r::jsonb ->> 'pausada')::boolean or v_r::jsonb ->> 'motivoPausa' <> 'número em manutenção' then raise exception 'T5 pausar: %', v_r; end if;
  if app.edge_atend_enqueue_auto(v_ch, 'aniversario', v_p, 'teste:pausa') <> 'pausada' then raise exception 'T5: enfileirou pausada'; end if;
  update app.atend_messages set send_after = now() - interval '1 minute' where id = v_msg;
  update app.atend_channels set next_send_at = null where id = v_k;
  v_j := app.edge_atend_claim_outbound(50);
  if exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'canalId' = v_k::text) then raise exception 'T5: Edge pegou mensagem de igreja pausada'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, false, null)::text', v_ch));
  if v_r like 'X:%' or (v_r::jsonb ->> 'pausada')::boolean or v_r::jsonb ->> 'motivoPausa' is not null then raise exception 'T5 religar: %', v_r; end if;
  if (v_r::jsonb #>> '{pontos,aniversario,enfileiradas}')::integer < 1 then raise exception 'T5 resumo: %', v_r; end if;
  update app.atend_channels set next_send_at = null where id = v_k;
  v_j := app.edge_atend_claim_outbound(50);
  if not exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'canalId' = v_k::text) then raise exception 'T5: religado e a Edge não pegou'; end if;
  if (select count(*) from app.atend_history where church_id = v_ch and action in ('auto_paused', 'auto_resumed')) < 2 then raise exception 'T5: histórico'; end if;
  v_res := v_res || 'T5 ';

  -- T6 todas as consultas dos módulos compilam e rodam (cada ponto × cada modo permitido)
  for v_code, v_mode in select c.code, m from app.atend_automation_catalog c cross join lateral unnest(c.modes_allowed) m
                         where c.listed and c.trigger_kind <> 'manual_only' and m <> 'manual' loop
    begin
      perform count(*) from private.atend_dispatch_candidates(jsonb_populate_record(null::app.atend_automations,
        jsonb_build_object('church_id', v_ch, 'action_code', v_code, 'mode', v_mode, 'active_since', now() - interval '30 days', 'lead_hours', 336, 'send_hour', 0)));
    exception when others then raise exception 'T6 % / %: %', v_code, v_mode, sqlerrm;
    end;
  end loop;
  v_r := private.atend_dispatch_tick();
  if v_r not in ('desligado', 'ocupado') and v_r not like 'enfileiradas:%' then raise exception 'T6 tick: %', v_r; end if;
  perform private.atend_tick();
  if not exists (select 1 from cron.job where jobname = 'v39-atend-disparos' and schedule = '*/5 * * * *') then raise exception 'T6: cron'; end if;
  v_res := v_res || 'T6 ';

  -- T7 permissões: módulos leem só o modo; nada privado aberto
  v_r := pg_temp.g_como(coalesce(v_sec, v_master), format('select app.atend_points_mode(%L)::text', v_ch));
  if v_r like 'X:%' or (v_r::jsonb #>> '{pontos,aniversario}') <> 'scheduled' then raise exception 'T7 modo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_points_mode(%L)::text', gen_random_uuid()));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T7: outra igreja: %', v_r; end if;
  if has_function_privilege('authenticated', 'private.atend_dispatch_run()', 'execute') then raise exception 'T7: authenticated roda a rodada'; end if;
  if has_function_privilege('authenticated', 'app.edge_atend_enqueue_auto(uuid,text,uuid,text,text,timestamptz)', 'execute') then raise exception 'T7: authenticated enfileira'; end if;
  if has_function_privilege('anon', 'app.atend_auto_pause(uuid,boolean,text)', 'execute') then raise exception 'T7: anon pausa'; end if;
  if has_table_privilege('authenticated', 'app.atend_dispatch_facts', 'select') then raise exception 'T7: fatos abertos'; end if;
  if not has_function_privilege('service_role', 'app.edge_atend_claim_outbound(integer)', 'execute') then raise exception 'T7: Edge perdeu a fila'; end if;
  v_res := v_res || 'T7';


  raise exception 'TESTE ATEND_WA_3 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
