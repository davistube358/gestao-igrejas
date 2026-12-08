-- ATEND_WA_4_teste_rollback: mensagem do culto/evento ligada aos Comunicados (imagem, público, envio programado, envio manual).
-- Testa dentro de uma transação e desfaz tudo. Se a ATEND_WA_2 ainda não estiver aplicada, aplica o corpo dela antes (também desfeito).
--   T1 estrutura; T2 permissões; T3 salvar sem programar; T4 imagem + programar = Comunicado ligado ao evento;
--   T5 módulo Mensagens vê e não edita; T6 fila com imagem; T7 desligar cancela; T8 enviar agora; T9 envio manual; T10 Storage; T11 privilégios.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_WA_4 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_au text; v_ev uuid; v_img text; v_b uuid; v_k uuid; v_p uuid; v_msg uuid; v_r text; v_res text := '';
begin
  if to_regprocedure('app.atend_channel_create(uuid,text,text)') is null then raise exception 'TESTE ATEND_WA_4: falta a ATEND_WA_1C'; end if;
  if to_regclass('app.church_event_messages') is not null then raise exception 'ATEND_WA_4 já está aplicado'; end if;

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
  -- só o usuário (sem trocar de papel): para conferir funções do schema private, que o papel authenticated não acessa direto
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au,
           coalesce((select string_agg(ap.code, ',') from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())), '') perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  if v_master is null then raise exception 'TESTE ATEND_WA_4: falta master'; end if;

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


  -- T1 estrutura
  if to_regclass('app.church_event_messages') is null then raise exception 'T1: tabela'; end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'image_path') then raise exception 'T1: imagem'; end if;
  begin
    insert into app.atend_broadcasts (church_id, title, body, audience, scheduled_at) values (v_ch, 'x', '', 'all', now() + interval '1 day');
    raise exception 'T1: comunicado sem texto e sem imagem passou';
  exception when check_violation then null;
  end;
  v_res := v_res || 'T1 ';

  -- T2 permissão: quem não administra cultos/eventos não lê nem grava; outra igreja não
  select ce.id into v_ev from app.church_events ce where ce.church_id = v_ch order by ce.created_at desc limit 1;
  if v_ev is null then raise exception 'TESTE ATEND_WA_4: igreja de teste sem evento'; end if;
  for v_au in select au from t_us loop
    if pg_temp.g_sub(v_au, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'false' then v_sem := v_au; exit; end if;
  end loop;
  if v_sem is not null then
    v_r := pg_temp.g_como(v_sem, format('select app.event_messages_list(%L)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: sem permissão leu: %', v_r; end if;
    v_r := pg_temp.g_como(v_sem, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'texto','oi')));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: sem permissão gravou: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_messages_list(%L)::text', gen_random_uuid()));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: outra igreja: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',gen_random_uuid(),'texto','oi')));
  if v_r not like 'X:%NOT_FOUND%' then raise exception 'T2: evento de fora: %', v_r; end if;
  v_res := v_res || 'T2' || case when v_sem is null then '(sem usuário sem permissão)' else '' end || ' ';

  -- T3 salvar sem programar (envio manual): guarda conteúdo, sem comunicado
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Culto da Família às 19h','publico','members','programar',false)));
  if v_r like 'X:%' or v_r::jsonb #>> '{mensagem,texto}' <> 'Culto da Família às 19h' or v_r::jsonb -> 'acao' <> 'null'::jsonb
     or v_r::jsonb #> '{mensagem,programado}' <> 'null'::jsonb then raise exception 'T3: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_messages_list(%L)::text', v_ch));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb -> 'itens') e where e ->> 'id' = v_ev::text) then raise exception 'T3 lista: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto',repeat('x', 1001))));
  if v_r not like 'X:%TEXT_INVALID%' then raise exception 'T3 texto longo: %', v_r; end if;
  v_res := v_res || 'T3 ';

  -- T4 imagem (só na pasta do evento e existente) + programar = Comunicado ligado ao evento; reprogramar usa o mesmo
  v_img := v_ch || '/eventos/' || v_ev || '/msg-teste.jpg';
  insert into storage.objects (bucket_id, name) values ('2gather-media', v_img);
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'imagem', v_ch || '/eventos/' || gen_random_uuid() || '/x.jpg')));
  if v_r not like 'X:%IMAGE_INVALID%' then raise exception 'T4 pasta: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'imagem', v_ch || '/eventos/' || v_ev || '/nao-existe.jpg')));
  if v_r not like 'X:%IMAGE_NOT_FOUND%' then raise exception 'T4 inexistente: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','','imagem',v_img,'publico','all','programar',true,'quando',now() - interval '1 hour')));
  if v_r not like 'X:%WHEN_INVALID%' then raise exception 'T4 passado: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','','imagem',v_img,'publico','all','programar',true,'quando',now() + interval '1 day')));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'programado' then raise exception 'T4 programar: %', v_r; end if;
  v_b := (v_r::jsonb #>> '{mensagem,programado,id}')::uuid;
  if not exists (select 1 from app.atend_broadcasts where id = v_b and source_type = 'church_event' and source_id = v_ev and image_path = v_img
                   and body = '' and audience = 'all' and status = 'scheduled') then raise exception 'T4: comunicado'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Venha! {nome}','publico','all','programar',true,'quando',now() + interval '2 days')));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'reprogramado' or (v_r::jsonb #>> '{mensagem,programado,id}')::uuid <> v_b
     or v_r::jsonb #>> '{mensagem,imagem}' <> v_img then raise exception 'T4 reprogramar: %', v_r; end if;
  if (select count(*) from app.atend_broadcasts where source_id = v_ev) <> 1 then raise exception 'T4: dois comunicados'; end if;
  v_res := v_res || 'T4 ';

  -- T5 módulo Mensagens: vê a origem, não edita (só pela tela do evento)
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb) e where e ->> 'id' = v_b::text and e #>> '{origem,id}' = v_ev::text
                                     and (e ->> 'imagem')::boolean) then raise exception 'T5 lista: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('id',v_b,'titulo','x','mensagem','y','publico','all','quando',now() + interval '3 days')));
  if v_r not like 'X:%BROADCAST_FROM_EVENT%' then raise exception 'T5: painel editou comunicado do evento: %', v_r; end if;
  v_res := v_res || 'T5 ';

  -- T6 envio com imagem: a fila grava a mensagem como imagem com o caminho do Storage (a Edge assina na hora)
  insert into app.atend_channels (church_id, provider, display_name, connection_status, unofficial_terms_version, unofficial_terms_accepted_at, daily_auto_limit, ai_enabled)
  values (v_ch, 'zapster_qr', 'Teste', 'connected', 'teste', now(), 50, false) returning id into v_k;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  update app.atend_settings set auto_window_start = 6, auto_window_end = 22, auto_max_per_person_day = 5 where church_id = v_ch;
  select cp.person_id into v_p from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.status in ('active','integrated','member','visiting') and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and (select f.allowed from private.atend_person_phone(cp.person_id) f)
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null
                       and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys((select f.digits from private.atend_person_phone(cp.person_id) f)))
   limit 1;
  if v_p is null then raise exception 'TESTE ATEND_WA_4: nenhuma pessoa com WhatsApp e permissão de contato na igreja de teste'; end if;
  if private.atend_broadcast_enqueue((select x from app.atend_broadcasts x where x.id = v_b), (select x from app.atend_channels x where x.id = v_k),
                                     (select x from app.atend_settings x where x.church_id = v_ch), v_p) <> 'enfileirada' then raise exception 'T6: não enfileirou'; end if;
  select message_id into v_msg from app.atend_broadcast_recipients where broadcast_id = v_b and person_id = v_p;
  if not exists (select 1 from app.atend_messages where id = v_msg and msg_type = 'image' and media_ref = 'sto:2gather-media/' || v_img
                   and body like 'Venha! %' and body not like '%{nome}%') then raise exception 'T6: mensagem com imagem'; end if;
  v_res := v_res || 'T6 ';

  -- T7 desligar o envio programado cancela (com motivo) o comunicado e o que não saiu
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Venha! {nome}','publico','all','programar',false)));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'cancelado' then raise exception 'T7: %', v_r; end if;
  if not exists (select 1 from app.atend_broadcasts where id = v_b and status = 'cancelled' and cancel_reason is not null) then raise exception 'T7: comunicado'; end if;
  if (select delivery_status from app.atend_messages where id = v_msg) <> 'cancelled' then raise exception 'T7: fila'; end if;
  v_res := v_res || 'T7 ';

  -- T8 enviar agora pelo número da igreja: novo comunicado para agora; sem número conectado recusa
  v_r := pg_temp.g_como(v_master, format('select app.event_message_send_now(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'programado' or (v_r::jsonb #>> '{mensagem,programado,id}')::uuid = v_b
     or (v_r::jsonb #>> '{mensagem,programado,quando}')::timestamptz > now() then raise exception 'T8: %', v_r; end if;
  update app.atend_channels set connection_status = 'disconnected' where id = v_k;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_send_now(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r not like 'X:%NO_CHANNEL%' then raise exception 'T8 sem número: %', v_r; end if;
  v_res := v_res || 'T8 ';

  -- T9 envio manual: lista um a um (consulta registrada) e marcar como enviada
  v_r := pg_temp.g_como(v_master, format('select app.event_message_recipients(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb -> 'itens') e where e ->> 'id' = v_p::text and e ->> 'fone' like '55%')
    then raise exception 'T9 lista: %', left(v_r, 200); end if;
  if not exists (select 1 from app.atend_history where church_id = v_ch and entity_type = 'event_message' and action = 'recipients_viewed') then raise exception 'T9: histórico da consulta'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_mark_manual(%L, %L, %L, %L, 3)::text', v_ch, 'church_event', v_ev, 'zap'));
  if v_r not like 'X:%MODE_INVALID%' then raise exception 'T9 modo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_mark_manual(%L, %L, %L, %L, 3)::text', v_ch, 'church_event', v_ev, 'lista'));
  if v_r like 'X:%' or v_r::jsonb #>> '{mensagem,manual,modo}' <> 'lista' or (v_r::jsonb #>> '{mensagem,manual,quantidade}')::int <> 3 then raise exception 'T9 marcar: %', v_r; end if;
  v_res := v_res || 'T9 ';

  -- T10 Storage: pasta eventos grava só quem administra cultos/eventos e só em culto/evento da igreja
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'insert'));
  if v_r <> 'true' then raise exception 'T10: master não grava: %', v_r; end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_ch || '/eventos/' || gen_random_uuid() || '/x.jpg', 'insert'));
  if v_r <> 'false' then raise exception 'T10: gravou em evento inexistente'; end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'delete'));
  if v_r <> 'false' then raise exception 'T10: apagou'; end if;
  if v_sem is not null then
    v_r := pg_temp.g_sub(v_sem, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'insert'));
    if v_r <> 'false' then raise exception 'T10: sem permissão gravou'; end if;
  end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_ch || '/gcs/x/y.jpg', 'insert'));
  if v_r <> 'false' then raise exception 'T10: regra antiga mudou (gcs)'; end if;
  v_res := v_res || 'T10 ';

  -- T11 nada privado aberto
  if has_function_privilege('authenticated', 'private.evmsg_json(app.church_event_messages)', 'execute') then raise exception 'T11: privado aberto'; end if;
  if has_function_privilege('anon', 'app.event_message_save(uuid,jsonb)', 'execute') then raise exception 'T11: anon grava'; end if;
  if has_table_privilege('authenticated', 'app.church_event_messages', 'select') then raise exception 'T11: tabela aberta'; end if;
  v_res := v_res || 'T11 ';


  raise exception 'TESTE ATEND_WA_4 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
