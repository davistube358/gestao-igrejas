-- =====================================================================
-- MIN_ESC_1 · Indisponibilidade (calendário) + escala por evento em todos os ministérios · APLICAR
-- 18/12/2026 · pedido do Diogo (chat):
--   1. todo ministério tem o painel em que o MEMBRO marca os dias em que não pode servir (calendário);
--      só o LÍDER (e master/pastor) vê as indisponibilidades.
--   2. todo ministério (menos o Kids, que tem salas) ganha, como o Kids, a escala por evento: o líder cria/edita
--      o evento e informa quem participa e a função; a pessoa confirma ou diz que não pode (com motivo).
-- Decisões do DATA (seguindo o Kids): só quem tem login e está na equipe ativa é escalado; nada se apaga
--   (marcar de novo = nova linha; tirar = status 'cancelled'/'removed' com motivo); indisponível NÃO bloqueia a
--   escala (o líder decide), mas o líder é avisado; quem sai da equipe sai das escalas futuras.
-- Requer KIDS_4 (v39_notify, v39_kids_notify_leaders, v39_kids_audit, v39_kids_whatsapp).
-- Reverter: MIN_ESC_1_reverter.sql
-- =====================================================================
begin;

-- MINESC1-BODY-BEGIN
do $g$
begin
  if to_regprocedure('private.v39_kids_notify_leaders(uuid,uuid,text,text,text,text,uuid,jsonb)') is null then
    raise exception 'MIN_ESC_1 ABORTADO: KIDS_4 nao aplicado. Nada foi alterado.';
  end if;
  if to_regclass('app.ministry_unavailable_days') is not null or to_regclass('app.ministry_event_staff') is not null then
    raise exception 'MIN_ESC_1 ABORTADO: MIN_ESC_1 ja aplicado. Nada foi alterado.';
  end if;
end $g$;

-- A. tabelas ---------------------------------------------------------------
create table app.ministry_unavailable_days (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  ministry_id uuid not null references app.ministries(id) on update restrict on delete restrict,
  person_id uuid not null references app.people(id) on update restrict on delete restrict,
  day date not null,
  reason text,
  status text not null default 'active',
  cancelled_at timestamptz,
  created_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint ministry_unavailable_days_status_check check (status in ('active','cancelled')),
  constraint ministry_unavailable_days_cancel_check check (status <> 'cancelled' or cancelled_at is not null)
);
create unique index ministry_unavailable_days_active_uidx on app.ministry_unavailable_days (ministry_id, person_id, day) where status = 'active';
create index ministry_unavailable_days_min_day_idx on app.ministry_unavailable_days (ministry_id, day) where status = 'active';
create trigger ministry_unavailable_days_set_updated_at before update on app.ministry_unavailable_days for each row execute function app.set_updated_at();
alter table app.ministry_unavailable_days enable row level security;
revoke all on app.ministry_unavailable_days from public, anon, authenticated;

create table app.ministry_event_staff (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  ministry_id uuid not null references app.ministries(id) on update restrict on delete restrict,
  event_id uuid not null references app.church_events(id) on update restrict on delete restrict,
  person_id uuid not null references app.people(id) on update restrict on delete restrict,
  function_id uuid references app.ministry_functions(id) on update restrict on delete restrict,
  staff_role text not null,
  status text not null default 'active',
  removed_at timestamptz,
  removed_reason text,
  response_status text not null default 'pending',
  responded_at timestamptz,
  decline_reason text,
  whatsapp_sent_at timestamptz,
  created_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  updated_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint ministry_event_staff_status_check check (status in ('active','removed')),
  constraint ministry_event_staff_response_check check (response_status in ('pending','confirmed','declined')),
  constraint ministry_event_staff_removed_check check (status <> 'removed' or (removed_at is not null and removed_reason is not null)),
  constraint ministry_event_staff_decline_check check (response_status <> 'declined' or (decline_reason is not null and responded_at is not null))
);
create unique index ministry_event_staff_active_uidx on app.ministry_event_staff (event_id, person_id) where status = 'active';
create index ministry_event_staff_person_idx on app.ministry_event_staff (person_id, status);
create index ministry_event_staff_min_idx on app.ministry_event_staff (ministry_id, event_id);
create trigger ministry_event_staff_set_updated_at before update on app.ministry_event_staff for each row execute function app.set_updated_at();
alter table app.ministry_event_staff enable row level security;
revoke all on app.ministry_event_staff from public, anon, authenticated;

create or replace function private.v39_min_esc_no_delete() returns trigger
language plpgsql security definer set search_path = pg_catalog, app as $f$
begin
  perform app.raise_domain_error('MIN_ESC_NO_DELETE', 'Nada se apaga: cancele ou retire com motivo');
  return old;
end $f$;
create trigger trg_v39_min_unavail_no_delete before delete on app.ministry_unavailable_days for each row execute function private.v39_min_esc_no_delete();
create trigger trg_v39_min_staff_no_delete before delete on app.ministry_event_staff for each row execute function private.v39_min_esc_no_delete();

-- B. apoio -----------------------------------------------------------------
create or replace function private.v39_min_tz(p_church_id uuid) returns text
language sql stable security definer set search_path = pg_catalog, app as $f$
  select coalesce(nullif((select timezone from app.churches where id = p_church_id), ''), 'America/Sao_Paulo')
$f$;

-- ministério comum (não Kids) e ativo; devolve a linha
create or replace function private.v39_min_esc_need(p_church_id uuid, p_ministry_id uuid, p_level text) returns app.ministries
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries;
begin
  perform private.v39_min_need(p_church_id, p_ministry_id, p_level);
  select * into m from app.ministries where id = p_ministry_id;
  if m.id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  return m;
end $f$;

create or replace function private.v39_min_esc_event_ok(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns app.church_events
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare e app.church_events;
begin
  select * into e from app.church_events where id = p_event_id and church_id = p_church_id and ministry_id = p_ministry_id;
  if e.id is null then perform app.raise_domain_error('EVENT_NOT_FOUND', 'Evento do ministerio nao encontrado'); end if;
  return e;
end $f$;

create or replace function private.v39_min_esc_label(e app.church_events) returns text
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select e.name || ' · ' || to_char(e.starts_at at time zone private.v39_min_tz(e.church_id), 'DD/MM HH24:MI')
$f$;

-- pessoa do usuário logado
create or replace function private.v39_min_esc_me() returns uuid
language sql stable security definer set search_path = pg_catalog, app as $f$
  select ua.person_id from app.user_accounts ua where ua.id = app.current_user_account_id() and ua.status = 'active'
$f$;

-- a pessoa está na equipe ativa (ou é líder/auxiliar) do ministério?
create or replace function private.v39_min_esc_na_equipe(p_ministry_id uuid, p_person uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person and mm.status = 'active')
      or exists (select 1 from app.ministries m where m.id = p_ministry_id and p_person in (m.leader_person_id, m.assistant_person_id))
$f$;

-- C. indisponibilidade -----------------------------------------------------
-- meus dias (o próprio membro)
create or replace function app.v39_min_unavail_my(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_pes uuid := private.v39_min_esc_me(); v_tz text := private.v39_min_tz(p_church_id);
begin
  perform private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  return jsonb_build_object(
    'podeMarcar', v_pes is not null and private.v39_min_esc_na_equipe(p_ministry_id, v_pes),
    'dias', coalesce((select jsonb_agg(jsonb_build_object('dia', u.day, 'motivo', u.reason) order by u.day)
                        from app.ministry_unavailable_days u
                       where u.ministry_id = p_ministry_id and u.person_id = v_pes and u.status = 'active'
                         and u.day >= (now() at time zone v_tz)::date), '[]'::jsonb));
end $f$;

-- marcar / desmarcar dias (só para si mesmo)
create or replace function app.v39_min_unavail_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid := private.v39_min_esc_me(); v_min uuid := nullif(p->>'ministerioId', '')::uuid;
  m app.ministries; v_tz text := private.v39_min_tz(p_church_id); v_hoje date; it jsonb; v_dia date; v_motivo text; x record; v_conf jsonb := '[]'::jsonb; v_n integer := 0;
begin
  m := private.v39_min_esc_need(p_church_id, v_min, 'volunteer');
  v_hoje := (now() at time zone v_tz)::date;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;
  if v_pes is null or not private.v39_min_esc_na_equipe(v_min, v_pes) then
    perform app.raise_domain_error('MIN_NOT_MEMBER', 'So quem esta na equipe do ministerio marca indisponibilidade');
  end if;
  for it in select * from jsonb_array_elements(coalesce(p->'marcar', '[]'::jsonb)) loop
    v_dia := nullif(it->>'dia', '')::date; v_motivo := left(nullif(btrim(it->>'motivo'), ''), 300);
    if v_dia is null or v_dia < v_hoje or v_dia > v_hoje + 400 then perform app.raise_domain_error('MIN_UNAVAIL_DATE_INVALID', 'Dia invalido (use de hoje ate 400 dias)'); end if;
    if exists (select 1 from app.ministry_unavailable_days where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active') then
      update app.ministry_unavailable_days set reason = v_motivo where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active';
    else
      insert into app.ministry_unavailable_days (church_id, ministry_id, person_id, day, reason, created_by_user_account_id) values (p_church_id, v_min, v_pes, v_dia, v_motivo, v_me);
      v_n := v_n + 1;
    end if;
    -- já está escalado nesse dia? avisa o líder (a pessoa também vê o alerta na resposta)
    for x in select s.id, e.id ev, e.name, e.starts_at, s.staff_role from app.ministry_event_staff s join app.church_events e on e.id = s.event_id
              where s.ministry_id = v_min and s.person_id = v_pes and s.status = 'active' and e.status not in ('completed','cancelled')
                and (e.starts_at at time zone v_tz)::date = v_dia loop
      v_conf := v_conf || jsonb_build_object('staffId', x.id, 'eventoId', x.ev, 'evento', x.name, 'inicio', x.starts_at, 'funcao', x.staff_role);
      perform private.v39_kids_notify_leaders(p_church_id, v_min, 'min_indisponivel_escalado', 'Escalado(a) em dia de indisponibilidade',
                (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_pes) || ' marcou que não pode em ' || to_char(v_dia, 'DD/MM') || ' e está escalado(a) em ' || x.name || '.',
                'ministry_event_staff', x.id, jsonb_build_object('event_id', x.ev, 'ministry_id', v_min));
    end loop;
  end loop;
  for it in select * from jsonb_array_elements(coalesce(p->'desmarcar', '[]'::jsonb)) loop
    v_dia := nullif(it #>> '{}', '')::date;
    update app.ministry_unavailable_days set status = 'cancelled', cancelled_at = now()
     where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active';
  end loop;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_unavailability_set', 'ministry_unavailable_days', v_min, v_pes, 'standard', null,
                                 jsonb_build_object('novos', v_n, 'desmarcados', jsonb_array_length(coalesce(p->'desmarcar', '[]'::jsonb))));
  return jsonb_build_object('ok', true, 'conflitos', v_conf) || app.v39_min_unavail_my(p_church_id, v_min);
end $f$;

-- o líder (e master/pastor) vê de toda a equipe; o membro comum NÃO
create or replace function app.v39_min_unavail_team(p_church_id uuid, p_ministry_id uuid, p_de date default null, p_ate date default null) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_tz text := private.v39_min_tz(p_church_id); v_de date; v_ate date;
begin
  perform private.v39_min_esc_need(p_church_id, p_ministry_id, 'leader');
  v_de := coalesce(p_de, (now() at time zone v_tz)::date); v_ate := coalesce(p_ate, v_de + 180);
  return coalesce((select jsonb_agg(jsonb_build_object('pessoaId', u.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                                                       'dia', u.day, 'motivo', u.reason) order by u.day, p.full_name)
                     from app.ministry_unavailable_days u join app.people p on p.id = u.person_id
                    where u.ministry_id = p_ministry_id and u.status = 'active' and u.day between v_de and v_ate), '[]'::jsonb);
end $f$;

-- D. escala por evento -----------------------------------------------------
create or replace function private.v39_min_staff_json(p_event uuid, p_leader boolean) returns jsonb
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object(
           'staffId', s.id, 'pessoaId', s.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
           'funcaoId', s.function_id, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
           'respondidoEm', s.responded_at, 'whatsappEm', s.whatsapp_sent_at, 'temFoto', p.photo_file_id is not null,
           'semResposta24h', s.response_status = 'pending' and ev.starts_at - now() < interval '24 hours' and ev.starts_at > now(),
           'whatsapp', case when p_leader then private.v39_kids_whatsapp(s.person_id) end,
           'indisponivel', case when p_leader then exists (select 1 from app.ministry_unavailable_days u where u.ministry_id = s.ministry_id and u.person_id = s.person_id and u.status = 'active'
                                                              and u.day = (ev.starts_at at time zone private.v39_min_tz(s.church_id))::date) end)
         order by case s.response_status when 'confirmed' then 0 when 'pending' then 1 else 2 end, p.full_name), '[]'::jsonb)
    from app.ministry_event_staff s join app.people p on p.id = s.person_id join app.church_events ev on ev.id = s.event_id
   where s.event_id = p_event and s.status = 'active'
$f$;

create or replace function app.v39_min_event_staff(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_role text; e app.church_events;
begin
  perform private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  e := private.v39_min_esc_event_ok(p_church_id, p_ministry_id, p_event_id);
  v_role := private.v39_min_role(p_church_id, p_ministry_id);
  return jsonb_build_object('eventoId', e.id, 'equipe', private.v39_min_staff_json(e.id, v_role in ('admin','leader')));
end $f$;

-- o líder define quem participa do evento e a função (quem entra recebe aviso e fica "aguardando")
create or replace function app.v39_min_event_staff_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId', '')::uuid; m app.ministries; e app.church_events;
  it jsonb; v_pes uuid; v_fid uuid; v_fun text; v_lista uuid[] := '{}'; s app.ministry_event_staff; v_rot text; v_ind jsonb := '[]'::jsonb; v_tz text := private.v39_min_tz(p_church_id);
begin
  m := private.v39_min_esc_need(p_church_id, v_min, 'leader');
  if m.kind = 'kids' then perform app.raise_domain_error('MIN_USE_KIDS_ROOMS', 'No Kids a escala e montada pelas salas'); end if;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;
  e := private.v39_min_esc_event_ok(p_church_id, v_min, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  v_rot := private.v39_min_esc_label(e);
  for it in select * from jsonb_array_elements(coalesce(p->'equipe', '[]'::jsonb)) loop
    v_pes := nullif(it->>'pessoaId', '')::uuid; v_fid := nullif(it->>'funcaoId', '')::uuid; v_fun := left(nullif(btrim(it->>'funcao'), ''), 80);
    if v_pes is null then perform app.raise_domain_error('MIN_STAFF_PERSON_REQUIRED', 'Informe a pessoa'); end if;
    if v_pes = any (v_lista) then perform app.raise_domain_error('MIN_STAFF_DUPLICATE', 'Pessoa repetida na escala'); end if;
    if not private.v39_min_esc_na_equipe(v_min, v_pes) then perform app.raise_domain_error('MIN_STAFF_NOT_MEMBER', 'A pessoa precisa estar na equipe ativa do ministerio'); end if;
    if not exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                    where ua.person_id = v_pes and ua.status = 'active' and cua.church_id = p_church_id and cua.status = 'active') then
      perform app.raise_domain_error('MIN_STAFF_NO_LOGIN', 'So quem tem acesso ao app pode ser escalado');
    end if;
    if v_fid is not null then
      select name into v_fun from app.ministry_functions where id = v_fid and ministry_id = v_min and is_active;
      if v_fun is null then perform app.raise_domain_error('MIN_FUNCTION_INVALID', 'Funcao invalida para este ministerio'); end if;
    end if;
    v_fun := coalesce(v_fun, 'Voluntário');
    v_lista := v_lista || v_pes;
    select * into s from app.ministry_event_staff where event_id = e.id and person_id = v_pes and status = 'active';
    if s.id is null then
      insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, function_id, staff_role, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_min, e.id, v_pes, v_fid, v_fun, v_me, v_me) returning * into s;
      perform private.v39_notify(p_church_id, v_pes, 'min_escala', 'Você foi escalado(a) em ' || m.name,
                                 v_rot || ' (' || v_fun || '). Confirme pelo app em "Minhas escalas".', 'ministry_event_staff', s.id,
                                 jsonb_build_object('event_id', e.id, 'ministry_id', v_min), 'high');
    elsif s.staff_role <> v_fun or s.function_id is distinct from v_fid then
      update app.ministry_event_staff set staff_role = v_fun, function_id = v_fid, updated_by_user_account_id = v_me where id = s.id;
      perform private.v39_notify(p_church_id, v_pes, 'min_escala_funcao', 'Sua função mudou em ' || m.name, v_rot || ': agora você é ' || v_fun || '.', 'ministry_event_staff', s.id,
                                 jsonb_build_object('event_id', e.id, 'ministry_id', v_min));
    end if;
    if exists (select 1 from app.ministry_unavailable_days u where u.ministry_id = v_min and u.person_id = v_pes and u.status = 'active'
                  and u.day = (e.starts_at at time zone v_tz)::date) then
      v_ind := v_ind || to_jsonb(v_pes);
    end if;
  end loop;
  for s in select * from app.ministry_event_staff where event_id = e.id and status = 'active' and not (person_id = any (v_lista)) loop
    update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = 'Retirado da escala pelo lider', updated_by_user_account_id = v_me where id = s.id;
    perform private.v39_notify(p_church_id, s.person_id, 'min_escala_removida', 'Você saiu da escala de ' || m.name, v_rot || ': o líder retirou você desta escala.',
                               'ministry_event_staff', s.id, jsonb_build_object('event_id', e.id, 'ministry_id', v_min));
  end loop;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_event_staff_set', 'church_events', e.id, null, 'standard', null,
                                 jsonb_build_object('ministry_id', v_min, 'staff', to_jsonb(v_lista)));
  return jsonb_build_object('ok', true, 'eventoId', e.id, 'indisponiveis', v_ind, 'equipe', private.v39_min_staff_json(e.id, true));
end $f$;

-- resumo da agenda (cards): quem está escalado e quem confirmou (somente leitura)
create or replace function app.v39_min_schedule_summary(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_pes uuid := private.v39_min_esc_me();
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'eventoId', e.id, 'total', x.total, 'confirmados', x.conf, 'recusados', x.rec, 'pendentes', x.pend,
             'semResposta24h', x.pend > 0 and e.starts_at - now() < interval '24 hours' and e.starts_at > now(),
             'euEscalado', x.eu, 'escalados', x.lista) order by e.starts_at)
      from app.church_events e
      join lateral (
        select count(*) total, count(*) filter (where s.response_status = 'confirmed') conf, count(*) filter (where s.response_status = 'declined') rec,
               count(*) filter (where s.response_status = 'pending') pend, coalesce(bool_or(s.person_id = v_pes), false) eu,
               jsonb_agg(jsonb_build_object('pessoaId', s.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name), 'resposta', s.response_status,
                                            'funcao', s.staff_role, 'sala', s.staff_role, 'temFoto', p.photo_file_id is not null, 'eu', s.person_id = v_pes)
                         order by case s.response_status when 'confirmed' then 0 when 'pending' then 1 else 2 end, p.full_name) lista
          from app.ministry_event_staff s join app.people p on p.id = s.person_id where s.event_id = e.id and s.status = 'active'
      ) x on x.total > 0
     where e.church_id = p_church_id and e.ministry_id = m.id and e.status <> 'cancelled'
       and e.starts_at > now() - interval '30 days' and e.starts_at < now() + interval '180 days'), '[]'::jsonb);
end $f$;

-- minhas escalas (todos os ministérios comuns; próximos 60 dias e hoje)
create or replace function app.v39_min_my_schedule(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); v_pes uuid;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  return jsonb_build_object('escalas', coalesce((
    select jsonb_agg(jsonb_build_object('staffId', s.id, 'ministerioId', m.id, 'ministerio', m.name, 'eventoId', e.id, 'evento', e.name, 'inicio', e.starts_at, 'fim', e.ends_at,
                                        'local', e.location_text, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason) order by e.starts_at)
      from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
     where s.church_id = p_church_id and s.person_id = v_pes and s.status = 'active' and e.status not in ('cancelled')
       and e.starts_at > now() - interval '12 hours' and e.starts_at < now() + interval '60 days'), '[]'::jsonb));
end $f$;

-- responder a escala (só a própria pessoa)
create or replace function app.v39_min_schedule_respond(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; s app.ministry_event_staff; e app.church_events;
  v_resp text := nullif(btrim(p->>'resposta'), ''); v_motivo text := nullif(btrim(p->>'motivo'), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into s from app.ministry_event_staff where id = nullif(p->>'staffId', '')::uuid and church_id = p_church_id and status = 'active';
  if s.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_FOUND', 'Escala nao encontrada'); end if;
  if s.person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So a propria pessoa responde a escala'); end if;
  if v_resp not in ('confirmed','declined') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Resposta invalida'); end if;
  if v_resp = 'declined' and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into e from app.church_events where id = s.event_id;
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  update app.ministry_event_staff set response_status = v_resp, responded_at = now(), decline_reason = case when v_resp = 'declined' then left(v_motivo, 500) end, updated_by_user_account_id = v_me where id = s.id;
  if v_resp = 'declined' then
    perform private.v39_kids_notify_leaders(p_church_id, s.ministry_id, 'min_escala_recusa', 'Voluntário não pode na escala',
              (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_pes) || ' não pode em ' || private.v39_min_esc_label(e) || '. Motivo: ' || v_motivo,
              'ministry_event_staff', s.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  end if;
  perform private.v39_kids_audit(p_church_id, 'status_change', 'min_schedule_' || v_resp, 'ministry_event_staff', s.id, v_pes, 'standard', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'staffId', s.id, 'resposta', v_resp);
end $f$;

-- registra que o líder mandou o WhatsApp (aviso ou lembrete)
create or replace function app.v39_min_schedule_whatsapp_sent(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); s app.ministry_event_staff;
begin
  select * into s from app.ministry_event_staff where id = nullif(p->>'staffId', '')::uuid and church_id = p_church_id;
  if s.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_FOUND', 'Escala nao encontrada'); end if;
  perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');
  update app.ministry_event_staff set whatsapp_sent_at = now(), updated_by_user_account_id = v_me where id = s.id;
  return jsonb_build_object('ok', true);
end $f$;

-- E. saiu da equipe = sai das escalas futuras e dos dias marcados não muda (histórico) --------------------------
create or replace function private.v39_min_esc_membership_exit() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare s record; v_n integer := 0; v_motivo text; m app.ministries;
begin
  if new.status not in ('ended','paused') or old.status = new.status then return new; end if;
  select * into m from app.ministries where id = new.ministry_id;
  if m.kind = 'kids' then return new; end if;   -- o Kids tem o próprio gatilho (KIDS_12)
  v_motivo := left('Saiu da equipe (' || case new.status when 'ended' then 'participação encerrada' else 'participação pausada' end || ')', 500);
  for s in select st.id from app.ministry_event_staff st join app.church_events e on e.id = st.event_id
            where st.person_id = new.person_id and st.ministry_id = new.ministry_id and st.status = 'active' and e.starts_at > now() and e.status not in ('completed','cancelled') loop
    update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = v_motivo where id = s.id;
    v_n := v_n + 1;
  end loop;
  if v_n > 0 then
    perform private.v39_notify(new.church_id, new.person_id, 'min_escala_removida', 'Você saiu das escalas de ' || m.name,
                               'Sua participação na equipe foi ' || case new.status when 'ended' then 'encerrada' else 'pausada' end || ': ' || v_n || ' escala(s) futura(s) foram retiradas.',
                               'ministry_memberships', new.id, jsonb_build_object('ministry_id', new.ministry_id, 'escalas', v_n));
  end if;
  return new;
end $f$;
drop trigger if exists trg_v39_min_esc_membership_exit on app.ministry_memberships;
create trigger trg_v39_min_esc_membership_exit after update of status on app.ministry_memberships
  for each row when (new.status in ('ended','paused') and old.status is distinct from new.status)
  execute function private.v39_min_esc_membership_exit();

-- F. grants ----------------------------------------------------------------
revoke all on function private.v39_min_esc_no_delete() from public;
revoke all on function private.v39_min_tz(uuid) from public;
revoke all on function private.v39_min_esc_need(uuid, uuid, text) from public;
revoke all on function private.v39_min_esc_event_ok(uuid, uuid, uuid) from public;
revoke all on function private.v39_min_esc_label(app.church_events) from public;
revoke all on function private.v39_min_esc_me() from public;
revoke all on function private.v39_min_esc_na_equipe(uuid, uuid) from public;
revoke all on function private.v39_min_staff_json(uuid, boolean) from public;
revoke all on function private.v39_min_esc_membership_exit() from public;
revoke all on function app.v39_min_unavail_my(uuid, uuid) from public, anon;
revoke all on function app.v39_min_unavail_set(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_unavail_team(uuid, uuid, date, date) from public, anon;
revoke all on function app.v39_min_event_staff(uuid, uuid, uuid) from public, anon;
revoke all on function app.v39_min_event_staff_set(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_schedule_summary(uuid, uuid) from public, anon;
revoke all on function app.v39_min_my_schedule(uuid) from public, anon;
revoke all on function app.v39_min_schedule_respond(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_schedule_whatsapp_sent(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_unavail_my(uuid, uuid), app.v39_min_unavail_set(uuid, jsonb), app.v39_min_unavail_team(uuid, uuid, date, date),
  app.v39_min_event_staff(uuid, uuid, uuid), app.v39_min_event_staff_set(uuid, jsonb), app.v39_min_schedule_summary(uuid, uuid),
  app.v39_min_my_schedule(uuid), app.v39_min_schedule_respond(uuid, jsonb), app.v39_min_schedule_whatsapp_sent(uuid, jsonb) to authenticated;
-- MINESC1-BODY-END

commit;
notify pgrst, 'reload schema';

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 9 from pg_proc where pronamespace = 'app'::regnamespace and proname in ('v39_min_unavail_my','v39_min_unavail_set','v39_min_unavail_team','v39_min_event_staff',
      'v39_min_event_staff_set','v39_min_schedule_summary','v39_min_my_schedule','v39_min_schedule_respond','v39_min_schedule_whatsapp_sent')
      and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) as rpcs,
  (select count(*) = 2 from pg_class where relnamespace = 'app'::regnamespace and relname in ('ministry_unavailable_days','ministry_event_staff') and relrowsecurity) as rls;
