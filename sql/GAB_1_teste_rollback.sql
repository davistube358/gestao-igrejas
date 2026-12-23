-- GAB_1 · teste com rollback (gerado do aplicar e do reverter). Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; cb uuid := '04b00000-0000-4000-8000-000000000001';
  acc uuid[]; au uuid[]; pe uuid[]; cua uuid[]; i int; ok text := ''; r jsonb; s text; n int; h0 text; h1 text; d0 jsonb; f0 text; m0 text; an0 text; ob uuid; kid uuid; min_id uuid;
  d date; ag uuid; ag2 uuid; ag3 uuid; prof uuid; iag uuid; a1 uuid; a2 uuid; a3 uuid; ap uuid; ap2 uuid; pac uuid; bl uuid; key text; j jsonb; rid uuid;
  hq text := $q$select md5(coalesce((select string_agg((to_jsonb(g) - 'migrated_at')::text, '' order by g.id) from app.institute_agendas g where g.agenda_type <> 'pastoral'), '')
     || coalesce((select string_agg((to_jsonb(a) - 'migrated_at')::text, '' order by a.id) from app.institute_appointments a join app.institute_agendas g on g.id = a.agenda_id where g.agenda_type <> 'pastoral'), '')
     || coalesce((select string_agg(to_jsonb(x)::text, '' order by x.id) from app.v39_inst_records x), '')
     || coalesce((select string_agg(to_jsonb(y)::text, '' order by y.id) from app.institute_professionals y), ''))$q$;
  fq text := $q$select md5(string_agg(md5(prosrc), '' order by oid)) from pg_proc where proname like 'v39\_inst\_%' or proname in ('v39_pode','v39_pode_conta','v39_my_menu','v39_save_institute_agenda','v39_save_institute_appointment','v39_set_institute_appointment_status')$q$;
begin
  set local lock_timeout = '3s';
  execute $c$create function pg_temp.gab_as(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', a::text, true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.gab_err(q text) returns text language plpgsql as $x$ begin execute q; return 'OK'; exception when others then return sqlerrm; end $x$$c$;
  execute $c$create function pg_temp.gab_chk(cond boolean, m text) returns void language plpgsql as $x$ begin if cond is not true then raise exception 'FALHOU %', m; end if; end $x$$c$;
  select array_agg(z.id), array_agg(z.auth_user_id), array_agg(z.person_id), array_agg(z.cua) into acc, au, pe, cua from (
    select ua.id, ua.auth_user_id, ua.person_id, a.id as cua from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
     where ua.status = 'active' and a.ended_at is null order by ua.id limit 9) z;
  perform pg_temp.gab_chk(array_length(acc, 1) = 9 and (select count(distinct x) from unnest(pe) x) = 9, '9 contas');
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id = any (cua) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[1], revocation_reason = 'teste' where church_user_access_id = any (cua) and revoked_at is null;
  -- 1 pastor, 2 pastor, 3 pastor+master, 4 master, 5 secretaria, 6 lider, 7 discipulo, 8 voluntario do Instituto, 9 outra igreja
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select cua[v.i], p.id, now() - interval '1 second', 'teste' from (values (1,'pastor'),(2,'pastor'),(3,'pastor'),(3,'master'),(4,'master'),(5,'secretary'),(5,'disciple'),(6,'leader'),(7,'disciple'),(8,'institute_volunteer'),(8,'volunteer_level'),(9,'disciple')) v(i, code)
    join app.access_profiles p on p.code = v.code and p.church_id is null;
  update app.church_user_access set status = 'revoked', ended_at = now() - interval '1 second' where id = cua[9];
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (cb, acc[9], 'active', now() - interval '1 day', now() - interval '1 day', acc[1]);
  execute hq into h0; execute fq into f0;
  select name || '|' || coalesce(description, '') into m0 from app.access_modules where code = 'pastoral';
  select md5(prosrc) into an0 from pg_proc where proname = 'v39_privacy_anonymize_execute';
  perform pg_temp.gab_as(au[4]); d0 := app.v39_inst_dados(c, null, null);
execute $cmd$
insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
  ('pastoral.cabinet.view', 'Ver o Gabinete', 'Painel do Gabinete: pendencias, indicadores e agenda unificada', 'pastoral', 'view', 'personal'),
  ('pastoral.care', 'Ter agenda pastoral e atender', 'Tem agenda pastoral propria, define horarios, atende e escreve as anotacoes (so o dono le)', 'pastoral', 'manage', 'sensitive')
on conflict (code) do update set is_active = true
$cmd$;
execute $cmd$
insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order)
select 'pastoral', p.id, case p.code when 'pastoral.cabinet.view' then 'gabinete' end, case p.code when 'pastoral.cabinet.view' then 5 else 20 end
  from app.permissions p where p.code in ('pastoral.cabinet.view', 'pastoral.care')
on conflict do nothing
$cmd$;
execute $cmd$
update app.access_modules set name = 'Gabinete', description = 'Agenda pastoral, pendencias e indicadores do pastor.' where code = 'pastoral'
$cmd$;
execute $cmd$
insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
select null, l.code, p.id, l.code = 'pastor', 'GAB_1'
  from app.permissions p
 cross join unnest(array['volunteer_level','disciple','leader','supervisor','pastor','secretary','treasury','health_professional',
                         'institute_volunteer','institute_teacher','atend_attendant','atend_manager']) l(code)
 where p.code in ('pastoral.cabinet.view', 'pastoral.care')
on conflict do nothing
$cmd$;
execute $cmd$
create table app.pastoral_church_state (
  church_id uuid primary key references app.churches(id),
  live_at timestamptz not null default now(),
  live_by_user_account_id uuid references app.user_accounts(id)
)
$cmd$;
execute $cmd$
create table app.pastoral_agendas (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  person_id uuid not null references app.people(id),
  title text not null check (length(btrim(title)) between 2 and 120),
  location text,
  slot_minutes integer not null default 30 check (slot_minutes between 10 and 240),
  weekly jsonb not null default '[]'::jsonb check (jsonb_typeof(weekly) = 'array'),
  active boolean not null default true,
  removed boolean not null default false,
  legacy_settings jsonb,
  migrated_from uuid unique references app.institute_agendas(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id)
)
$cmd$;
execute $cmd$
create unique index pastoral_agendas_ativa_uk on app.pastoral_agendas (church_id, person_id) where active
$cmd$;
execute $cmd$
create index pastoral_agendas_person_idx on app.pastoral_agendas (person_id)
$cmd$;
execute $cmd$
create table app.pastoral_availability (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  agenda_id uuid not null references app.pastoral_agendas(id),
  kind text not null check (kind in ('unavailable','extra')),
  date_from date not null,
  date_to date not null,
  time_from time,
  time_to time,
  reason text,
  status text not null default 'active' check (status in ('active','cancelled')),
  migrated boolean not null default false,
  cancelled_at timestamptz,
  cancelled_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id),
  check (date_to >= date_from and date_to - date_from <= 366),
  check ((time_from is null) = (time_to is null)),
  check (time_from < time_to),
  check (kind = 'unavailable' or time_from is not null)
)
$cmd$;
execute $cmd$
create index pastoral_availability_idx on app.pastoral_availability (agenda_id, date_from, date_to) where status = 'active'
$cmd$;
execute $cmd$
create table app.pastoral_appointments (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  agenda_id uuid not null references app.pastoral_agendas(id),
  person_id uuid references app.people(id),
  person_name text,
  protocol text not null,
  appointment_date date not null,
  start_time time not null,
  end_time time not null,
  status text not null default 'scheduled' check (status in ('scheduled','confirmed','completed','cancelled','no_show','rescheduled')),
  subject text,
  cancel_reason text,
  rescheduled_from uuid references app.pastoral_appointments(id),
  migrated_from uuid unique references app.institute_appointments(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  booked_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id)
)
$cmd$;
execute $cmd$
create index pastoral_appointments_idx on app.pastoral_appointments (church_id, agenda_id, appointment_date, start_time)
$cmd$;
execute $cmd$
create unique index pastoral_appointments_slot_uk on app.pastoral_appointments (agenda_id, appointment_date, start_time) where status not in ('cancelled','rescheduled')
$cmd$;
execute $cmd$
create unique index pastoral_appointments_prot_uk on app.pastoral_appointments (church_id, protocol) where migrated_from is null
$cmd$;
execute $cmd$
create index pastoral_appointments_person_idx on app.pastoral_appointments (person_id)
$cmd$;
execute $cmd$
create table app.pastoral_notes (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  appointment_id uuid not null unique references app.pastoral_appointments(id),
  person_id uuid not null references app.people(id),
  owner_person_id uuid not null references app.people(id),
  encrypted_payload text not null,
  content_hash text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid references app.user_accounts(id)
)
$cmd$;
execute $cmd$
create index pastoral_notes_person_idx on app.pastoral_notes (church_id, person_id)
$cmd$;
execute $cmd$
create table app.pastoral_note_log (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  user_account_id uuid references app.user_accounts(id),
  appointment_id uuid references app.pastoral_appointments(id),
  person_id uuid references app.people(id),
  action text not null check (action in ('read','save','migrate')),
  occurred_at timestamptz not null default now()
)
$cmd$;
execute $cmd$
create table app.pastoral_history (
  id bigint generated always as identity primary key,
  church_id uuid not null references app.churches(id),
  entity text not null check (entity in ('agenda','availability','appointment')),
  entity_id uuid not null,
  action text not null,
  data jsonb not null default '{}'::jsonb,
  user_account_id uuid references app.user_accounts(id),
  occurred_at timestamptz not null default now()
)
$cmd$;
execute $cmd$
create index pastoral_history_idx on app.pastoral_history (church_id, entity, entity_id)
$cmd$;
execute $cmd$
do $f$
declare t text;
begin
  foreach t in array array['pastoral_church_state','pastoral_agendas','pastoral_availability','pastoral_appointments','pastoral_notes','pastoral_note_log','pastoral_history'] loop
    execute format('alter table app.%I enable row level security', t);   -- sem policy: acesso só por RPC
    execute format('revoke all on app.%I from public, anon, authenticated', t);
  end loop;
end $f$
$cmd$;
execute $cmd$
alter table app.institute_agendas add column if not exists migrated_at timestamptz
$cmd$;
execute $cmd$
alter table app.institute_appointments add column if not exists migrated_at timestamptz
$cmd$;
execute $cmd$
-- Conta ativa + acesso ativo à igreja. Devolve a pessoa da conta.
create function private.v39_gab_me(p_church uuid)
returns uuid language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v uuid;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  select person_id into v from app.user_accounts where id = app.current_user_account_id();
  return v;
end $f$
$cmd$;
execute $cmd$
create function private.v39_gab_live(p_church uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app' as $f$
  select exists (select 1 from app.pastoral_church_state where church_id = p_church)
$f$
$cmd$;
execute $cmd$
create function private.v39_gab_write(p_church uuid)
returns uuid language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v uuid := private.v39_gab_me(p_church);
begin
  if not private.v39_gab_live(p_church) then
    perform app.raise_domain_error('GAB_NOT_LIVE', 'A agenda do Gabinete ainda nao esta ativa nesta igreja'); end if;
  return v;
end $f$
$cmd$;
execute $cmd$
-- Dono = a pessoa da agenda (nunca por permissão), e ainda com a função de atender.
create function private.v39_gab_owner(p_church uuid, p_agenda uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select coalesce(private.v39_pode(p_church, 'pastoral.care'), false) and exists (
    select 1 from app.pastoral_agendas g join app.user_accounts ua on ua.person_id = g.person_id
     where g.id = p_agenda and g.church_id = p_church and ua.id = app.current_user_account_id())
$f$
$cmd$;
execute $cmd$
-- Nome da pessoa para quem não é dono: quem marca e não atende (Secretaria).
create function private.v39_gab_ver_nomes(p_church uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select coalesce(private.v39_pode(p_church, 'pastoral.schedule'), false) and not coalesce(private.v39_pode(p_church, 'pastoral.care'), false)
$f$
$cmd$;
execute $cmd$
create function private.v39_gab_min(p_t time)
returns integer language sql immutable set search_path to 'pg_catalog' as $f$
  select (extract(epoch from p_t) / 60)::int
$f$
$cmd$;
execute $cmd$
create function private.v39_gab_time(p_min integer)
returns time language sql immutable set search_path to 'pg_catalog' as $f$
  select case when p_min >= 1440 then time '24:00' else make_time(p_min / 60, p_min % 60, 0) end
$f$
$cmd$;
execute $cmd$
create function private.v39_gab_log(p_church uuid, p_entity text, p_id uuid, p_action text, p_data jsonb default '{}'::jsonb)
returns void language sql security definer set search_path to 'pg_catalog','app' as $f$
  insert into app.pastoral_history (church_id, entity, entity_id, action, data, user_account_id)
  values (p_church, p_entity, p_id, p_action, p_data, app.current_user_account_id())
$f$
$cmd$;
execute $cmd$
-- Horário livre = semana + extras − indisponibilidades − atendimentos ativos. Devolve o código do impedimento ou null.
create function private.v39_gab_slot_error(p_agenda uuid, p_data date, p_ini time)
returns text language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; i integer; f integer;
begin
  select * into g from app.pastoral_agendas where id = p_agenda;
  if g.id is null or not g.active then return 'GAB_AGENDA_NOT_FOUND'; end if;
  i := private.v39_gab_min(p_ini); f := i + g.slot_minutes;
  if jsonb_array_length(g.weekly) = 0 and not exists (select 1 from app.pastoral_availability v
       where v.agenda_id = g.id and v.status = 'active' and v.kind = 'extra' and p_data between v.date_from and v.date_to) then
    return 'GAB_NO_HOURS'; end if;
  if exists (select 1 from app.pastoral_availability v where v.agenda_id = g.id and v.status = 'active' and v.kind = 'unavailable'
       and p_data between v.date_from and v.date_to and v.time_from is null) then return 'SLOT_BLOCKED'; end if;
  if f > 1440 or not exists (
       select 1 from (
         select private.v39_gab_min((h->>'ini')::time) a, private.v39_gab_min((h->>'fim')::time) b
           from jsonb_array_elements(g.weekly) h where (h->>'dow')::int = extract(dow from p_data)::int
         union all
         select private.v39_gab_min(v.time_from), private.v39_gab_min(v.time_to) from app.pastoral_availability v
          where v.agenda_id = g.id and v.status = 'active' and v.kind = 'extra' and p_data between v.date_from and v.date_to) w
        where w.a <= i and f <= w.b and (i - w.a) % g.slot_minutes = 0) then
    return 'SLOT_OUTSIDE_HOURS'; end if;
  if exists (select 1 from app.pastoral_availability v where v.agenda_id = g.id and v.status = 'active' and v.kind = 'unavailable'
       and p_data between v.date_from and v.date_to and private.v39_gab_min(v.time_from) < f and private.v39_gab_min(v.time_to) > i) then
    return 'SLOT_BLOCKED'; end if;
  if exists (select 1 from app.pastoral_appointments a where a.agenda_id = g.id and a.appointment_date = p_data
       and a.status not in ('cancelled','rescheduled') and private.v39_gab_min(a.start_time) < f and private.v39_gab_min(a.end_time) > i) then
    return 'SLOT_TAKEN'; end if;
  return null;
end $f$
$cmd$;
execute $cmd$
create function private.v39_gab_next_free(p_agenda uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_now timestamp; d date; r record; i integer;
begin
  select * into g from app.pastoral_agendas where id = p_agenda;
  if g.id is null or not g.active then return null; end if;
  v_now := now() at time zone private.v39_cal_tz(g.church_id);
  for k in 0..90 loop
    d := v_now::date + k;
    for r in
      select private.v39_gab_min((h->>'ini')::time) a, private.v39_gab_min((h->>'fim')::time) b
        from jsonb_array_elements(g.weekly) h where (h->>'dow')::int = extract(dow from d)::int
      union all
      select private.v39_gab_min(v.time_from), private.v39_gab_min(v.time_to) from app.pastoral_availability v
       where v.agenda_id = g.id and v.status = 'active' and v.kind = 'extra' and d between v.date_from and v.date_to
      order by 1
    loop
      i := r.a;
      while i + g.slot_minutes <= r.b loop
        if (k > 0 or i > private.v39_gab_min(v_now::time)) and private.v39_gab_slot_error(g.id, d, private.v39_gab_time(i)) is null then
          return jsonb_build_object('data', d, 'hora', to_char(private.v39_gab_time(i), 'HH24:MI'));
        end if;
        i := i + g.slot_minutes;
      end loop;
    end loop;
  end loop;
  return null;
end $f$
$cmd$;
execute $cmd$
-- Grava o atendimento (usada por schedule e reschedule). A permissão é conferida por quem chama.
create function private.v39_gab_book(p_church uuid, p_agenda uuid, p_person uuid, p_data date, p_ini time, p_subject text, p_from uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_err text; v_fim time; v_id uuid; v_prot text; v_seq integer; v_tz text := private.v39_cal_tz(p_church); v_av jsonb; v_owner boolean;
begin
  if p_data is null or p_ini is null then perform app.raise_domain_error('DATE_TIME_REQUIRED', 'Informe data e horario'); end if;
  if p_data + p_ini <= (now() at time zone v_tz) then perform app.raise_domain_error('DATE_IN_PAST', 'Esse dia e horario ja passaram'); end if;
  if not exists (select 1 from app.church_people cp join app.people p on p.id = cp.person_id
                  where cp.church_id = p_church and cp.person_id = p_person and cp.ended_at is null and cp.status <> 'closed'
                    and p.status not in ('merged','restricted') and p.anonymized_at is null) then
    perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada nesta igreja'); end if;
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church::text));
  select * into g from app.pastoral_agendas where id = p_agenda and church_id = p_church and active;
  if g.id is null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda nao encontrada ou inativa'); end if;
  v_err := private.v39_gab_slot_error(g.id, p_data, p_ini);
  if v_err is not null then
    perform app.raise_domain_error(v_err, case v_err
      when 'GAB_NO_HOURS' then 'O pastor ainda nao informou os horarios'
      when 'SLOT_BLOCKED' then 'Horario indisponivel'
      when 'SLOT_TAKEN' then 'Este horario ja esta ocupado'
      else 'Horario fora da agenda do pastor' end);
  end if;
  v_fim := private.v39_gab_time(private.v39_gab_min(p_ini) + g.slot_minutes);
  select count(*) + 1 into v_seq from app.pastoral_appointments where church_id = p_church and migrated_from is null;
  v_prot := 'GB' || lpad(v_seq::text, 5, '0');
  insert into app.pastoral_appointments (church_id, agenda_id, person_id, protocol, appointment_date, start_time, end_time, subject,
                                         rescheduled_from, booked_by_user_account_id, updated_by_user_account_id)
  values (p_church, g.id, p_person, v_prot, p_data, p_ini, v_fim, nullif(left(btrim(coalesce(p_subject, '')), 300), ''),
          p_from, app.current_user_account_id(), app.current_user_account_id())
  returning id into v_id;
  perform private.v39_gab_log(p_church, 'appointment', v_id, 'scheduled', jsonb_build_object('data', p_data, 'hora', p_ini));
  -- aviso (sem impedir): o pastor é responsável ou convidado de culto/evento no mesmo horário; o nome só sai para o próprio
  v_owner := private.v39_gab_owner(p_church, g.id);
  select coalesce(jsonb_agg(jsonb_build_object('inicio', e.starts_at, 'fim', e.ends_at,
                  'nome', case when v_owner then e.name else 'Culto ou evento' end) order by e.starts_at), '[]'::jsonb)
    into v_av
    from app.church_events e
   where e.church_id = p_church and e.status <> 'cancelled' and coalesce(e.approval_status, '') <> 'rejected'
     and (e.starts_at at time zone v_tz) < (p_data + v_fim)
     and (coalesce(e.ends_at, e.starts_at + interval '1 hour') at time zone v_tz) > (p_data + p_ini)
     and (e.responsible_person_id = g.person_id or exists (select 1 from app.event_invitees i
            where i.church_id = p_church and i.source_type = 'church_event' and i.source_id = e.id and i.person_id = g.person_id and i.removed_at is null));
  return jsonb_build_object('ok', true, 'id', v_id, 'protocolo', v_prot, 'data', p_data,
                            'inicio', to_char(p_ini, 'HH24:MI'), 'fim', to_char(v_fim, 'HH24:MI'), 'avisos', v_av);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_access(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_me(p_church_id);
begin
  return jsonb_build_object(
    'virada', private.v39_gab_live(p_church_id),
    'gabinete', coalesce(private.v39_pode(p_church_id, 'pastoral.cabinet.view'), false),
    'agendar', coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false),
    'atender', coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false),
    'pessoaId', v_me,
    'minhaAgendaId', (select id from app.pastoral_agendas where church_id = p_church_id and person_id = v_me and not removed order by active desc, created_at limit 1),
    'hoje', (now() at time zone private.v39_cal_tz(p_church_id))::date);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_agenda(p_church_id uuid, p_de date default null, p_ate date default null)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_me(p_church_id); v_sched boolean; v_care boolean; v_nomes boolean; v_hoje date; v_de date; v_ate date; v_ids uuid[]; v_mine uuid[];
begin
  v_sched := coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false);
  v_care := coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false);
  if not (v_sched or v_care) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a agenda pastoral'); end if;
  v_nomes := private.v39_gab_ver_nomes(p_church_id);
  v_hoje := (now() at time zone private.v39_cal_tz(p_church_id))::date;
  v_de := coalesce(p_de, v_hoje - 30); v_ate := coalesce(p_ate, v_hoje + 90);
  if v_ate < v_de or v_ate - v_de > 800 then perform app.raise_domain_error('PERIOD_INVALID', 'Periodo invalido'); end if;
  select coalesce(array_agg(id) filter (where v_care and person_id = v_me), '{}') into v_mine from app.pastoral_agendas where church_id = p_church_id;
  select coalesce(array_agg(id), '{}') into v_ids from app.pastoral_agendas
   where church_id = p_church_id and (v_sched or id = any (v_mine))
     and ((not removed and (active or id = any (v_mine)))
          or exists (select 1 from app.pastoral_appointments f where f.agenda_id = app.pastoral_agendas.id and f.status in ('scheduled','confirmed') and f.appointment_date >= v_hoje));
  return jsonb_build_object(
    'virada', private.v39_gab_live(p_church_id), 'hoje', v_hoje,
    'agendas', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'pessoaId', g.person_id, 'pastor', coalesce(nullif(p.preferred_name, ''), p.full_name),
          'titulo', g.title, 'local', coalesce(g.location, ''), 'duracao', g.slot_minutes, 'horarios', g.weekly, 'ativa', g.active,
          'minha', g.id = any (v_mine), 'proximoLivre', private.v39_gab_next_free(g.id)) order by p.full_name)
        from app.pastoral_agendas g join app.people p on p.id = g.person_id where g.id = any (v_ids)), '[]'::jsonb),
    'excecoes', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'agendaId', v.agenda_id, 'tipo', v.kind, 'de', v.date_from, 'ate', v.date_to,
          'ini', to_char(v.time_from, 'HH24:MI'), 'fim', to_char(v.time_to, 'HH24:MI'),
          'motivo', case when v.agenda_id = any (v_mine) then coalesce(v.reason, '') else '' end) order by v.date_from, v.time_from)
        from app.pastoral_availability v where v.agenda_id = any (v_ids) and v.status = 'active' and v.date_to >= v_de and v.date_from <= v_ate), '[]'::jsonb),
    'atendimentos', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'agendaId', a.agenda_id, 'data', a.appointment_date,
          'inicio', to_char(a.start_time, 'HH24:MI'), 'fim', to_char(a.end_time, 'HH24:MI'), 'status', a.status, 'protocolo', a.protocol,
          'meu', a.agenda_id = any (v_mine), 'remarcadoDe', a.rescheduled_from,
          'pessoaId', case when v_nomes or a.agenda_id = any (v_mine) then a.person_id end,
          'pessoaNome', case when v_nomes or a.agenda_id = any (v_mine) then coalesce(p.full_name, a.person_name, '') else '' end,
          'pessoaCodigo', case when v_nomes or a.agenda_id = any (v_mine) then coalesce(p.person_code::text, '') else '' end,
          'motivoCancelamento', case when v_nomes or a.agenda_id = any (v_mine) then coalesce(a.cancel_reason, '') else '' end,
          'assunto', case when a.agenda_id = any (v_mine) then coalesce(a.subject, '') else '' end,
          'temAnotacao', a.agenda_id = any (v_mine) and exists (select 1 from app.pastoral_notes n where n.appointment_id = a.id),
          'remarcar', a.status in ('scheduled','confirmed') and a.appointment_date >= v_hoje and exists (
              select 1 from app.pastoral_availability v where v.agenda_id = a.agenda_id and v.status = 'active' and v.kind = 'unavailable'
                 and a.appointment_date between v.date_from and v.date_to
                 and (v.time_from is null or (v.time_from < a.end_time and v.time_to > a.start_time))))
          order by a.appointment_date, a.start_time)
        from app.pastoral_appointments a left join app.people p on p.id = a.person_id
       where a.agenda_id = any (v_ids) and a.appointment_date between v_de and v_ate), '[]'::jsonb));
end $f$
$cmd$;
execute $cmd$
-- O pastor cria e altera somente a própria agenda.
create function app.v39_gab_agenda_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_id uuid := nullif(p->>'id', '')::uuid; v_tit text := btrim(coalesce(p->>'titulo', ''));
  v_h jsonb := p->'horarios'; v_dur integer; e jsonb; g app.pastoral_agendas;
begin
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem a funcao de atender'); end if;
  if v_id is not null then
    select * into g from app.pastoral_agendas where id = v_id and church_id = p_church_id for update;
    if g.id is null or not private.v39_gab_owner(p_church_id, v_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o dono altera a agenda'); end if;
  else
    -- Master passa em toda permissão: para ter agenda precisa também do nível Pastor
    if exists (select 1 from app.church_user_access c join app.user_profile_assignments u on u.church_user_access_id = c.id
                 join app.access_profiles ap on ap.id = u.profile_id
                where c.church_id = p_church_id and c.user_account_id = app.current_user_account_id() and c.status = 'active' and ap.code = 'master'
                  and (u.valid_until is null or u.valid_until > now()))
       and not exists (select 1 from app.church_user_access c join app.user_profile_assignments u on u.church_user_access_id = c.id
                 join app.access_profiles ap on ap.id = u.profile_id
                where c.church_id = p_church_id and c.user_account_id = app.current_user_account_id() and c.status = 'active' and ap.code = 'pastor'
                  and (u.valid_until is null or u.valid_until > now())) then
      perform app.raise_domain_error('GAB_PASTOR_REQUIRED', 'Para ter agenda pastoral e preciso ter o nivel Pastor'); end if;
  end if;
  if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED', 'Informe o titulo da agenda'); end if;
  begin
    v_dur := coalesce(nullif(p->>'duracao', '')::int, g.slot_minutes, 30);
    v_h := coalesce(v_h, g.weekly, '[]'::jsonb);
    if v_dur not between 10 and 240 or jsonb_typeof(v_h) <> 'array' or jsonb_array_length(v_h) > 28 then raise exception 'x'; end if;
    for e in select value from jsonb_array_elements(v_h) loop
      if e->>'dow' is null or e->>'ini' is null or e->>'fim' is null or (e->>'dow')::int not between 0 and 6
         or (e->>'ini')::time >= (e->>'fim')::time then raise exception 'x'; end if;
    end loop;
  exception when others then
    perform app.raise_domain_error('AGENDA_HOURS_INVALID', 'Confira os horarios: inicio antes do fim, dias de 0 a 6');
  end;
  begin
    if v_id is null then
      insert into app.pastoral_agendas (church_id, person_id, title, location, slot_minutes, weekly, active, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_me, left(v_tit, 120), nullif(left(btrim(coalesce(p->>'local', '')), 160), ''), v_dur, v_h,
              coalesce((p->>'ativa')::boolean, true), app.current_user_account_id(), app.current_user_account_id())
      returning id into v_id;
    else
      update app.pastoral_agendas set title = left(v_tit, 120),
             location = case when p ? 'local' then nullif(left(btrim(coalesce(p->>'local', '')), 160), '') else location end,
             slot_minutes = v_dur, weekly = v_h, active = coalesce((p->>'ativa')::boolean, active),
             removed = removed and not coalesce((p->>'ativa')::boolean, active),
             updated_at = now(), updated_by_user_account_id = app.current_user_account_id()
       where id = v_id;
    end if;
  exception when unique_violation then
    perform app.raise_domain_error('GAB_AGENDA_DUPLICATE', 'Voce ja tem uma agenda ativa');
  end;
  perform private.v39_gab_log(p_church_id, 'agenda', v_id, 'saved', jsonb_build_object('duracao', v_dur, 'horarios', v_h));
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_availability_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_ag uuid := nullif(p->>'agendaId', '')::uuid; v_kind text := p->>'tipo';
  v_de date; v_ate date; v_ini time; v_fim time; v_hoje date := (now() at time zone private.v39_cal_tz(p_church_id))::date; v_af jsonb := '[]'::jsonb; v_id uuid;
begin
  if not private.v39_gab_owner(p_church_id, v_ag) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o dono altera a agenda'); end if;
  begin
    v_de := (p->>'de')::date; v_ate := coalesce(nullif(p->>'ate', '')::date, v_de);
    v_ini := nullif(p->>'ini', '')::time; v_fim := nullif(p->>'fim', '')::time;
  exception when others then perform app.raise_domain_error('DATE_TIME_REQUIRED', 'Confira data e horario'); end;
  if v_kind is null or v_kind not in ('unavailable','extra') or v_de is null or v_ate < v_de or v_ate - v_de > 366 or v_ate < v_hoje
     or (v_ini is null) <> (v_fim is null) or v_ini >= v_fim or (v_kind = 'extra' and v_ini is null) then
    perform app.raise_domain_error('AVAILABILITY_INVALID', 'Confira o tipo, o periodo e o horario'); end if;
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church_id::text));
  if v_kind = 'unavailable' then
    select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'data', a.appointment_date, 'inicio', to_char(a.start_time, 'HH24:MI'),
                    'pessoaNome', coalesce(pe.full_name, a.person_name, '')) order by a.appointment_date, a.start_time), '[]'::jsonb) into v_af
      from app.pastoral_appointments a left join app.people pe on pe.id = a.person_id
     where a.agenda_id = v_ag and a.status in ('scheduled','confirmed') and a.appointment_date between greatest(v_de, v_hoje) and v_ate
       and (v_ini is null or (a.start_time < v_fim and a.end_time > v_ini));
    if jsonb_array_length(v_af) > 0 and not coalesce((p->>'confirmar')::boolean, false) then
      return jsonb_build_object('ok', false, 'precisaConfirmar', true, 'atendimentos', v_af); end if;
  end if;
  insert into app.pastoral_availability (church_id, agenda_id, kind, date_from, date_to, time_from, time_to, reason, created_by_user_account_id)
  values (p_church_id, v_ag, v_kind, v_de, v_ate, v_ini, v_fim, nullif(left(btrim(coalesce(p->>'motivo', '')), 200), ''), app.current_user_account_id())
  returning id into v_id;
  perform private.v39_gab_log(p_church_id, 'availability', v_id, 'created', jsonb_build_object('tipo', v_kind, 'de', v_de, 'ate', v_ate, 'ini', v_ini, 'fim', v_fim));
  return jsonb_build_object('ok', true, 'id', v_id, 'atendimentos', v_af);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_availability_cancel(p_church_id uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); r app.pastoral_availability;
begin
  select * into r from app.pastoral_availability where id = p_id and church_id = p_church_id for update;
  if r.id is null or not private.v39_gab_owner(p_church_id, r.agenda_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o dono altera a agenda'); end if;
  if r.status = 'cancelled' then return jsonb_build_object('ok', true); end if;
  update app.pastoral_availability set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = app.current_user_account_id(), updated_at = now() where id = r.id;
  perform private.v39_gab_log(p_church_id, 'availability', r.id, 'cancelled');
  return jsonb_build_object('ok', true);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_schedule(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_ag uuid := nullif(p->>'agendaId', '')::uuid; v_pes uuid := nullif(p->>'pessoaId', '')::uuid; v_data date; v_ini time;
begin
  if not (coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false) or private.v39_gab_owner(p_church_id, v_ag)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para agendar'); end if;
  begin v_data := (p->>'data')::date; v_ini := (p->>'hora')::time; exception when others then perform app.raise_domain_error('DATE_TIME_REQUIRED', 'Informe data e horario'); end;
  if not exists (select 1 from app.church_people where church_id = p_church_id and person_id = v_pes and ended_at is null) then
    perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada nesta igreja'); end if;
  if not private.v39_inst_has_consent(p_church_id, v_pes) then
    if not coalesce((p->>'autorizou')::boolean, false) then perform app.raise_domain_error('CONSENT_REQUIRED', 'Confirme a autorizacao de uso dos dados (LGPD)'); end if;
    if nullif(btrim(coalesce(p->>'responsavel', '')), '') is null
       and exists (select 1 from app.people where id = v_pes and birth_date > current_date - interval '18 years') then
      perform app.raise_domain_error('CONSENT_REPRESENTATIVE_REQUIRED', 'Menor de 18 anos: informe o nome do responsavel que autorizou'); end if;
    perform app.v39_person_consent_set(p_church_id, v_pes, 'Sim', p->>'responsavel');
  end if;
  return private.v39_gab_book(p_church_id, v_ag, v_pes, v_data, v_ini, p->>'assunto', null);
end $f$
$cmd$;
execute $cmd$
-- Secretaria (schedule): marcar como agendado, confirmado ou cancelado. Atendido e Faltou: só o dono.
create function app.v39_gab_set_status(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); a app.pastoral_appointments; v_st text := p->>'status'; v_owner boolean; v_mot text := btrim(coalesce(p->>'motivo', ''));
begin
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church_id::text));
  select * into a from app.pastoral_appointments where id = nullif(p->>'id', '')::uuid and church_id = p_church_id for update;
  if a.id is null then perform app.raise_domain_error('APPOINTMENT_NOT_FOUND', 'Atendimento nao encontrado'); end if;
  v_owner := private.v39_gab_owner(p_church_id, a.agenda_id);
  if not (v_owner or coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false)) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if v_st is null or v_st not in ('scheduled','confirmed','completed','cancelled','no_show') then perform app.raise_domain_error('INVALID_APPOINTMENT_STATUS', 'Situacao invalida'); end if;
  if not v_owner and (v_st in ('completed','no_show') or a.status in ('completed','no_show')) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o pastor registra o atendimento'); end if;
  if a.status in ('cancelled','rescheduled') then perform app.raise_domain_error('APPOINTMENT_CLOSED', 'Atendimento ja cancelado ou remarcado'); end if;
  if v_st = 'cancelled' and length(v_mot) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo do cancelamento'); end if;
  update app.pastoral_appointments set status = v_st, cancel_reason = case when v_st = 'cancelled' then left(v_mot, 300) else cancel_reason end,
         updated_at = now(), updated_by_user_account_id = app.current_user_account_id()
   where id = a.id;
  perform private.v39_gab_log(p_church_id, 'appointment', a.id, v_st, jsonb_build_object('anterior', a.status));
  return jsonb_build_object('ok', true, 'status', v_st);
end $f$
$cmd$;
execute $cmd$
-- Operação única: se o horário novo falhar, a exceção desfaz tudo e o antigo fica como estava.
create function app.v39_gab_reschedule(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); a app.pastoral_appointments; v_ag uuid; v_data date; v_ini time; r jsonb;
begin
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church_id::text));
  select * into a from app.pastoral_appointments where id = nullif(p->>'id', '')::uuid and church_id = p_church_id for update;
  if a.id is null then perform app.raise_domain_error('APPOINTMENT_NOT_FOUND', 'Atendimento nao encontrado'); end if;
  v_ag := coalesce(nullif(p->>'agendaId', '')::uuid, a.agenda_id);
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false)
     and not (private.v39_gab_owner(p_church_id, a.agenda_id) and private.v39_gab_owner(p_church_id, v_ag)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if a.status not in ('scheduled','confirmed') then perform app.raise_domain_error('APPOINTMENT_CLOSED', 'So atendimento agendado pode ser remarcado'); end if;
  begin v_data := (p->>'data')::date; v_ini := (p->>'hora')::time; exception when others then perform app.raise_domain_error('DATE_TIME_REQUIRED', 'Informe data e horario'); end;
  update app.pastoral_appointments set status = 'rescheduled', updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = a.id;
  -- o assunto não acompanha a troca de pastor
  r := private.v39_gab_book(p_church_id, v_ag, a.person_id, v_data, v_ini, case when v_ag = a.agenda_id then a.subject end, a.id);
  perform private.v39_gab_log(p_church_id, 'appointment', a.id, 'rescheduled', jsonb_build_object('novo', r->>'id'));
  return r || jsonb_build_object('anteriorId', a.id);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_note_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); a app.pastoral_appointments; v_json jsonb; v_id uuid; k text; v_ret text := nullif(btrim(coalesce(p->>'retorno', '')), '');
begin
  select * into a from app.pastoral_appointments where id = nullif(p->>'atendimentoId', '')::uuid and church_id = p_church_id for update;
  if a.id is null or not private.v39_gab_owner(p_church_id, a.agenda_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem atende escreve as anotacoes'); end if;
  if a.status in ('cancelled','rescheduled') then perform app.raise_domain_error('APPOINTMENT_CLOSED', 'Este atendimento foi cancelado ou remarcado'); end if;
  if a.person_id is null then perform app.raise_domain_error('PERSON_NOT_FOUND', 'Atendimento sem pessoa'); end if;
  if v_ret is not null then begin perform v_ret::date; exception when others then perform app.raise_domain_error('RETURN_DATE_INVALID', 'Data de retorno invalida'); end; end if;
  v_json := jsonb_build_object('v', 1, 'appointment_id', a.id, 'person_id', a.person_id, 'owner_person_id', v_me, 'retorno', v_ret, 'saved_at', now());
  foreach k in array array['queixa','anamnese','exame','avaliacao','conduta','receita','comentarios'] loop
    if length(coalesce(p->>k, '')) > 6000 then perform app.raise_domain_error('RECORD_TOO_LONG', 'Cada campo aceita ate 6000 caracteres'); end if;
    v_json := v_json || jsonb_build_object(k, coalesce(p->>k, ''));
  end loop;
  insert into app.pastoral_notes (church_id, appointment_id, person_id, owner_person_id, encrypted_payload, content_hash, updated_by_user_account_id)
  values (p_church_id, a.id, a.person_id, v_me,
          encode(extensions.pgp_sym_encrypt(v_json::text, private.v39_inst_rec_key(), 'cipher-algo=aes256'), 'base64'),
          encode(extensions.digest(v_json::text, 'sha256'), 'hex'), app.current_user_account_id())
  on conflict (appointment_id) do update set encrypted_payload = excluded.encrypted_payload, content_hash = excluded.content_hash,
          owner_person_id = excluded.owner_person_id, updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id
  returning id into v_id;
  insert into app.pastoral_note_log (church_id, user_account_id, appointment_id, person_id, action) values (p_church_id, app.current_user_account_id(), a.id, a.person_id, 'save');
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$
$cmd$;
execute $cmd$
-- Só as anotações das próprias agendas. Toda leitura é registrada.
create function app.v39_gab_note_list(p_church_id uuid, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); r record; v_key text; v_plain jsonb; v_out jsonb := '[]'::jsonb; v_bad integer := 0;
begin
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false) or not exists (select 1 from app.pastoral_appointments a
       join app.pastoral_agendas g on g.id = a.agenda_id where a.church_id = p_church_id and a.person_id = p_person_id and g.person_id = v_me) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem atendeu le as anotacoes'); end if;
  v_key := private.v39_inst_rec_key();
  for r in select n.appointment_id, n.person_id, n.owner_person_id, n.encrypted_payload, n.content_hash, n.updated_at, a.appointment_date, a.start_time, a.agenda_id
             from app.pastoral_notes n join app.pastoral_appointments a on a.id = n.appointment_id join app.pastoral_agendas g on g.id = a.agenda_id
            where n.church_id = p_church_id and n.person_id = p_person_id and g.person_id = v_me
            order by a.appointment_date desc, a.start_time desc limit 200
  loop
    begin
      v_plain := extensions.pgp_sym_decrypt(decode(r.encrypted_payload, 'base64'), v_key)::jsonb;
      if v_plain->>'appointment_id' is distinct from r.appointment_id::text or v_plain->>'person_id' is distinct from r.person_id::text
         or v_plain->>'owner_person_id' is distinct from r.owner_person_id::text
         or encode(extensions.digest(v_plain::text, 'sha256'), 'hex') is distinct from r.content_hash then
        v_bad := v_bad + 1;
      else
        v_out := v_out || ((v_plain - 'v' - 'appointment_id' - 'person_id' - 'owner_person_id' - 'saved_at')
                 || jsonb_build_object('atendimentoId', r.appointment_id, 'agendaId', r.agenda_id, 'data', r.appointment_date,
                                       'hora', to_char(r.start_time, 'HH24:MI'), 'atualizadoEm', r.updated_at));
      end if;
    exception when others then v_bad := v_bad + 1;
    end;
  end loop;
  insert into app.pastoral_note_log (church_id, user_account_id, person_id, action) values (p_church_id, app.current_user_account_id(), p_person_id, 'read');
  return jsonb_build_object('itens', v_out, 'invalidos', v_bad);
end $f$
$cmd$;
execute $cmd$
create function app.v39_gab_people(p_church_id uuid, p_q text)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_me(p_church_id); v_q text := btrim(coalesce(p_q, '')); v_dig text := regexp_replace(coalesce(p_q, ''), '\D', '', 'g');
begin
  if not (coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if length(v_q) < 3 and length(v_dig) < 4 then return jsonb_build_object('itens', '[]'::jsonb); end if;
  return jsonb_build_object('itens', coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id', pe.id, 'nome', pe.full_name, 'codigo', coalesce(pe.person_code::text, ''), 'bairro', coalesce(ad.district, ''),
             'fone4', right(coalesce(f.fone, ''), 4), 'autorizou', private.v39_inst_has_consent(p_church_id, pe.id)) as x
      from app.people pe
      join app.church_people cp on cp.person_id = pe.id and cp.church_id = p_church_id and cp.ended_at is null and cp.status <> 'closed'
      left join lateral (select coalesce(pc.normalized_value, regexp_replace(pc.contact_value, '\D', '', 'g')) fone from app.person_contacts pc
                          where pc.person_id = pe.id and pc.contact_type in ('whatsapp','phone') and pc.valid_until is null
                          order by pc.is_primary desc, pc.created_at limit 1) f on true
      left join lateral (select a.district from app.person_addresses a where a.person_id = pe.id and a.valid_until is null
                          order by a.is_primary desc, a.created_at limit 1) ad on true
     where pe.status not in ('merged','restricted') and pe.anonymized_at is null
       and ((length(v_q) >= 3 and (pe.full_name ilike '%' || v_q || '%' or pe.preferred_name ilike '%' || v_q || '%'))
            or (length(v_dig) >= 4 and coalesce(f.fone, '') like '%' || v_dig || '%'))
     order by pe.full_name limit 20) t), '[]'::jsonb));
end $f$
$cmd$;
execute $cmd$
-- Cadastro básico na base única: mesma regra do cadastro básico atual (inclusive origem 'instituto', que não entra na fila de visitantes).
create function app.v39_gab_people_create(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_ua uuid := app.current_user_account_id();
  v_nome text := btrim(coalesce(p->>'nome', '')); v_fone text := regexp_replace(coalesce(p->>'fone', ''), '\D', '', 'g');
  v_cpf text := nullif(app.normalize_cpf(coalesce(p->>'cpf', '')), ''); v_nasc date; v_sexo text := nullif(btrim(coalesce(p->>'sexo', '')), '');
  v_resp text := nullif(btrim(coalesce(p->>'responsavel', '')), ''); v_id uuid; v_existe boolean := false; v_cand jsonb;
begin
  if not (coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if length(v_nome) < 3 then perform app.raise_domain_error('PERSON_REQUIRED_FIELD', 'Informe o nome completo'); end if;
  if lower(btrim(coalesce(p->>'autorizou', ''))) not in ('sim','true','s','yes') then
    perform app.raise_domain_error('CONSENT_REQUIRED', 'Sem a autorizacao da pessoa nao e possivel fazer o cadastro (LGPD)'); end if;
  begin v_nasc := nullif(p->>'nasc', '')::date; exception when others then perform app.raise_domain_error('PERSON_INVALID_FIELD', 'Data de nascimento invalida'); end;
  if v_nasc is not null and v_nasc > current_date - interval '18 years' and v_resp is null then
    perform app.raise_domain_error('CONSENT_REPRESENTATIVE_REQUIRED', 'Menor de 18 anos: informe o nome do responsavel que autorizou'); end if;
  if v_cpf is not null and not app.is_valid_cpf(v_cpf) then perform app.raise_domain_error('PERSON_CPF_INVALID', 'CPF invalido'); end if;
  if v_sexo is not null then v_sexo := nullif(app.v39_sexo_legado(v_sexo), ''); end if;
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church_id::text));   -- dois cadastros ao mesmo tempo não duplicam
  if v_cpf is not null then
    select pe.id into v_id from app.people pe where pe.cpf = v_cpf and pe.status <> 'merged' limit 1;
    if v_id is not null and not exists (select 1 from app.church_people cp join app.people pe on pe.id = cp.person_id
          where cp.church_id = p_church_id and cp.person_id = v_id and cp.ended_at is null and cp.status <> 'closed'
            and pe.status <> 'restricted' and pe.anonymized_at is null) then
      perform app.raise_domain_error('PERSON_CREATE_CONFLICT', 'Nao foi possivel concluir o cadastro'); end if;
  end if;
  if v_id is null then
    select pe.id into v_id from app.people pe join app.church_people cp on cp.person_id = pe.id and cp.church_id = p_church_id and cp.ended_at is null
     where pe.status not in ('merged','restricted') and pe.anonymized_at is null and cp.status <> 'closed'
       and private.v32_norm_name(pe.full_name) = private.v32_norm_name(v_nome)
       and ((v_fone <> '' and exists (select 1 from app.person_contacts pc where pc.person_id = pe.id and pc.contact_type in ('whatsapp','phone') and pc.valid_until is null
                                       and coalesce(pc.normalized_value, regexp_replace(pc.contact_value, '\D', '', 'g')) = v_fone))
            or (v_nasc is not null and pe.birth_date = v_nasc))
     limit 1;
  end if;
  -- só com o nome não dá para saber se é a mesma pessoa: devolve os homônimos para confirmar
  if v_id is null and v_fone = '' and v_nasc is null and not coalesce((p->>'confirmarNovo')::boolean, false) then
    select jsonb_agg(jsonb_build_object('id', pe.id, 'nome', pe.full_name, 'codigo', coalesce(pe.person_code::text, ''),
             'bairro', coalesce((select a.district from app.person_addresses a where a.person_id = pe.id and a.valid_until is null
                                  order by a.is_primary desc, a.created_at limit 1), '')) order by pe.full_name) into v_cand
      from app.people pe join app.church_people cp on cp.person_id = pe.id and cp.church_id = p_church_id and cp.ended_at is null and cp.status <> 'closed'
     where pe.status not in ('merged','restricted') and pe.anonymized_at is null
       and private.v32_norm_name(pe.full_name) = private.v32_norm_name(v_nome);
    if v_cand is not null then return jsonb_build_object('ok', false, 'precisaConfirmar', true, 'candidatos', v_cand); end if;
  end if;
  if v_id is not null then
    v_existe := true;
  else
    insert into app.people (full_name, birth_date, sex, cpf, created_by, updated_by) values (left(v_nome, 160), v_nasc, v_sexo, v_cpf, v_ua, v_ua) returning id into v_id;
    insert into app.church_people (church_id, person_id, status, source, started_at, notes, created_by, updated_by)
    values (p_church_id, v_id, 'visiting', 'instituto', (now() at time zone private.v39_cal_tz(p_church_id))::date, 'Cadastrado pelo Gabinete', v_ua, v_ua);
    if v_fone <> '' then
      insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary, created_by, updated_by)
      values (v_id, 'whatsapp', btrim(p->>'fone'), v_fone, true, v_ua, v_ua);
    end if;
  end if;
  if not private.v39_inst_has_consent(p_church_id, v_id) then perform app.v39_person_consent_set(p_church_id, v_id, 'Sim', v_resp); end if;
  return jsonb_build_object('ok', true, 'existente', v_existe,
    'pessoa', (select jsonb_build_object('id', pe.id, 'nome', pe.full_name, 'codigo', coalesce(pe.person_code::text, ''), 'autorizou', true) from app.people pe where pe.id = v_id));
end $f$
$cmd$;
execute $cmd$
-- LGPD: apaga assunto, motivo e anotações da pessoa; data, horário e situação ficam.
create function private.v39_gab_scrub_person(p_person uuid)
returns void language sql security definer set search_path to 'pg_catalog','app' as $f$
  delete from app.pastoral_notes where person_id = p_person;
  update app.pastoral_appointments set person_name = null, subject = null, cancel_reason = null, updated_at = now() where person_id = p_person;
$f$
$cmd$;
execute $cmd$
-- Anonimização: acrescenta uma única linha à definição que estiver no banco.
do $f$
declare v text := pg_get_functiondef('app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure);
  a text := 'perform private.v39_dsr_move(d.id, ''approved'', ''completed'', ''anonymized''';
begin
  if position('v39_gab_scrub_person' in v) > 0 then return; end if;
  if length(v) - length(replace(v, a, '')) <> length(a) then
    raise exception 'GAB: a funcao de anonimizacao mudou; revisar antes de aplicar'; end if;
  execute replace(v, a, 'perform private.v39_gab_scrub_person(v_person);' || chr(10) || '  ' || a);
end $f$
$cmd$;
execute $cmd$
-- Copia o que foi liberado em institute.care.pastoral (ficha e nível por igreja) para pastoral.care. Repetível.
create function private.v39_gab_copy_perms()
returns void language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_old uuid; v_new uuid;
begin
  select id into v_old from app.permissions where code = 'institute.care.pastoral';
  select id into v_new from app.permissions where code = 'pastoral.care';
  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, valid_until, granted_by_user_account_id)
  select o.church_user_access_id, v_new, o.effect, o.scope_type, o.scope_id, o.justification, o.valid_from, o.valid_until, o.granted_by_user_account_id
    from app.user_permission_overrides o
   where o.permission_id = v_old and o.revoked_at is null
     and not exists (select 1 from app.user_permission_overrides x where x.church_user_access_id = o.church_user_access_id and x.permission_id = v_new and x.revoked_at is null);
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason, updated_by_user_account_id)
  select d.church_id, d.level_code, v_new, d.allowed, 'GAB_1 copia', d.updated_by_user_account_id
    from app.level_permission_defaults d where d.permission_id = v_old and d.church_id is not null
  on conflict do nothing;
end $f$
$cmd$;
execute $cmd$
-- Cópia da agenda pastoral do Instituto. Só antes da virada; repetível (atualiza o que mudou na origem); confere quantidades.
create function private.v39_gab_migrate(p_church uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare r record; v_key text; v_plain jsonb; v_json jsonb; o_ag integer; d_ag integer; o_ap integer; d_ap integer; o_nt integer; d_nt integer; o_bl integer; d_bl integer;
begin
  if private.v39_gab_live(p_church) then return jsonb_build_object('ok', false, 'motivo', 'virada ja feita'); end if;
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church::text));
  perform private.v39_gab_copy_perms();
  if exists (select 1 from app.institute_agendas g left join app.institute_professionals ip on ip.id = g.professional_id
              where g.church_id = p_church and g.agenda_type = 'pastoral' and ip.person_id is null) then
    raise exception 'GAB: agenda pastoral sem pessoa ligada ao profissional; corrigir antes de migrar'; end if;
  if exists (select 1 from app.institute_clinical_records c join app.institute_appointments a on a.id = c.appointment_id join app.institute_agendas g on g.id = a.agenda_id
              where g.church_id = p_church and g.agenda_type = 'pastoral') then
    raise exception 'GAB: ha registro clinico antigo em atendimento pastoral; analisar antes de migrar'; end if;
  if exists (select 1 from app.institute_agendas g join app.institute_professionals ip on ip.id = g.professional_id
              where g.church_id = p_church and g.agenda_type = 'pastoral' and g.active and coalesce(g.settings->>'excluida', 'false') <> 'true'
              group by ip.person_id having count(*) > 1) then
    raise exception 'GAB: ha pastor com duas agendas pastorais ativas; inativar uma no Instituto antes de migrar'; end if;
  if exists (select 1 from app.institute_appointments a join app.institute_agendas g on g.id = a.agenda_id
              where g.church_id = p_church and g.agenda_type = 'pastoral' and a.status not in ('cancelled','rescheduled')
              group by a.agenda_id, a.appointment_date, a.start_time having count(*) > 1) then
    raise exception 'GAB: ha dois atendimentos ativos no mesmo dia e horario; cancelar um no Instituto antes de migrar'; end if;
  update app.pastoral_agendas set active = false where church_id = p_church and migrated_from is not null and active;
  insert into app.pastoral_agendas (church_id, person_id, title, location, slot_minutes, weekly, active, removed, legacy_settings, migrated_from, created_at, updated_at)
  select g.church_id, ip.person_id, left(case when length(btrim(g.title)) >= 2 then btrim(g.title) else 'Agenda pastoral' end, 120),
         nullif(btrim(coalesce(g.settings->>'local', '')), ''),
         least(240, greatest(10, coalesce(nullif(g.settings->>'duracao', '')::int, 30))),
         case when jsonb_typeof(g.settings->'horarios') = 'array' then g.settings->'horarios' else '[]'::jsonb end,
         g.active and coalesce(g.settings->>'excluida', 'false') <> 'true', coalesce(g.settings->>'excluida', 'false') = 'true',
         g.settings, g.id, g.created_at, g.updated_at
    from app.institute_agendas g join app.institute_professionals ip on ip.id = g.professional_id
   where g.church_id = p_church and g.agenda_type = 'pastoral'
  on conflict (migrated_from) do update set person_id = excluded.person_id, title = excluded.title, location = excluded.location, slot_minutes = excluded.slot_minutes,
    weekly = excluded.weekly, active = excluded.active, removed = excluded.removed, legacy_settings = excluded.legacy_settings, updated_at = excluded.updated_at;

  -- bloqueios de dia inteiro
  update app.pastoral_availability v set status = case when coalesce(g.legacy_settings->'bloqueios', '[]'::jsonb) @> to_jsonb(v.date_from::text) then 'active' else 'cancelled' end
    from app.pastoral_agendas g where g.id = v.agenda_id and g.church_id = p_church and v.migrated;
  insert into app.pastoral_availability (church_id, agenda_id, kind, date_from, date_to, reason, migrated)
  select distinct g.church_id, g.id, 'unavailable', (b.v)::date, (b.v)::date, 'Folga/feriado (migrado)', true
    from app.pastoral_agendas g
   cross join lateral jsonb_array_elements_text(case when jsonb_typeof(g.legacy_settings->'bloqueios') = 'array' then g.legacy_settings->'bloqueios' else '[]'::jsonb end) b(v)
   where g.church_id = p_church and g.migrated_from is not null
     and not exists (select 1 from app.pastoral_availability x where x.agenda_id = g.id and x.migrated and x.date_from = (b.v)::date);

  -- 'agendado · Cancelado: motivo' vira assunto + motivo do cancelamento
  insert into app.pastoral_appointments (church_id, agenda_id, person_id, person_name, protocol, appointment_date, start_time, end_time, status, subject, cancel_reason, migrated_from, created_at, updated_at)
  select a.church_id, g.id, a.patient_person_id, a.patient_name, case when a.patient_key ~ '^AT[0-9]+$' then a.patient_key else 'M' || left(a.id::text, 8) end, a.appointment_date, a.start_time,
         coalesce(a.end_time, private.v39_gab_time(least(1440, private.v39_gab_min(a.start_time) + g.slot_minutes))), a.status,
         nullif(case when position('Cancelado: ' in coalesce(a.notes, '')) > 0
                     then regexp_replace(left(a.notes, position('Cancelado: ' in a.notes) - 1), ' · $', '') else a.notes end, ''),
         case when position('Cancelado: ' in coalesce(a.notes, '')) > 0 then substr(a.notes, position('Cancelado: ' in a.notes) + 11) end,
         a.id, a.created_at, a.updated_at
    from app.institute_appointments a join app.pastoral_agendas g on g.migrated_from = a.agenda_id
   where a.church_id = p_church
  on conflict (migrated_from) do update set agenda_id = excluded.agenda_id, person_id = excluded.person_id, person_name = excluded.person_name,
    appointment_date = excluded.appointment_date, start_time = excluded.start_time, end_time = excluded.end_time, status = excluded.status,
    subject = excluded.subject, cancel_reason = excluded.cancel_reason, updated_at = excluded.updated_at;

  -- anotações: decifra, confere e cifra de novo com os identificadores novos
  for r in select c.*, n.id as novo_id, n.person_id as novo_person, g.person_id as dono
             from app.v39_inst_records c
             join app.pastoral_appointments n on n.migrated_from = c.appointment_id
             join app.pastoral_agendas g on g.id = n.agenda_id
            where c.church_id = p_church
  loop
    v_key := coalesce(v_key, private.v39_inst_rec_key());
    v_plain := extensions.pgp_sym_decrypt(decode(r.encrypted_payload, 'base64'), v_key)::jsonb;
    if v_plain->>'appointment_id' is distinct from r.appointment_id::text or v_plain->>'patient_person_id' is distinct from r.patient_person_id::text
       or encode(extensions.digest(v_plain::text, 'sha256'), 'hex') is distinct from r.content_hash or r.novo_person is distinct from r.patient_person_id then
      raise exception 'GAB: anotacao pastoral antiga nao confere; analisar antes de migrar'; end if;
    v_json := (v_plain - 'patient_person_id' - 'professional_id' - 'appointment_id' - 'v')
              || jsonb_build_object('v', 1, 'appointment_id', r.novo_id, 'person_id', r.novo_person, 'owner_person_id', r.dono);
    insert into app.pastoral_notes (church_id, appointment_id, person_id, owner_person_id, encrypted_payload, content_hash, created_at, updated_at)
    values (p_church, r.novo_id, r.novo_person, r.dono,
            encode(extensions.pgp_sym_encrypt(v_json::text, v_key, 'cipher-algo=aes256'), 'base64'),
            encode(extensions.digest(v_json::text, 'sha256'), 'hex'), r.created_at, r.updated_at)
    on conflict (appointment_id) do update set encrypted_payload = excluded.encrypted_payload, content_hash = excluded.content_hash,
      owner_person_id = excluded.owner_person_id, updated_at = excluded.updated_at;
    if not exists (select 1 from app.pastoral_note_log where appointment_id = r.novo_id and action = 'migrate') then
      insert into app.pastoral_note_log (church_id, appointment_id, person_id, action) values (p_church, r.novo_id, r.novo_person, 'migrate');
    end if;
  end loop;

  -- o que já foi anonimizado não volta na cópia
  perform private.v39_gab_scrub_person(p.id) from app.people p
   where p.anonymized_at is not null and exists (select 1 from app.pastoral_appointments a where a.church_id = p_church and a.person_id = p.id);

  select count(*) into o_ag from app.institute_agendas where church_id = p_church and agenda_type = 'pastoral';
  select count(*) into d_ag from app.pastoral_agendas where church_id = p_church and migrated_from is not null;
  select count(*) into o_ap from app.institute_appointments a join app.institute_agendas g on g.id = a.agenda_id where a.church_id = p_church and g.agenda_type = 'pastoral';
  select count(*) into d_ap from app.pastoral_appointments where church_id = p_church and migrated_from is not null;
  select count(*) into o_nt from app.v39_inst_records c join app.institute_appointments a on a.id = c.appointment_id join app.institute_agendas g on g.id = a.agenda_id where c.church_id = p_church and g.agenda_type = 'pastoral';
  select count(*) into d_nt from app.pastoral_notes n join app.pastoral_appointments a on a.id = n.appointment_id where n.church_id = p_church and a.migrated_from is not null;
  select count(*) into o_bl from (select distinct g.id, b.v from app.pastoral_agendas g
     cross join lateral jsonb_array_elements_text(case when jsonb_typeof(g.legacy_settings->'bloqueios') = 'array' then g.legacy_settings->'bloqueios' else '[]'::jsonb end) b(v)
     where g.church_id = p_church and g.migrated_from is not null) z;
  select count(*) into d_bl from app.pastoral_availability where church_id = p_church and migrated and status = 'active';
  if o_ag <> d_ag or o_ap <> d_ap or o_nt <> d_nt or o_bl <> d_bl then
    raise exception 'GAB: quantidades nao conferem (agendas %/%, atendimentos %/%, anotacoes %/%, bloqueios %/%)', o_ag, d_ag, o_ap, d_ap, o_nt, d_nt, o_bl, d_bl; end if;
  return jsonb_build_object('ok', true, 'agendas', d_ag, 'atendimentos', d_ap, 'anotacoes', d_nt, 'bloqueios', d_bl);
end $f$
$cmd$;
execute $cmd$
do $f$
declare r record;
begin
  for r in select n.nspname, p.proname, p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('app','private') and p.proname like 'v39\_gab\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
    if r.nspname = 'app' then execute format('grant execute on function %s to authenticated', r.sig); end if;
  end loop;
end $f$
$cmd$;
execute $cmd$
select private.v39_gab_migrate(c.id) from app.churches c
$cmd$;
  -- reverter (dentro de subtransação, desfeita em seguida)
  begin
    execute $cmd$
do $r$
declare r record; v text; a text := 'perform private.v39_gab_scrub_person(v_person);' || chr(10) || '  ';
begin
  set local lock_timeout = '3s';
  if exists (select 1 from app.pastoral_church_state)
     or exists (select 1 from app.pastoral_agendas where migrated_from is null)
     or exists (select 1 from app.pastoral_appointments where migrated_from is null)
     or exists (select 1 from app.pastoral_availability where not migrated)
     or exists (select 1 from app.pastoral_note_log where action <> 'migrate') then
    raise exception 'GAB_1 reverter: ja ha uso do Gabinete; nao reverter (nada e apagado)';
  end if;

  -- anonimização volta sem a linha do Gabinete
  v := pg_get_functiondef('app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure);
  if position(a in v) > 0 then execute replace(v, a, ''); end if;
  if position('v39_gab_' in pg_get_functiondef('app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure)) > 0 then
    raise exception 'GAB_1 reverter: nao foi possivel restaurar a anonimizacao'; end if;

  for r in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('app','private') and p.proname like 'v39\_gab\_%' loop
    execute format('drop function %s cascade', r.sig);
  end loop;

  drop table app.pastoral_history, app.pastoral_note_log, app.pastoral_notes, app.pastoral_appointments,
             app.pastoral_availability, app.pastoral_agendas, app.pastoral_church_state;
  alter table app.institute_agendas drop column if exists migrated_at;
  alter table app.institute_appointments drop column if exists migrated_at;

  delete from app.access_module_functions f using app.permissions p
   where p.id = f.permission_id and f.module_code = 'pastoral' and p.code in ('pastoral.cabinet.view', 'pastoral.care');
  update app.permissions set is_active = false where code in ('pastoral.cabinet.view', 'pastoral.care');
  update app.access_modules set name = 'Agenda pastoral', description = 'Agendar atendimentos pastorais.' where code = 'pastoral';
end $r$
$cmd$;
    perform pg_temp.gab_chk(to_regclass('app.pastoral_agendas') is null and not exists (select 1 from pg_proc where proname like 'v39\_gab\_%'), 'reverter');
    perform pg_temp.gab_chk((select name || '|' || coalesce(description, '') from app.access_modules where code = 'pastoral') = m0, 'nome e descricao do modulo');
    perform pg_temp.gab_chk((select md5(prosrc) from pg_proc where proname = 'v39_privacy_anonymize_execute') = an0, 'anonimizacao restaurada');
    raise exception 'REV_OK';
  exception when others then if sqlerrm <> 'REV_OK' then raise; end if; end;
  execute hq into h1; perform pg_temp.gab_chk(h1 = h0, 'saude depois do aplicar'); execute fq into s; perform pg_temp.gab_chk(s = f0, 'funcoes do Instituto intactas');
  perform pg_temp.gab_chk(app.v39_inst_dados(c, null, null) = d0, 'inst_dados igual');
  ok := ok || 'reverter,saude ';
  -- acesso
  for i in 1..8 loop
    perform pg_temp.gab_as(au[i]); r := app.v39_gab_access(c); j := app.v39_my_menu(c)->'chaves';
    perform pg_temp.gab_chk((r->>'gabinete')::boolean = (i <= 4) and (r->>'atender')::boolean = (i <= 4) and (r->>'agendar')::boolean = (i <= 5) and not (r->>'virada')::boolean, 'access ' || i || ' ' || r::text);
    perform pg_temp.gab_chk((j->>'gabinete')::boolean = (i <= 4) and (j->>'agendaPastoral')::boolean = (i <= 5), 'menu ' || i);
  end loop;
  foreach s in array array['access(%L)','agenda(%L)','agenda_save(%L,''{}'')','availability_save(%L,''{}'')','availability_cancel(%L,null)','schedule(%L,''{}'')','set_status(%L,''{}'')','reschedule(%L,''{}'')','note_save(%L,''{}'')','note_list(%L,null)','people(%L,''abc'')','people_create(%L,''{}'')'] loop
    perform pg_temp.gab_as(au[9]); perform pg_temp.gab_chk(pg_temp.gab_err('select app.v39_gab_' || format(s, c)) = 'ACCESS_DENIED', 'outra igreja ' || s);
    perform pg_temp.gab_as(au[1]); perform pg_temp.gab_chk(pg_temp.gab_err('select app.v39_gab_' || format(s, cb)) = 'ACCESS_DENIED', 'church_id de fora ' || s);
    if s not like 'access%' and s not like 'agenda(%' and s not like 'people(%' then
      perform pg_temp.gab_chk(pg_temp.gab_err('select app.v39_gab_' || format(s, c)) = 'GAB_NOT_LIVE', 'antes da virada ' || s);
    end if;
    if s not like 'access%' then
      for i in 6..8 loop perform pg_temp.gab_as(au[i]); perform pg_temp.gab_chk(pg_temp.gab_err('select app.v39_gab_' || format(s, c)) in ('PERMISSION_DENIED','GAB_NOT_LIVE'), 'negado ' || i || s); end loop;
    end if;
  end loop;
  begin
    update app.user_accounts set status = 'suspended', suspended_at = now() where id = acc[1];
    perform pg_temp.gab_as(au[1]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_access(%L)', c)) = 'ACCESS_DENIED' and pg_temp.gab_err(format('select app.v39_gab_agenda(%L)', c)) = 'ACCESS_DENIED', 'conta suspensa');
    raise exception 'SUB';
  exception when others then if sqlerrm <> 'SUB' then raise; end if; end;
  ok := ok || 'acesso,antes-da-virada,suspensa ';
  -- migração com dados sintéticos no Instituto da igreja de demonstração
  d := (now() at time zone 'America/Sao_Paulo')::date + 8; pac := pe[7]; key := private.v39_inst_rec_key();
  insert into app.institute_professionals (church_id, person_id, name, specialty, active) values (c, pe[1], 'Teste GAB', 'Pastor', true) returning id into prof;
  insert into app.institute_agendas (church_id, professional_id, agenda_type, title, active, settings) values (c, prof, 'pastoral', 'Teste GAB agenda', true,
    jsonb_build_object('duracao', 60, 'local', 'Sala teste', 'horarios', jsonb_build_array(jsonb_build_object('dow', extract(dow from d)::int, 'ini', '09:00', 'fim', '12:00')), 'bloqueios', jsonb_build_array((d + 70)::text, (d + 77)::text))) returning id into iag;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status, notes) values (c, iag, pac, 'AT90001', d + 35, '09:00', '10:00', 'scheduled', 'assunto antigo') returning id into a1;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status, notes) values (c, iag, pac, 'AT90002', d + 35, '10:00', '11:00', 'cancelled', 'outro · Cancelado: viagem') returning id into a2;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, status) values (c, iag, pac, 'AT90003', d - 20, '09:00', 'completed') returning id into a3;
  j := jsonb_build_object('v', 2, 'appointment_id', a3, 'patient_person_id', pac, 'professional_id', prof, 'queixa', 'NOTA-ANTIGA', 'retorno', null);
  insert into app.v39_inst_records (church_id, appointment_id, patient_person_id, professional_id, reserved, encrypted_payload, content_hash)
  values (c, a3, pac, prof, true, encode(extensions.pgp_sym_encrypt(j::text, key, 'cipher-algo=aes256'), 'base64'), encode(extensions.digest(j::text, 'sha256'), 'hex'));
  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification)
  select cua[7], id, 'allow', 'church', c, 'teste' from app.permissions where code = 'institute.care.pastoral';
  r := private.v39_gab_migrate(c); s := r::text; r := private.v39_gab_migrate(c);
  perform pg_temp.gab_chk(r::text = s, 'migrar 2x ' || s || r::text);
  select id into ag from app.pastoral_agendas where migrated_from = iag;
  perform pg_temp.gab_chk((select count(*) from app.pastoral_appointments where agenda_id = ag) = 3 and (select count(*) from app.pastoral_availability where agenda_id = ag and status = 'active') = 2 and (select count(*) from app.pastoral_notes where appointment_id in (select id from app.pastoral_appointments where agenda_id = ag)) = 1, 'contagem');
  perform pg_temp.gab_chk((select subject = 'outro' and cancel_reason = 'viagem' from app.pastoral_appointments where migrated_from = a2) and (select end_time = '10:00' from app.pastoral_appointments where migrated_from = a3), 'campos');
  perform pg_temp.gab_chk(private.v39_pode_conta(c, acc[7], 'pastoral.care'), 'excecao da ficha copiada');
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[1], revocation_reason = 'teste' where church_user_access_id = cua[7] and revoked_at is null;
  update app.institute_appointments set status = 'confirmed' where id = a1;
  update app.institute_agendas set settings = jsonb_set(settings, '{bloqueios}', jsonb_build_array((d + 70)::text)) where id = iag;
  r := private.v39_gab_migrate(c);
  perform pg_temp.gab_chk((select status = 'confirmed' from app.pastoral_appointments where migrated_from = a1) and (select count(*) from app.pastoral_availability where agenda_id = ag and status = 'active') = 1, 'resincroniza');
  select count(*) into n from app.pastoral_appointments; perform private.v39_gab_migrate(x.id) from app.churches x;
  perform pg_temp.gab_chk((select count(*) from app.pastoral_appointments) = n, 'sem duplicar');
  begin
    insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status) values (c, iag, pac, 'AT90004', d + 35, '09:00', '10:00', 'scheduled');
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select private.v39_gab_migrate(%L)', c)) like 'GAB: ha dois atendimentos%', 'choque na migracao');
    raise exception 'SUB';
  exception when others then if sqlerrm <> 'SUB' then raise; end if; end;
  ok := ok || 'migracao ';
  -- virada simulada
  insert into app.pastoral_church_state (church_id) values (c);
  perform pg_temp.gab_chk(private.v39_gab_migrate(c)->>'ok' = 'false', 'nao migra depois da virada');
  insert into app.level_modules (church_id, level_code, module_code, enabled) values (c, 'pastor', 'institute', false), (c, 'disciple', 'institute', false) on conflict do nothing;
  perform pg_temp.gab_as(au[1]); r := app.v39_gab_note_list(c, pac);
  perform pg_temp.gab_chk(jsonb_array_length(r->'itens') = 1 and r->'itens'->0->>'queixa' = 'NOTA-ANTIGA' and (r->>'invalidos')::int = 0, 'nota migrada ' || r::text);
  for i in 2..5 loop perform pg_temp.gab_as(au[i]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_note_list(%L,%L)', c, pac)) = 'PERMISSION_DENIED', 'nota alheia ' || i); end loop;
  -- agendas
  s := format('select app.v39_gab_agenda_save(%L,%L)', c, jsonb_build_object('titulo', 'Agenda B', 'duracao', 60, 'horarios', jsonb_build_array(jsonb_build_object('dow', extract(dow from d)::int, 'ini', '09:00', 'fim', '12:00'))));
  perform pg_temp.gab_as(au[2]); perform pg_temp.gab_chk(pg_temp.gab_err(s) = 'OK', 'agenda pastor 2'); perform pg_temp.gab_chk(pg_temp.gab_err(s) = 'GAB_AGENDA_DUPLICATE', 'duplicada');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_agenda_save(%L,%L)', c, jsonb_build_object('id', ag, 'titulo', 'x y'))) = 'PERMISSION_DENIED', 'agenda alheia');
  perform pg_temp.gab_as(au[5]); perform pg_temp.gab_chk(pg_temp.gab_err(s) = 'PERMISSION_DENIED', 'secretaria nao cria agenda');
  perform pg_temp.gab_as(au[4]); perform pg_temp.gab_chk(pg_temp.gab_err(s) = 'GAB_PASTOR_REQUIRED', 'master sem nivel pastor');
  perform pg_temp.gab_as(au[3]); r := app.v39_gab_agenda_save(c, jsonb_build_object('titulo', 'Agenda C', 'horarios', '[]'::jsonb)); ag3 := (r->>'id')::uuid;
  select id into ag2 from app.pastoral_agendas where church_id = c and person_id = pe[2] and active;
  ok := ok || 'agenda_save,nota ';
  -- pessoas
  perform pg_temp.gab_as(au[5]);
  s := jsonb_build_object('nome', 'Zz Pessoa Ficticia Gab', 'nasc', '1990-01-02', 'autorizou', 'sim')::text;
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_people_create(%L,%L)', c, '{"nome":"Zz Pessoa Ficticia Gab"}')) = 'CONSENT_REQUIRED', 'consent cadastro');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_people_create(%L,%L)', c, '{"nome":"Zz Outra","autorizou":"sim","cpf":"111.111.111-11"}')) = 'PERSON_CPF_INVALID', 'cpf');
  r := app.v39_gab_people_create(c, s::jsonb); rid := (r->'pessoa'->>'id')::uuid; r := app.v39_gab_people_create(c, s::jsonb);
  perform pg_temp.gab_chk((r->>'existente')::boolean and (r->'pessoa'->>'id')::uuid = rid and private.v39_inst_has_consent(c, rid), 'cadastro sem duplicar');
  perform pg_temp.gab_chk(not exists (select 1 from private.v39_gc_route_candidates(c) z(person_id) where z.person_id = rid), 'fora da fila de GC');
  perform pg_temp.gab_chk(jsonb_array_length(app.v39_gab_people(c, 'Ficticia Gab')->'itens') = 1, 'busca');
  r := app.v39_gab_people_create(c, '{"nome":"Zz Pessoa Ficticia Gab","autorizou":"sim"}');
  perform pg_temp.gab_chk((r->>'precisaConfirmar')::boolean and jsonb_array_length(r->'candidatos') = 1, 'homonimo');
  -- menor e pessoa restrita no agendamento
  insert into app.people (full_name, birth_date) values ('Zz Menor Ficticio Gab', current_date - 3650) returning id into kid;
  insert into app.church_people (church_id, person_id, status, started_at) values (c, kid, 'visiting', current_date);
  j := jsonb_build_object('agendaId', ag, 'data', d + 49, 'hora', '09:00', 'pessoaId', kid, 'autorizou', true);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j)) = 'CONSENT_REPRESENTATIVE_REQUIRED', 'menor sem responsavel');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j || '{"responsavel":"Responsavel Ficticio"}')) = 'OK', 'menor com responsavel');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j || jsonb_build_object('data', (now() at time zone 'America/Sao_Paulo')::date, 'hora', '00:00'))) = 'DATE_IN_PAST', 'horario passado hoje');
  begin
    update app.people set status = 'restricted', deactivated_at = now() where id = kid;
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j || '{"hora":"10:00"}')) = 'PERSON_NOT_FOUND' and jsonb_array_length(app.v39_gab_people(c, 'Menor Ficticio Gab')->'itens') = 0, 'pessoa restrita');
    raise exception 'SUB';
  exception when others then if sqlerrm <> 'SUB' then raise; end if; end;
  -- agenda de outra igreja com church_id próprio
  insert into app.pastoral_agendas (church_id, person_id, title) values (cb, pe[9], 'Zz outra igreja') returning id into ob;
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j || jsonb_build_object('agendaId', ob))) = 'GAB_AGENDA_NOT_FOUND', 'agenda de outra igreja: marcar');
  perform pg_temp.gab_as(au[1]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_agenda_save(%L,%L)', c, jsonb_build_object('id', ob, 'titulo', 'x y'))) = 'PERMISSION_DENIED'
    and pg_temp.gab_err(format('select app.v39_gab_availability_save(%L,%L)', c, jsonb_build_object('agendaId', ob, 'tipo', 'unavailable', 'de', d))) = 'PERMISSION_DENIED', 'agenda de outra igreja: alterar');
  -- aviso de culto/evento no mesmo horário; evento recusado é ignorado
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, responsible_person_id)
  values (c, 'Zz Evento Ficticio', 'teste', ((d + 42) + time '09:00') at time zone 'America/Sao_Paulo', ((d + 42) + time '10:00') at time zone 'America/Sao_Paulo', pe[1]);
  select id into min_id from app.ministries where church_id = c limit 1;
  perform set_config('app.v39_cal_decidindo', '1', true);   -- o gatilho do calendario zera a aprovacao fora da RPC de decisao
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, responsible_person_id, ministry_id, visibility, approval_status, approval_reason)
  values (c, 'Zz Evento Recusado', 'teste', ((d + 42) + time '09:00') at time zone 'America/Sao_Paulo', ((d + 42) + time '10:00') at time zone 'America/Sao_Paulo', pe[1], min_id, 'church', 'rejected', 'teste');
  perform set_config('app.v39_cal_decidindo', '', true);
  perform pg_temp.gab_chk((select count(*) from app.church_events where church_id = c and name = 'Zz Evento Recusado' and approval_status = 'rejected') = 1, 'evento recusado montado');
  perform pg_temp.gab_as(au[5]);
  r := app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag, 'data', d + 42, 'hora', '09:00', 'pessoaId', kid));
  perform pg_temp.gab_chk(jsonb_array_length(r->'avisos') = 1 and r->'avisos'->0->>'nome' = 'Culto ou evento', 'aviso de conflito ' || r::text);
  ok := ok || 'pessoas,menor,restrita,outra-agenda,conflito ';
  -- marcação
  s := jsonb_build_object('agendaId', ag, 'data', d, 'hora', '09:00', 'pessoaId', pac, 'assunto', 'ASSUNTO-SECRETO')::text;
  perform pg_temp.gab_as(au[5]);
  if not private.v39_inst_has_consent(c, pac) then
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, s)) = 'CONSENT_REQUIRED', 'consent marcar'); end if;
  s := (s::jsonb || '{"autorizou":true}')::text;
  r := app.v39_gab_schedule(c, s::jsonb); ap := (r->>'id')::uuid;
  perform pg_temp.gab_chk(position('ASSUNTO' in r::text) = 0, 'retorno sem assunto');
  perform pg_temp.gab_chk(exists (select 1 from pg_locks where locktype = 'advisory' and pid = pg_backend_pid()), 'trava');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, s)) = 'SLOT_TAKEN', 'ocupado');
  perform pg_temp.gab_chk(pg_temp.gab_err(format($q$insert into app.pastoral_appointments (church_id,agenda_id,protocol,appointment_date,start_time,end_time) values (%L,%L,'X1',%L,'09:00','10:00')$q$, c, ag, d)) like '%pastoral_appointments_slot_uk%', 'indice unico');
  for n in 1..4 loop
    j := s::jsonb || (array['{"hora":"08:00"}','{"hora":"09:30"}', jsonb_build_object('data', (now() at time zone 'America/Sao_Paulo')::date - 1)::text, jsonb_build_object('agendaId', ag3, 'hora', '10:00')::text])[n]::jsonb;
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j)) = (array['SLOT_OUTSIDE_HOURS','SLOT_OUTSIDE_HOURS','DATE_IN_PAST','GAB_NO_HOURS'])[n], 'regra ' || n);
  end loop;
  for i in 6..8 loop perform pg_temp.gab_as(au[i]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, s)) = 'PERMISSION_DENIED', 'marcar negado ' || i); end loop;
  ok := ok || 'marcacao ';
  -- indisponibilidade, extra, virada do dia
  perform pg_temp.gab_as(au[1]);
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d, 'ini', '10:00', 'fim', '11:00', 'motivo', 'MOTIVO-SECRETO'));
  perform pg_temp.gab_chk((r->>'ok')::boolean, 'bloqueio parcial');
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d, 'ini', '09:00', 'fim', '09:30', 'motivo', 'MOTIVO-SECRETO'));
  perform pg_temp.gab_chk((r->>'precisaConfirmar')::boolean and jsonb_array_length(r->'atendimentos') = 1, 'pede confirmacao');
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d, 'ini', '09:00', 'fim', '09:30', 'motivo', 'MOTIVO-SECRETO', 'confirmar', true)); bl := (r->>'id')::uuid;
  perform pg_temp.gab_chk((select status = 'scheduled' from app.pastoral_appointments where id = ap), 'nada cancelado sozinho');
  perform app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d + 7));
  perform app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d + 14, 'ate', d + 21));
  perform app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag, 'tipo', 'extra', 'de', d + 1, 'ini', '22:00', 'fim', '24:00'));
  perform pg_temp.gab_as(au[5]);
  for n in 1..6 loop
    j := s::jsonb || jsonb_build_object('data', (array[d, d + 7, d + 14, d + 21, d + 1, d + 2])[n], 'hora', (array['10:00','09:00','09:00','09:00','23:30','22:00'])[n]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, j)) = (array['SLOT_BLOCKED','SLOT_BLOCKED','SLOT_BLOCKED','SLOT_BLOCKED','SLOT_OUTSIDE_HOURS','SLOT_OUTSIDE_HOURS'])[n], 'bloqueio ' || n);
  end loop;
  r := app.v39_gab_schedule(c, s::jsonb || jsonb_build_object('data', d + 1, 'hora', '23:00'));
  perform pg_temp.gab_chk(r->>'fim' = '24:00', 'fim meia-noite ' || r::text);
  r := app.v39_gab_schedule(c, s::jsonb || '{"hora":"11:00"}'); ap2 := (r->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_availability_save(%L,%L)', c, jsonb_build_object('agendaId', ag, 'tipo', 'unavailable', 'de', d))) = 'PERMISSION_DENIED', 'secretaria nao bloqueia');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_availability_cancel(%L,%L)', c, bl)) = 'PERMISSION_DENIED', 'secretaria nao desbloqueia');
  perform pg_temp.gab_as(au[2]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_availability_cancel(%L,%L)', c, bl)) = 'PERMISSION_DENIED', 'outro pastor nao desbloqueia');
  ok := ok || 'disponibilidade ';
  -- quem vê o quê
  for i in 1..5 loop
    perform pg_temp.gab_as(au[i]); r := app.v39_gab_agenda(c, d - 30, d + 40);
    select x into j from jsonb_array_elements(r->'atendimentos') x where x->>'id' = ap::text;
    perform pg_temp.gab_chk((j->>'remarcar')::boolean, 'selo remarcar ' || i);
    perform pg_temp.gab_chk((j->>'pessoaNome' <> '') = (i in (1, 5)), 'nome ' || i);
    perform pg_temp.gab_chk((position('ASSUNTO-SECRETO' in r::text) > 0) = (i = 1) and (position('MOTIVO-SECRETO' in r::text) > 0) = (i = 1) and position('NOTA-ANTIGA' in r::text) = 0, 'sigilo ' || i);
  end loop;
  perform pg_temp.gab_as(au[1]); perform app.v39_gab_availability_cancel(c, bl);
  perform pg_temp.gab_chk((select status = 'cancelled' from app.pastoral_availability where id = bl), 'cancelar bloqueio');
  ok := ok || 'sigilo ';
  -- remarcar e situação
  perform pg_temp.gab_as(au[5]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_reschedule(%L,%L)', c, jsonb_build_object('id', ap, 'data', d, 'hora', '11:00'))) = 'SLOT_TAKEN', 'remarcar ocupado');
  perform pg_temp.gab_chk((select status = 'scheduled' from app.pastoral_appointments where id = ap), 'original mantido');
  r := app.v39_gab_reschedule(c, jsonb_build_object('id', ap, 'data', d + 28, 'hora', '09:00')); rid := (r->>'id')::uuid;
  perform pg_temp.gab_chk((select status = 'rescheduled' from app.pastoral_appointments where id = ap) and (select rescheduled_from = ap and subject = 'ASSUNTO-SECRETO' from app.pastoral_appointments where id = rid), 'remarcado');
  for n in 1..3 loop
    s := format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', rid, 'status', (array['confirmed','completed','cancelled'])[n]));
    perform pg_temp.gab_chk(pg_temp.gab_err(s) = (array['OK','PERMISSION_DENIED','REASON_REQUIRED'])[n], 'status secretaria ' || n);
  end loop;
  perform app.v39_gab_set_status(c, jsonb_build_object('id', ap2, 'status', 'cancelled', 'motivo', 'teste'));
  for i in 6..8 loop perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', rid, 'status', 'confirmed'))) = 'PERMISSION_DENIED'
      and pg_temp.gab_err(format('select app.v39_gab_reschedule(%L,%L)', c, jsonb_build_object('id', rid, 'data', d + 42, 'hora', '09:00'))) = 'PERMISSION_DENIED', 'alterar negado ' || i);
  end loop;
  perform pg_temp.gab_as(au[1]); perform app.v39_gab_set_status(c, jsonb_build_object('id', rid, 'status', 'completed'));
  perform app.v39_gab_note_save(c, jsonb_build_object('atendimentoId', rid, 'comentarios', 'NOTA-NOVA'));
  perform app.v39_gab_note_save(c, jsonb_build_object('atendimentoId', rid, 'comentarios', 'NOTA-NOVA 2'));
  r := app.v39_gab_note_list(c, pac);
  perform pg_temp.gab_chk(jsonb_array_length(r->'itens') = 2 and position('NOTA-NOVA 2' in r::text) > 0 and not exists (select 1 from app.pastoral_notes where encrypted_payload like '%NOTA%'), 'anotacao cifrada');
  perform pg_temp.gab_chk((select count(*) from app.pastoral_note_log where person_id = pac and action = 'read') = 2, 'log leitura');
  for i in 2..5 loop perform pg_temp.gab_as(au[i]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_note_save(%L,%L)', c, jsonb_build_object('atendimentoId', rid))) = 'PERMISSION_DENIED', 'escrever nota ' || i); end loop;
  perform pg_temp.gab_as(au[5]); perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', rid, 'status', 'confirmed'))) = 'PERMISSION_DENIED', 'atendido so pastor muda');
  ok := ok || 'remarcar,status,anotacoes ';
  -- pastor sem pastoral.care
  begin
    insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification)
    select cua[2], id, 'deny', 'church', c, 'teste' from app.permissions where code = 'pastoral.care';
    perform pg_temp.gab_as(au[2]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_agenda_save(%L,%L)', c, jsonb_build_object('id', ag2, 'titulo', 'x y'))) = 'PERMISSION_DENIED'
      and pg_temp.gab_err(format('select app.v39_gab_note_list(%L,%L)', c, pac)) = 'PERMISSION_DENIED' and not (app.v39_gab_access(c)->>'atender')::boolean, 'pastor sem care');
    raise exception 'SUB';
  exception when others then if sqlerrm <> 'SUB' then raise; end if; end;
  -- inativa com atendimento futuro continua visível; reativar limpa removed
  perform pg_temp.gab_as(au[1]); perform app.v39_gab_agenda_save(c, jsonb_build_object('id', ag, 'titulo', 'Zz inativa', 'ativa', false));
  update app.pastoral_agendas set removed = true where id = ag;
  perform pg_temp.gab_as(au[5]); perform pg_temp.gab_chk(exists (select 1 from jsonb_array_elements(app.v39_gab_agenda(c)->'agendas') x where x->>'id' = ag::text), 'inativa visivel');
  perform pg_temp.gab_as(au[1]); perform app.v39_gab_agenda_save(c, jsonb_build_object('id', ag, 'titulo', 'Zz ativa', 'ativa', true));
  perform pg_temp.gab_chk((select active and not removed from app.pastoral_agendas where id = ag), 'reativar');
  -- anonimização
  select id into rid from app.people where full_name = 'Zz Pessoa Ficticia Gab' order by created_at limit 1;
  r := app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag, 'data', d + 28, 'hora', '10:00', 'pessoaId', rid, 'assunto', 'ASSUNTO-ANON')); ap := (r->>'id')::uuid;
  perform app.v39_gab_note_save(c, jsonb_build_object('atendimentoId', ap, 'comentarios', 'NOTA-ANON'));
  perform app.v39_gab_set_status(c, jsonb_build_object('id', ap, 'status', 'cancelled', 'motivo', 'MOTIVO-ANON'));
  insert into app.data_subject_requests (church_id, person_id, request_type, status, decision_at, decision_reason)
  values (c, rid, 'anonymization', 'approved', now(), 'teste') returning id into bl;
  perform pg_temp.gab_as(au[4]); perform app.v39_privacy_anonymize_execute(c, bl, 'ANONIMIZAR');
  perform pg_temp.gab_chk((select subject is null and cancel_reason is null and person_name is null and status = 'cancelled' and appointment_date = d + 28 from app.pastoral_appointments where id = ap)
    and not exists (select 1 from app.pastoral_notes where person_id = rid), 'anonimizacao');
  ok := ok || 'sem-care,reativar,anonimizacao ';
  -- privilégios
  perform pg_temp.gab_chk(not exists (select 1 from pg_class k join pg_namespace ns on ns.oid = k.relnamespace where ns.nspname = 'app' and k.relkind = 'r' and k.relname like 'pastoral\_%'
      and (not k.relrowsecurity or has_table_privilege('authenticated', k.oid, 'select,insert,update,delete') or has_table_privilege('anon', k.oid, 'select'))), 'tabelas fechadas');
  perform pg_temp.gab_chk(not exists (select 1 from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where p.proname like 'v39\_gab\_%'
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute') <> (ns.nspname = 'app'))), 'funcoes');
  perform pg_temp.gab_as(au[5]); set local role authenticated; r := app.v39_gab_agenda(c); reset role;
  perform pg_temp.gab_chk((select count(*) from app.institute_appointments where agenda_id = iag) = 3, 'origem intacta');
  ok := ok || 'privilegios';
  select string_agg(substr(p.proname, 9) || ':' || left(md5(replace(p.prosrc, chr(13), '')), 6), ',' order by p.proname) into s from pg_proc p where p.proname like 'v39\_gab\_%';
  raise exception 'TESTE GAB_1 CONCLUIDO (nada foi gravado): % | md5 funcoes %', ok, s;
end $t$;
