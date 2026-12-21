-- PLAN_1: teste com rollback (gerado: aplicar + casos). Termina em exceção; nada é gravado.
begin;
-- PLAN_1: módulo Planejamento Estratégico (contratos em docs/PLANEJAMENTO.md).
-- Só cria objetos novos (app.sp_*, funções v39_sp_*, permissões planning.*, 1 cron). Nada existente é alterado.

create table app.sp_plans (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  title text not null check (btrim(title) <> ''),
  starts_on date not null, ends_on date not null check (ends_on >= starts_on),
  purpose text, direction text,
  status text not null default 'draft' check (status in ('draft','published','closed','cancelled')),
  published_at timestamptz, closed_at timestamptz, closing_summary text, lessons text, closing_snapshot jsonb,
  status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_plans_church on app.sp_plans (church_id);

create table app.sp_cycles (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), plan_id uuid not null references app.sp_plans(id),
  title text not null check (btrim(title) <> ''),
  starts_on date not null, ends_on date not null check (ends_on >= starts_on),
  guidance text,
  status text not null default 'active' check (status in ('active','closed','cancelled')),
  closed_at timestamptz, closing_summary text, lessons text, closing_snapshot jsonb, status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_cycles_plan on app.sp_cycles (plan_id);

create table app.sp_materials (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), cycle_id uuid not null references app.sp_cycles(id),
  title text not null check (btrim(title) <> ''), url text check (url is null or url ~* '^https?://'), body text,
  required boolean not null default false,
  status text not null default 'active' check (status in ('active','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_materials_cycle on app.sp_materials (cycle_id);

create table app.sp_material_reads (
  material_id uuid not null references app.sp_materials(id), user_account_id uuid not null,
  read_at timestamptz not null default now(), primary key (material_id, user_account_id));

create table app.sp_objectives (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), plan_id uuid not null references app.sp_plans(id),
  cycle_id uuid references app.sp_cycles(id),
  title text not null check (btrim(title) <> ''), description text,
  status text not null default 'active' check (status in ('active','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_objectives_plan on app.sp_objectives (plan_id);

create table app.sp_goals (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), objective_id uuid not null references app.sp_objectives(id),
  name text not null check (btrim(name) <> ''),
  period text not null default 'annual' check (period in ('monthly','cycle','annual')),
  source text not null default 'manual' check (source in ('manual','active_members','net_growth','unique_visitors',
     'culto_attendance','gc_attendance','gc_participation','leaders_formed')),
  area_type text not null default 'church' check (area_type in ('church','sector','gc')), area_id uuid,
  unit text, baseline numeric, target numeric not null, formula text,
  status text not null default 'active' check (status in ('active','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_goals_obj on app.sp_goals (objective_id);

create table app.sp_goal_values (
  id bigint generated always as identity primary key,
  church_id uuid not null references app.churches(id), goal_id uuid not null references app.sp_goals(id),
  period_ref date not null, value numeric not null, note text,
  recorded_at timestamptz not null default now(), recorded_by uuid);
create index sp_goal_values_goal on app.sp_goal_values (goal_id);

create table app.sp_strategies (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), objective_id uuid not null references app.sp_objectives(id),
  title text not null check (btrim(title) <> ''), description text,
  status text not null default 'active' check (status in ('active','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_strategies_obj on app.sp_strategies (objective_id);

create table app.sp_actions (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), strategy_id uuid not null references app.sp_strategies(id),
  title text not null check (btrim(title) <> ''), description text,
  responsible_person_id uuid references app.people(id), participant_ids uuid[] not null default '{}',
  priority text not null default 'normal' check (priority in ('low','normal','high')),
  status text not null default 'pending' check (status in ('pending','in_progress','blocked','done','cancelled')),
  status_reason text, due_date date, done_at timestamptz,
  depends_on uuid[] not null default '{}', expected_result text, actual_result text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create index sp_actions_strategy on app.sp_actions (strategy_id);
create index sp_actions_church_due on app.sp_actions (church_id, due_date);

create table app.sp_areas (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  owner_type text not null check (owner_type in ('strategy','action','event')), owner_id uuid not null,
  area_type text not null check (area_type in ('church','sector','ministry','gc')), area_id uuid,
  check ((area_type = 'church') = (area_id is null)));
create unique index sp_areas_uq on app.sp_areas (owner_type, owner_id, area_type, coalesce(area_id, '00000000-0000-0000-0000-000000000000'));

create table app.sp_reports (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), action_id uuid not null references app.sp_actions(id),
  progress integer check (progress between 0 and 100), results text, difficulties text, evidence text,
  status text not null default 'submitted' check (status in ('submitted','approved','adjust')),
  review_note text, reviewed_at timestamptz, reviewed_by uuid,
  created_at timestamptz not null default now(), created_by uuid not null);
create index sp_reports_action on app.sp_reports (action_id);

create table app.sp_events (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), plan_id uuid not null references app.sp_plans(id),
  cycle_id uuid references app.sp_cycles(id), strategy_id uuid references app.sp_strategies(id),
  action_id uuid references app.sp_actions(id),
  kind text not null default 'event' check (kind in ('meeting','event','preparation','milestone','deadline','review')),
  title text not null check (btrim(title) <> ''), notes text, minutes text, location_text text,
  location_id uuid references app.church_locations(id),
  reminder_minutes integer[] check (reminder_minutes is null or reminder_minutes <@ array[0, 60, 1440, 10080]),
  date_mode text not null default 'absolute' check (date_mode in ('absolute','relative')),
  day date, offset_days integer, starts_time time, ends_time time,
  participation text not null default 'info' check (participation in ('required','optional','info')),
  vis_church boolean not null default false, vis_areas boolean not null default false,
  vis_leaders boolean not null default false, person_ids uuid[] not null default '{}',
  status text not null default 'planned' check (status in ('planned','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid,
  check ((date_mode = 'absolute' and day is not null) or (date_mode = 'relative' and offset_days is not null)));
create index sp_events_plan on app.sp_events (plan_id);
create index sp_events_church on app.sp_events (church_id);

create table app.sp_history (
  id bigint generated always as identity primary key, church_id uuid not null, entity text not null, entity_id uuid not null,
  old_row jsonb, new_row jsonb, reason text, changed_by uuid, changed_at timestamptz not null default now());
create index sp_history_ent on app.sp_history (church_id, entity, entity_id);

create table app.sp_notified (ref_id uuid not null, kind text not null, sent_at timestamptz not null default now(), primary key (ref_id, kind));

-- Só RPC: RLS ligada sem política e sem grant.
do $rls$ declare t text; begin
  foreach t in array array['sp_plans','sp_cycles','sp_materials','sp_material_reads','sp_objectives','sp_goals','sp_goal_values',
    'sp_strategies','sp_actions','sp_areas','sp_reports','sp_events','sp_history','sp_notified'] loop
    execute format('alter table app.%I enable row level security', t);
    execute format('revoke all on app.%I from anon, authenticated', t);
  end loop;
end $rls$;

create function private.v39_sp_log() returns trigger language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if to_jsonb(old) - 'updated_at' - 'updated_by' is distinct from to_jsonb(new) - 'updated_at' - 'updated_by' then
    insert into app.sp_history (church_id, entity, entity_id, old_row, new_row, reason, changed_by)
    values (new.church_id, tg_table_name, new.id, to_jsonb(old), to_jsonb(new),
            nullif(current_setting('app.sp_reason', true), ''), app.current_user_account_id());
  end if;
  return new;
end $f$;
do $trg$ declare t text; begin
  foreach t in array array['sp_plans','sp_cycles','sp_materials','sp_objectives','sp_goals','sp_strategies','sp_actions','sp_events'] loop
    execute format('create trigger %I after update on app.%I for each row execute function private.v39_sp_log()', t || '_log', t);
  end loop;
end $trg$;

-- ───────── permissões (modelo Módulos e níveis) ─────────
insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
  ('planning.view',   'Ver o planejamento estratégico', 'Consultar o plano publicado inteiro', 'planning', 'view', 'standard'),
  ('planning.manage', 'Definir o planejamento estratégico', 'Criar, publicar e encerrar plano, ciclos, objetivos, metas e estratégias', 'planning', 'manage', 'standard');
insert into app.access_modules (code, name, description, kind, sort_order, ready, is_active)
  values ('planning', 'Planejamento Estratégico', 'Plano anual, ciclos, metas e acompanhamento', 'nivel', 45, true, true);
insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select 'planning', id, case code when 'planning.view' then 'planejamentoVer' else 'planejamento' end,
         case code when 'planning.view' then 1 else 2 end, false
    from app.permissions where code like 'planning.%';
insert into app.level_modules (church_id, level_code, module_code, enabled) values (null, 'pastor', 'planning', true);
insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed)
  select null, 'pastor', id, true from app.permissions where code like 'planning.%';

-- ───────── apoio ─────────
create function private.v39_sp_person() returns uuid language sql stable security definer set search_path = pg_catalog, app as
$f$ select person_id from app.user_accounts where id = app.current_user_account_id() and status = 'active' $f$;

create function private.v39_sp_gate(p_church_id uuid) returns void language plpgsql stable security definer set search_path = pg_catalog, app as $f$
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
end $f$;

create function private.v39_sp_manage(p_church_id uuid) returns boolean language sql stable security definer set search_path = pg_catalog, private as
$f$ select coalesce(private.v39_pode(p_church_id, 'planning.manage'), false) $f$;

create function private.v39_sp_full(p_church_id uuid) returns boolean language sql stable security definer set search_path = pg_catalog, private as
$f$ select coalesce(private.v39_pode(p_church_id, 'planning.view') or private.v39_pode(p_church_id, 'planning.manage'), false) $f$;

/* áreas da pessoa logada pelo vínculo real: ministério, GC e setor */
create function private.v39_sp_my_areas(p_church_id uuid) returns table (area_type text, area_id uuid, leader boolean)
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with me as (select private.v39_sp_person() pid),
  sec as (
    select s.id from app.growth_group_sectors s, me where s.church_id = p_church_id and s.status = 'active'
       and (s.pastor_person_id = me.pid or (private.has_active_profile_in_church(p_church_id, array['supervisor','pastor','master'])
             and exists (select 1 from app.growth_group_sector_supervisors x where x.sector_id = s.id and x.person_id = me.pid and x.ended_at is null)))),
  a as (
    -- líder de ministério = private.v39_min_role (líder/auxiliar do cadastro ou Líder/Auxiliar/Coordenador na equipe)
    select 'ministry'::text t, m.id, (private.v39_min_role(p_church_id, m.id) = 'leader' or me.pid in (m.leader_person_id, m.assistant_person_id)) l
      from app.ministries m, me
     where m.church_id = p_church_id and m.status <> 'closed' and (me.pid in (m.leader_person_id, m.assistant_person_id)
        or exists (select 1 from app.ministry_memberships mm where mm.ministry_id = m.id and mm.person_id = me.pid and mm.status = 'active'))
    union all
    -- GC: vínculo ativo; lidera quem é líder ou supervisor no GC (mesma função da Agenda)
    select 'gc', g.id, private.has_active_gc_membership(g.id, array['leader','supervisor']) from app.growth_group_memberships gm
      join app.growth_groups g on g.id = gm.growth_group_id, me
     where g.church_id = p_church_id and gm.person_id = me.pid and gm.status = 'active' and gm.ended_at is null
    union all select 'sector', id, true from sec
    union all select 'gc', g.id, true from app.growth_groups g join sec on sec.id = g.sector_id where g.church_id = p_church_id
    union all select 'gc', g.id, true from app.growth_groups g where g.church_id = p_church_id and private.v39_supervises_gc(g.id)
    union all select 'sector', g.sector_id, false from app.growth_group_memberships gm
      join app.growth_groups g on g.id = gm.growth_group_id, me
     where g.church_id = p_church_id and g.sector_id is not null and gm.person_id = me.pid and gm.status = 'active' and gm.ended_at is null)
  select t, id, bool_or(l) from a group by t, id
$f$;

/* a área pertence à igreja */
create function private.v39_sp_area_ok(p_church_id uuid, p_type text, p_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app as $f$
  select case p_type
    when 'church' then p_id is null
    when 'sector' then exists (select 1 from app.growth_group_sectors where id = p_id and church_id = p_church_id)
    when 'ministry' then exists (select 1 from app.ministries where id = p_id and church_id = p_church_id)
    when 'gc' then exists (select 1 from app.growth_groups where id = p_id and church_id = p_church_id)
    else false end
$f$;

/* a estratégia alcança a área (direto, igreja toda ou pelo setor do GC) */
create function private.v39_sp_covers(p_strategy uuid, p_type text, p_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (select 1 from app.sp_areas a where a.owner_type = 'strategy' and a.owner_id = p_strategy
     and (a.area_type = 'church' or (a.area_type = p_type and a.area_id = p_id)
          or (a.area_type = 'sector' and p_type = 'gc' and exists (select 1 from app.growth_groups g where g.id = p_id and g.sector_id = a.area_id))))
$f$;

/* líder de TODAS as áreas do item (precisa ter ao menos uma) */
create function private.v39_sp_leads(p_church_id uuid, p_owner text, p_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select exists (select 1 from app.sp_areas where owner_type = p_owner and owner_id = p_id)
     and not exists (select 1 from app.sp_areas a where a.owner_type = p_owner and a.owner_id = p_id
           and not exists (select 1 from private.v39_sp_my_areas(p_church_id) m
                            where m.leader and m.area_type = a.area_type and m.area_id = a.area_id))
$f$;

create function private.v39_sp_action_ve(p_church_id uuid, p_action uuid) returns boolean
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare a app.sp_actions; v_me uuid := private.v39_sp_person();
begin
  select * into a from app.sp_actions where id = p_action and church_id = p_church_id;
  if a.id is null then return false; end if;
  if private.v39_sp_full(p_church_id) then return true; end if;
  if v_me is not null and (a.responsible_person_id = v_me or v_me = any (a.participant_ids)) then return true; end if;
  return exists (select 1 from app.sp_areas x join private.v39_sp_my_areas(p_church_id) m
      on m.area_type = x.area_type and m.area_id = x.area_id and m.leader where x.owner_type = 'action' and x.owner_id = a.id);
end $f$;

create function private.v39_sp_event_day(e app.sp_events) returns date language sql stable security definer set search_path = pg_catalog, app as $f$
  select case when e.date_mode = 'absolute' then e.day else
    coalesce((select c.starts_on from app.sp_cycles c where c.id = e.cycle_id),
             (select p.starts_on from app.sp_plans p where p.id = e.plan_id)) + e.offset_days end
$f$;

/* visibilidade do compromisso: rascunho só para quem gerencia ou criou */
create function private.v39_sp_event_ve(e app.sp_events) returns boolean
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_sp_person(); v_st text;
begin
  if private.v39_sp_manage(e.church_id) or e.created_by = app.current_user_account_id() then return true; end if;
  select status into v_st from app.sp_plans where id = e.plan_id;
  if v_st not in ('published','closed') then return false; end if;
  if e.vis_church or (v_me is not null and v_me = any (e.person_ids)) then return true; end if;
  if not (e.vis_areas or e.vis_leaders) then return false; end if;
  return exists (select 1 from app.sp_areas x join private.v39_sp_my_areas(e.church_id) m
      on x.area_type = 'church' or (m.area_type = x.area_type and m.area_id = x.area_id)
    where x.owner_type = 'event' and x.owner_id = e.id and (e.vis_areas or (e.vis_leaders and m.leader)));
end $f$;

create function private.v39_sp_areas_json(p_church_id uuid, p_owner text, p_id uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, app as $f$
  select coalesce(jsonb_agg(jsonb_build_object('tipo', a.area_type, 'id', a.area_id, 'nome', coalesce(
      (select name from app.ministries m where a.area_type = 'ministry' and m.id = a.area_id),
      (select name from app.growth_groups g where a.area_type = 'gc' and g.id = a.area_id),
      (select name from app.growth_group_sectors s where a.area_type = 'sector' and s.id = a.area_id),
      'Toda a igreja'))), '[]'::jsonb)
    from app.sp_areas a where a.church_id = p_church_id and a.owner_type = p_owner and a.owner_id = p_id
$f$;

create function private.v39_sp_nome(p_person uuid) returns text language sql stable security definer set search_path = pg_catalog, app as
$f$ select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = p_person and anonymized_at is null $f$;

create function private.v39_sp_set_areas(p_church_id uuid, p_owner text, p_id uuid, p_areas jsonb) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r record;
begin
  delete from app.sp_areas where church_id = p_church_id and owner_type = p_owner and owner_id = p_id;   -- só o vínculo; o histórico do item fica
  for r in select x->>'tipo' t, nullif(x->>'id', '')::uuid i from jsonb_array_elements(coalesce(p_areas, '[]'::jsonb)) x loop
    if not coalesce(private.v39_sp_area_ok(p_church_id, r.t, r.i), false) then
      perform app.raise_domain_error('AREA_INVALID', 'Area nao pertence a esta igreja');
    end if;
    insert into app.sp_areas (church_id, owner_type, owner_id, area_type, area_id) values (p_church_id, p_owner, p_id, r.t, r.i)
      on conflict do nothing;
  end loop;
end $f$;

create function private.v39_sp_ids(p_church_id uuid, p_json jsonb) returns uuid[]
language plpgsql stable security definer set search_path = pg_catalog, app as $f$
declare v uuid[];
begin
  select coalesce(array_agg(distinct x::uuid), '{}') into v from jsonb_array_elements_text(coalesce(p_json, '[]'::jsonb)) x;
  if exists (select 1 from unnest(v) i where not exists (select 1 from app.church_people c where c.church_id = p_church_id and c.person_id = i)) then
    perform app.raise_domain_error('PERSON_INVALID', 'Pessoa nao pertence a esta igreja');
  end if;
  return v;
end $f$;

/* pessoas marcadas + os integrantes de um grupo do Mensagens (cópia no momento de salvar; só quem gerencia) */
create function private.v39_sp_people(p_church_id uuid, p_ids jsonb, p_group uuid) returns uuid[]
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v uuid[] := private.v39_sp_ids(p_church_id, p_ids);
begin
  if p_group is null then return v; end if;
  if not private.v39_sp_manage(p_church_id) or not exists (select 1 from app.msg_groups where id = p_group and church_id = p_church_id and status = 'active') then
    perform app.raise_domain_error('GROUP_INVALID', 'Grupo nao disponivel'); end if;
  select coalesce(array_agg(distinct i), '{}') into v from (select unnest(v) i union select private.msg_group_people(p_church_id, p_group)) x where i is not null;
  return v;
end $f$;

-- ───────── indicadores ─────────
create function private.v39_sp_indicator(p_church_id uuid, p_source text, p_de date, p_ate date, p_area_type text default 'church', p_area_id uuid default null)
returns numeric language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v numeric; v_gcs uuid[];
begin
  if p_area_type = 'gc' then v_gcs := array[p_area_id];
  elsif p_area_type = 'sector' then select coalesce(array_agg(id), '{}') into v_gcs from app.growth_groups where church_id = p_church_id and sector_id = p_area_id;
  end if;   -- null = igreja toda
  if p_source = 'active_members' then
    select count(distinct person_id) into v from app.church_people where church_id = p_church_id
       and status in ('active','integrated','member','inactive','transferred')   -- 'closed' = cadastro excluído
       and coalesce(started_at, created_at::date) <= p_ate
       and case when ended_at is null then status in ('active','integrated','member') else ended_at > p_ate end;
  elsif p_source = 'net_growth' then
    select count(*) filter (where status in ('active','integrated','member','inactive','transferred') and coalesce(started_at, created_at::date) between p_de and p_ate)
         - count(*) filter (where status in ('inactive','transferred') and ended_at between p_de and p_ate)
      into v from app.church_people where church_id = p_church_id;
  elsif p_source = 'unique_visitors' and v_gcs is null then
    -- mesma regra de Relatórios (app.v39_event_visitors): presentes como visitante em culto/evento da igreja;
    -- cadastro excluído fora; volta de quem já estava num GC no dia não é visitante
    with b as (
      select coalesce(pe.merged_into_person_id, pe.id) pid, coalesce(x.notes, '') <> 'visita_igreja' novo,
             (e.starts_at at time zone 'America/Sao_Paulo')::date dia
        from app.church_event_participants x
        join app.church_events e on e.id = x.event_id and e.church_id = p_church_id and e.ministry_id is null
        join app.people pe on pe.id = x.person_id
       where x.participation_role = 'visitante' and x.registration_status <> 'cancelled' and x.attendance_status = 'present'
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate)
    select count(distinct b.pid) into v from b
     where exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = b.pid and cp.status <> 'closed')
       and (b.novo or not exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
             where gm.person_id = b.pid and g.church_id = p_church_id and gm.role_type = 'participant'
               and (gm.started_at is null or gm.started_at <= b.dia) and (gm.ended_at is null or gm.ended_at >= b.dia)));
  elsif p_source = 'unique_visitors' then   -- recorte de GC/setor: visitantes dos encontros
    select count(distinct coalesce(pe.merged_into_person_id, pe.id)) into v
      from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id join app.people pe on pe.id = a.person_id
     where m.church_id = p_church_id and a.participant_type = 'visitor' and a.attendance_status = 'present'
       and m.meeting_date between p_de and p_ate and m.growth_group_id = any (v_gcs);
  elsif p_source = 'culto_attendance' then
    select coalesce(sum(s.attendance_total), 0) into v from app.church_event_summaries s
      join app.church_events e on e.id = s.record_id
     where s.church_id = p_church_id and e.church_id = p_church_id and e.status <> 'cancelled'
       and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate;
  elsif p_source = 'gc_attendance' then
    select count(*) into v from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id
     where m.church_id = p_church_id and a.attendance_status = 'present' and m.status <> 'cancelled'
       and m.meeting_date between p_de and p_ate and (v_gcs is null or m.growth_group_id = any (v_gcs));
  elsif p_source = 'gc_participation' then
    select count(distinct gm.person_id) into v from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
     where g.church_id = p_church_id and (v_gcs is null or g.id = any (v_gcs))
       and coalesce(gm.started_at::date, gm.created_at::date) <= p_ate
       and case when gm.ended_at is null then gm.status = 'active' else gm.ended_at::date > p_ate end;
  elsif p_source = 'leaders_formed' then
    select count(*) into v from (
      select gm.person_id from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
       where g.church_id = p_church_id and gm.role_type = 'leader' and (v_gcs is null or g.id = any (v_gcs))
       group by gm.person_id having min(coalesce(gm.started_at::date, gm.created_at::date)) between p_de and p_ate) x;
  end if;
  return v;
end $f$;

create function private.v39_sp_goal_json(g app.sp_goals) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_de date; v_ate date; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; v_real numeric; v_meses jsonb; v_ref date;
begin
  select coalesce(case when g.period = 'cycle' then c.starts_on end, p.starts_on), coalesce(case when g.period = 'cycle' then c.ends_on end, p.ends_on)
    into v_de, v_ate
    from app.sp_objectives o join app.sp_plans p on p.id = o.plan_id left join app.sp_cycles c on c.id = o.cycle_id where o.id = g.objective_id;
  v_ref := greatest(v_de, least(v_ate, v_hoje));
  -- meta mensal: o realizado é o do mês corrente (ou do último mês do período)
  if g.source = 'manual' then
    select value into v_real from app.sp_goal_values where goal_id = g.id
       and (g.period <> 'monthly' or date_trunc('month', period_ref) = date_trunc('month', v_ref)) order by period_ref desc, id desc limit 1;
  elsif v_hoje >= v_de then
    v_real := private.v39_sp_indicator(g.church_id, g.source,
      case when g.period = 'monthly' then greatest(v_de, date_trunc('month', v_ref)::date) else v_de end, v_ref, g.area_type, g.area_id);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('mes', to_char(m, 'YYYY-MM'), 'valor',
      case when g.source = 'manual' then (select value from app.sp_goal_values x where x.goal_id = g.id
              and date_trunc('month', x.period_ref) = m order by x.period_ref desc, x.id desc limit 1)
      else private.v39_sp_indicator(g.church_id, g.source, greatest(v_de, m::date), least(v_ate, (m + interval '1 month - 1 day')::date), g.area_type, g.area_id) end) order by m), '[]'::jsonb)
    into v_meses from generate_series(date_trunc('month', v_de), date_trunc('month', least(v_ate, v_hoje)), interval '1 month') m;
  return jsonb_build_object('id', g.id, 'objetivoId', g.objective_id, 'nome', g.name, 'periodo', g.period, 'fonte', g.source,
    'areaTipo', g.area_type, 'areaId', g.area_id, 'unidade', g.unit, 'linhaBase', g.baseline, 'meta', g.target, 'formula', g.formula,
    'situacao', g.status, 'realizado', v_real, 'desvio', v_real - g.target,
    'atingimento', case when v_real is null or g.target = coalesce(g.baseline, 0) then null
                        else round(100 * (v_real - coalesce(g.baseline, 0)) / (g.target - coalesce(g.baseline, 0)), 1) end,
    'meses', v_meses);
end $f$;

-- ───────── leitura ─────────
create function app.v39_sp_access(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_areas jsonb; v_me uuid := private.v39_sp_person(); v_full boolean; v_resp boolean;
begin
  perform private.v39_sp_gate(p_church_id);
  v_full := private.v39_sp_full(p_church_id);
  select coalesce(jsonb_agg(jsonb_build_object('tipo', area_type, 'id', area_id)), '[]'::jsonb) into v_areas
    from private.v39_sp_my_areas(p_church_id) where leader;
  v_resp := exists (select 1 from app.sp_actions where church_id = p_church_id and (responsible_person_id = v_me or v_me = any (participant_ids)));
  return jsonb_build_object('gerencia', private.v39_sp_manage(p_church_id), 'vePlano', v_full, 'areas', v_areas,
    'usa', v_full or v_resp or (v_areas <> '[]'::jsonb
      and exists (select 1 from app.sp_plans where church_id = p_church_id and status in ('published','closed'))));
end $f$;

create function app.v39_sp_plans(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not (app.v39_sp_access(p_church_id)->>'usa')::boolean then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'tema', title, 'inicio', starts_on, 'fim', ends_on, 'situacao', status) order by starts_on desc)
    from app.sp_plans where church_id = p_church_id and (private.v39_sp_manage(p_church_id) or status in ('published','closed'))), '[]'::jsonb);
end $f$;

create function app.v39_sp_plan(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare p app.sp_plans; v_ger boolean; v_full boolean; v_acc uuid := app.current_user_account_id(); v_me uuid := private.v39_sp_person();
begin
  perform private.v39_sp_gate(p_church_id);
  select * into p from app.sp_plans where id = p_plan_id and church_id = p_church_id;
  v_ger := private.v39_sp_manage(p_church_id); v_full := private.v39_sp_full(p_church_id);
  if p.id is null or (not v_ger and p.status not in ('published','closed')) or not (app.v39_sp_access(p_church_id)->>'usa')::boolean then
    perform app.raise_domain_error('NOT_FOUND', 'Planejamento nao encontrado');
  end if;
  return jsonb_build_object(
    'gerencia', v_ger,
    'plano', jsonb_build_object('id', p.id, 'tema', p.title, 'inicio', p.starts_on, 'fim', p.ends_on, 'proposito', p.purpose,
      'direcionamento', p.direction, 'situacao', p.status, 'resumo', p.closing_summary, 'aprendizados', p.lessons, 'retrato', case when v_full then p.closing_snapshot end),
    'ciclos', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'tema', c.title, 'inicio', c.starts_on, 'fim', c.ends_on,
        'orientacoes', c.guidance, 'situacao', c.status, 'resumo', c.closing_summary, 'aprendizados', c.lessons,
        'materiais', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'titulo', m.title, 'url', m.url, 'texto', m.body, 'obrigatorio', m.required,
              'lidoEm', (select read_at from app.sp_material_reads r where r.material_id = m.id and r.user_account_id = v_acc),
              'leituras', case when v_ger then (select count(*) from app.sp_material_reads r where r.material_id = m.id) end) order by m.created_at)
            from app.sp_materials m where m.cycle_id = c.id and m.status = 'active'), '[]'::jsonb)) order by c.starts_on)
      from app.sp_cycles c where c.plan_id = p.id and c.status <> 'cancelled'), '[]'::jsonb),
    'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'cicloId', o.cycle_id, 'titulo', o.title, 'descricao', o.description,
        'metas', case when v_full or exists (select 1 from private.v39_sp_my_areas(p_church_id) where leader) then
            coalesce(
              (select jsonb_agg(x) from jsonb_array_elements(coalesce(
                  case when p.status = 'closed' then p.closing_snapshot end,
                  (select c.closing_snapshot from app.sp_cycles c where c.id = o.cycle_id and c.status = 'closed'))->'metas') x
                where x->>'objetivoId' = o.id::text),
              (select jsonb_agg(private.v39_sp_goal_json(g) order by g.created_at) from app.sp_goals g
                where g.objective_id = o.id and g.status = 'active' and p.status <> 'closed'), '[]'::jsonb) else '[]'::jsonb end,
        'estrategias', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'titulo', s.title, 'descricao', s.description,
              'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id),
              'podeAcao', p.status <> 'closed' and (v_ger or exists (select 1 from private.v39_sp_my_areas(p_church_id) m
                    where p.status = 'published' and m.leader and private.v39_sp_covers(s.id, m.area_type, m.area_id))),
              'acoes', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.title, 'descricao', a.description,
                    'responsavelId', a.responsible_person_id, 'responsavel', private.v39_sp_nome(a.responsible_person_id),
                    'participantes', a.participant_ids, 'prioridade', a.priority, 'situacao', a.status, 'motivo', a.status_reason, 'prazo', a.due_date,
                    'atrasada', a.status not in ('done','cancelled') and a.due_date < (now() at time zone 'America/Sao_Paulo')::date,
                    'dependeDe', a.depends_on, 'esperado', a.expected_result, 'realizado', a.actual_result,
                    'areas', private.v39_sp_areas_json(p_church_id, 'action', a.id),
                    'podeEditar', v_ger or private.v39_sp_leads(p_church_id, 'action', a.id),
                    'podeDevolver', v_ger or coalesce(a.responsible_person_id = v_me or v_me = any (a.participant_ids), false) or private.v39_sp_leads(p_church_id, 'action', a.id),
                    'devolutivas', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'progresso', r.progress, 'resultados', r.results,
                          'dificuldades', r.difficulties, 'evidencia', r.evidence, 'situacao', r.status, 'retorno', r.review_note, 'quando', r.created_at,
                          'autor', (select private.v39_sp_nome(person_id) from app.user_accounts where id = r.created_by),
                          'podeAvaliar', r.status = 'submitted' and r.created_by <> v_acc and (v_ger or exists (
                               select 1 from app.sp_areas x join app.growth_groups g on x.area_type = 'gc' and g.id = x.area_id
                                 join private.v39_sp_my_areas(p_church_id) m on m.area_type = 'sector' and m.area_id = g.sector_id and m.leader
                                where x.owner_type = 'action' and x.owner_id = a.id))) order by r.created_at desc)
                        from app.sp_reports r where r.action_id = a.id), '[]'::jsonb)) order by a.due_date nulls last, a.created_at)
                  from app.sp_actions a where a.strategy_id = s.id and private.v39_sp_action_ve(p_church_id, a.id)), '[]'::jsonb)) order by s.created_at)
            from app.sp_strategies s where s.objective_id = o.id and s.status = 'active'), '[]'::jsonb)) order by o.created_at)
      from app.sp_objectives o where o.plan_id = p.id and o.status = 'active'), '[]'::jsonb),
    'compromissos', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'cicloId', e.cycle_id, 'estrategiaId', e.strategy_id, 'acaoId', e.action_id,
        'tipo', e.kind, 'titulo', e.title, 'obs', e.notes, 'ata', e.minutes, 'local', coalesce((select name from app.church_locations l where l.id = e.location_id), e.location_text),
        'localId', e.location_id, 'localTexto', e.location_text, 'lembretes', e.reminder_minutes, 'modoData', e.date_mode,
        'data', private.v39_sp_event_day(e), 'dias', e.offset_days, 'inicio', to_char(e.starts_time, 'HH24:MI'), 'fim', to_char(e.ends_time, 'HH24:MI'),
        'participacao', e.participation, 'veIgreja', e.vis_church, 'veAreas', e.vis_areas, 'veLideres', e.vis_leaders,
        'pessoas', case when v_ger or e.created_by = v_acc then e.person_ids end, 'situacao', e.status,
        'areas', private.v39_sp_areas_json(p_church_id, 'event', e.id), 'podeEditar', v_ger or e.created_by = v_acc)
        order by private.v39_sp_event_day(e), e.starts_time)
      from app.sp_events e where e.plan_id = p.id and private.v39_sp_event_ve(e)), '[]'::jsonb));
end $f$;

/* camada "Planejamento Estratégico" dos calendários (igreja, ministério e GC) */
create function app.v39_sp_calendar(p_church_id uuid, p_de date, p_ate date, p_area_type text default null, p_area_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 400 then perform app.raise_domain_error('RANGE_INVALID', 'Periodo de ate 400 dias'); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'planoId', e.plan_id, 'titulo', e.title, 'tipo', e.kind, 'data', private.v39_sp_event_day(e),
      'inicio', to_char(e.starts_time, 'HH24:MI'), 'fim', to_char(e.ends_time, 'HH24:MI'),
      'local', coalesce((select name from app.church_locations l where l.id = e.location_id), e.location_text),
      'participacao', e.participation, 'cancelado', e.status = 'cancelled') order by private.v39_sp_event_day(e), e.starts_time)
    from app.sp_events e join app.sp_plans p on p.id = e.plan_id and p.status in ('published','closed')
   where e.church_id = p_church_id and private.v39_sp_event_day(e) between p_de and p_ate and private.v39_sp_event_ve(e)
     and (p_area_type is null or exists (select 1 from app.sp_areas x where x.owner_type = 'event' and x.owner_id = e.id
           and x.area_type = p_area_type and x.area_id = p_area_id))), '[]'::jsonb);
end $f$;

/* listas para os formulários: só quem gerencia ou lidera */
create function app.v39_sp_options(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_ger boolean;
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id);
  if not v_ger and not exists (select 1 from private.v39_sp_my_areas(p_church_id) where leader) then
    return jsonb_build_object('areas', '[]'::jsonb, 'pessoas', '[]'::jsonb, 'grupos', '[]'::jsonb, 'locais', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'grupos', case when v_ger then coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nome', name) order by name)
        from app.msg_groups where church_id = p_church_id and status = 'active'), '[]'::jsonb) else '[]'::jsonb end,
    'locais', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nome', name) order by name)
        from app.church_locations where church_id = p_church_id and status = 'active'), '[]'::jsonb),
    'areas', coalesce((select jsonb_agg(jsonb_build_object('tipo', t, 'id', i, 'nome', n) order by o, n) from (
        select 1 o, 'church' t, null::uuid i, 'Toda a igreja' n where v_ger
        union all select 2, 'sector', s.id, s.name from app.growth_group_sectors s where s.church_id = p_church_id and s.status = 'active'
        union all select 3, 'ministry', m.id, m.name from app.ministries m where m.church_id = p_church_id and m.status in ('planned','active')
        union all select 4, 'gc', g.id, g.name from app.growth_groups g where g.church_id = p_church_id and g.status = 'active') x
      where v_ger or exists (select 1 from private.v39_sp_my_areas(p_church_id) a where a.leader and a.area_type = x.t and a.area_id = x.i)), '[]'::jsonb),
    'pessoas', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nome', nome) order by nome) from (
        select distinct p.id, coalesce(nullif(btrim(p.preferred_name), ''), p.full_name) nome from app.people p
          join app.church_people c on c.person_id = p.id and c.church_id = p_church_id and c.status in ('active','integrated','member')
         where p.anonymized_at is null and p.status <> 'merged' and (v_ger
           or exists (select 1 from private.v39_sp_my_areas(p_church_id) a where a.leader and (
                (a.area_type = 'gc' and exists (select 1 from app.growth_group_memberships gm where gm.growth_group_id = a.area_id and gm.person_id = p.id and gm.status = 'active'))
             or (a.area_type = 'ministry' and exists (select 1 from app.ministry_memberships mm where mm.ministry_id = a.area_id and mm.person_id = p.id and mm.status = 'active')))))) y), '[]'::jsonb));
end $f$;

-- ───────── escrita ─────────
/* p_entidade: plano, ciclo, material, objetivo, meta, estrategia, acao, compromisso. p_id nulo = criar. */
create function app.v39_sp_save(p_church_id uuid, p_entidade text, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_acc uuid := app.current_user_account_id(); v_ger boolean; v_id uuid := coalesce(p_id, gen_random_uuid());
  v_plan app.sp_plans; v_plan_id uuid; v_ciclo uuid; v_obj uuid; v_est uuid; v_acao uuid; v_areas jsonb := coalesce(p->'areas', '[]'::jsonb); v_n integer;
  t text := nullif(btrim(coalesce(p->>'titulo', p->>'tema', p->>'nome')), ''); g app.sp_goals; a app.sp_actions; e app.sp_events; r record; v_resp uuid;
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id);
  if p_entidade not in ('acao','compromisso') and not v_ger then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  if t is null then perform app.raise_domain_error('NAME_REQUIRED', 'Informe o titulo'); end if;
  perform set_config('app.sp_reason', coalesce(p->>'motivoAlteracao', ''), true);
  if p_id is not null then
    execute format('select 1 from app.%I where id = $1 and church_id = $2', case p_entidade when 'plano' then 'sp_plans' when 'ciclo' then 'sp_cycles'
        when 'material' then 'sp_materials' when 'objetivo' then 'sp_objectives' when 'meta' then 'sp_goals' when 'estrategia' then 'sp_strategies'
        when 'acao' then 'sp_actions' else 'sp_events' end) using p_id, p_church_id;
    get diagnostics v_n = row_count;
    if v_n = 0 then perform app.raise_domain_error('NOT_FOUND', 'Item nao encontrado'); end if;
  end if;

  -- plano a que o item pertence (sempre confere a igreja)
  if p_entidade = 'plano' then v_plan_id := p_id;
  elsif p_entidade in ('ciclo','objetivo') then
    select plan_id into v_plan_id from app.sp_cycles where p_entidade = 'ciclo' and id = p_id and church_id = p_church_id;
    if v_plan_id is null then select plan_id into v_plan_id from app.sp_objectives where p_entidade = 'objetivo' and id = p_id and church_id = p_church_id; end if;
    v_plan_id := coalesce(v_plan_id, (p->>'planoId')::uuid);
  elsif p_entidade = 'material' then
    v_ciclo := coalesce((select cycle_id from app.sp_materials where id = p_id and church_id = p_church_id), (p->>'cicloId')::uuid);
    select plan_id into v_plan_id from app.sp_cycles where id = v_ciclo and church_id = p_church_id;
  elsif p_entidade in ('meta','estrategia') then
    v_obj := coalesce((select objective_id from app.sp_goals where p_entidade = 'meta' and id = p_id and church_id = p_church_id),
                      (select objective_id from app.sp_strategies where p_entidade = 'estrategia' and id = p_id and church_id = p_church_id),
                      (p->>'objetivoId')::uuid);
    select plan_id into v_plan_id from app.sp_objectives where id = v_obj and church_id = p_church_id;
  elsif p_entidade = 'acao' then
    v_est := coalesce((select strategy_id from app.sp_actions where id = p_id and church_id = p_church_id), (p->>'estrategiaId')::uuid);
    select o.plan_id into v_plan_id from app.sp_strategies s join app.sp_objectives o on o.id = s.objective_id where s.id = v_est and s.church_id = p_church_id;
  elsif p_entidade = 'compromisso' then
    v_plan_id := coalesce((select plan_id from app.sp_events where id = p_id and church_id = p_church_id), (p->>'planoId')::uuid);
  else perform app.raise_domain_error('ENTITY_INVALID', 'Tipo invalido'); end if;

  if not (p_entidade = 'plano' and p_id is null) then
    select * into v_plan from app.sp_plans where id = v_plan_id and church_id = p_church_id;
    if v_plan.id is null then perform app.raise_domain_error('NOT_FOUND', 'Planejamento nao encontrado'); end if;
    if v_plan.status in ('closed','cancelled') then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado nao pode ser alterado'); end if;
    if not v_ger and v_plan.status <> 'published' then perform app.raise_domain_error('PERMISSION_DENIED', 'Planejamento ainda nao publicado'); end if;
  end if;

  if p_entidade = 'plano' then
    if p_id is null then
      insert into app.sp_plans (id, church_id, title, starts_on, ends_on, purpose, direction, created_by, updated_by)
      values (v_id, p_church_id, t, (p->>'inicio')::date, (p->>'fim')::date, p->>'proposito', p->>'direcionamento', v_acc, v_acc);
    else
      update app.sp_plans set title = t, starts_on = (p->>'inicio')::date, ends_on = (p->>'fim')::date, purpose = p->>'proposito',
        direction = p->>'direcionamento', updated_at = now(), updated_by = v_acc where id = p_id;
    end if;

  elsif p_entidade = 'ciclo' then
    if p_id is null then
      insert into app.sp_cycles (id, church_id, plan_id, title, starts_on, ends_on, guidance, created_by, updated_by)
      values (v_id, p_church_id, v_plan_id, t, (p->>'inicio')::date, (p->>'fim')::date, p->>'orientacoes', v_acc, v_acc);
    else
      update app.sp_cycles set title = t, starts_on = (p->>'inicio')::date, ends_on = (p->>'fim')::date, guidance = p->>'orientacoes',
        updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id and status = 'active';
      if not found then perform app.raise_domain_error('CYCLE_CLOSED', 'Ciclo encerrado nao pode ser alterado'); end if;
    end if;

  elsif p_entidade = 'material' then
    if p_id is null then
      insert into app.sp_materials (id, church_id, cycle_id, title, url, body, required, created_by, updated_by)
      values (v_id, p_church_id, v_ciclo, t, nullif(p->>'url', ''), p->>'texto', coalesce((p->>'obrigatorio')::boolean, false), v_acc, v_acc);
    else
      update app.sp_materials set title = t, url = nullif(p->>'url', ''), body = p->>'texto', required = coalesce((p->>'obrigatorio')::boolean, false),
        updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id;
    end if;

  elsif p_entidade = 'objetivo' then
    v_ciclo := nullif(p->>'cicloId', '')::uuid;
    if v_ciclo is not null and not exists (select 1 from app.sp_cycles where id = v_ciclo and plan_id = v_plan_id) then
      perform app.raise_domain_error('CYCLE_INVALID', 'Ciclo de outro planejamento'); end if;
    if p_id is null then
      insert into app.sp_objectives (id, church_id, plan_id, cycle_id, title, description, created_by, updated_by)
      values (v_id, p_church_id, v_plan_id, v_ciclo, t, p->>'descricao', v_acc, v_acc);
    else
      update app.sp_objectives set cycle_id = v_ciclo, title = t, description = p->>'descricao', updated_at = now(), updated_by = v_acc
       where id = p_id and church_id = p_church_id;
    end if;

  elsif p_entidade = 'meta' then
    if coalesce(p->>'areaTipo', 'church') <> 'church' and not coalesce(private.v39_sp_area_ok(p_church_id, p->>'areaTipo', (p->>'areaId')::uuid), false) then
      perform app.raise_domain_error('AREA_INVALID', 'Area nao pertence a esta igreja'); end if;
    select * into g from app.sp_goals where id = p_id and church_id = p_church_id;
    -- meta publicada não muda em silêncio
    if g.id is not null and v_plan.status = 'published' and (g.target is distinct from (p->>'meta')::numeric
        or g.baseline is distinct from nullif(p->>'linhaBase', '')::numeric or g.source is distinct from coalesce(p->>'fonte', 'manual')
        or g.period is distinct from coalesce(p->>'periodo', 'annual'))
       and nullif(btrim(p->>'motivoAlteracao'), '') is null then
      perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo para alterar uma meta ja publicada');
    end if;
    if p_id is null then
      insert into app.sp_goals (id, church_id, objective_id, name, period, source, area_type, area_id, unit, baseline, target, formula, created_by, updated_by)
      values (v_id, p_church_id, v_obj, t, coalesce(p->>'periodo', 'annual'), coalesce(p->>'fonte', 'manual'), coalesce(p->>'areaTipo', 'church'),
        case when coalesce(p->>'areaTipo', 'church') <> 'church' then (p->>'areaId')::uuid end, p->>'unidade', nullif(p->>'linhaBase', '')::numeric,
        (p->>'meta')::numeric, p->>'formula', v_acc, v_acc);
    else
      update app.sp_goals set name = t, period = coalesce(p->>'periodo', 'annual'), source = coalesce(p->>'fonte', 'manual'),
        area_type = coalesce(p->>'areaTipo', 'church'), area_id = case when coalesce(p->>'areaTipo', 'church') <> 'church' then (p->>'areaId')::uuid end,
        unit = p->>'unidade', baseline = nullif(p->>'linhaBase', '')::numeric, target = (p->>'meta')::numeric, formula = p->>'formula',
        updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id;
    end if;

  elsif p_entidade = 'estrategia' then
    if p_id is null then
      insert into app.sp_strategies (id, church_id, objective_id, title, description, created_by, updated_by)
      values (v_id, p_church_id, v_obj, t, p->>'descricao', v_acc, v_acc);
    else
      update app.sp_strategies set title = t, description = p->>'descricao', updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id;
    end if;
    perform private.v39_sp_set_areas(p_church_id, 'strategy', v_id, v_areas);

  elsif p_entidade = 'acao' then
    select * into a from app.sp_actions where id = p_id and church_id = p_church_id;
    if not v_ger then
      if p_id is not null and not private.v39_sp_leads(p_church_id, 'action', p_id) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Acao de outra area'); end if;
      if jsonb_array_length(v_areas) = 0 or exists (select 1 from jsonb_array_elements(v_areas) x where not exists (
            select 1 from private.v39_sp_my_areas(p_church_id) m where m.leader and m.area_type = x->>'tipo' and m.area_id = nullif(x->>'id', '')::uuid
              and private.v39_sp_covers(v_est, m.area_type, m.area_id))) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Escolha uma area sua que faca parte desta estrategia'); end if;
    end if;
    v_resp := nullif(p->>'responsavelId', '')::uuid;
    if v_resp is null then perform app.raise_domain_error('RESPONSIBLE_REQUIRED', 'Informe o responsavel'); end if;
    perform private.v39_sp_ids(p_church_id, jsonb_build_array(v_resp));
    if exists (select 1 from jsonb_array_elements_text(coalesce(p->'dependeDe', '[]'::jsonb)) x
                where x::uuid = v_id or not exists (select 1 from app.sp_actions d where d.id = x::uuid and d.church_id = p_church_id)) then
      perform app.raise_domain_error('DEPENDENCY_INVALID', 'Dependencia invalida'); end if;
    if exists (with recursive cadeia(id) as (
          select x::uuid from jsonb_array_elements_text(coalesce(p->'dependeDe', '[]'::jsonb)) x
          union select unnest(d.depends_on) from app.sp_actions d join cadeia c on c.id = d.id)
        select 1 from cadeia where id = v_id) then
      perform app.raise_domain_error('DEPENDENCY_CYCLE', 'Uma acao nao pode depender de outra que ja depende dela'); end if;
    if p_id is null then
      insert into app.sp_actions (id, church_id, strategy_id, title, description, responsible_person_id, participant_ids, priority, due_date,
        depends_on, expected_result, created_by, updated_by)
      values (v_id, p_church_id, v_est, t, p->>'descricao', v_resp, private.v39_sp_people(p_church_id, p->'participantes', nullif(p->>'grupoId', '')::uuid), coalesce(p->>'prioridade', 'normal'),
        nullif(p->>'prazo', '')::date, array(select x::uuid from jsonb_array_elements_text(coalesce(p->'dependeDe', '[]'::jsonb)) x),
        p->>'esperado', v_acc, v_acc);
    else
      update app.sp_actions set title = t, description = p->>'descricao', responsible_person_id = v_resp,
        participant_ids = private.v39_sp_people(p_church_id, p->'participantes', nullif(p->>'grupoId', '')::uuid), priority = coalesce(p->>'prioridade', 'normal'),
        due_date = nullif(p->>'prazo', '')::date, depends_on = array(select x::uuid from jsonb_array_elements_text(coalesce(p->'dependeDe', '[]'::jsonb)) x),
        expected_result = p->>'esperado', updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id;
    end if;
    perform private.v39_sp_set_areas(p_church_id, 'action', v_id, v_areas);

  else   -- compromisso
    if nullif(p->>'localId', '') is not null and not exists (select 1 from app.church_locations where id = (p->>'localId')::uuid and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('LOCATION_INVALID', 'Local nao encontrado ou inativo'); end if;
    select * into e from app.sp_events where id = p_id and church_id = p_church_id;
    v_est := nullif(p->>'estrategiaId', '')::uuid; v_acao := nullif(p->>'acaoId', '')::uuid; v_ciclo := nullif(p->>'cicloId', '')::uuid;
    if v_acao is not null then select strategy_id into v_est from app.sp_actions where id = v_acao and church_id = p_church_id;
      if v_est is null then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if; end if;
    if v_est is not null and not exists (select 1 from app.sp_strategies s join app.sp_objectives o on o.id = s.objective_id
          where s.id = v_est and o.plan_id = v_plan_id) then perform app.raise_domain_error('STRATEGY_INVALID', 'Estrategia de outro planejamento'); end if;
    if v_ciclo is not null and not exists (select 1 from app.sp_cycles where id = v_ciclo and plan_id = v_plan_id) then
      perform app.raise_domain_error('CYCLE_INVALID', 'Ciclo de outro planejamento'); end if;
    if not v_ger then
      -- líder: compromisso próprio, ligado a estratégia, só nas suas áreas e nunca para a igreja toda
      if (p_id is not null and e.created_by is distinct from v_acc) or v_est is null or coalesce((p->>'veIgreja')::boolean, false)
         or jsonb_array_length(v_areas) = 0 or exists (select 1 from jsonb_array_elements(v_areas) x where not exists (
            select 1 from private.v39_sp_my_areas(p_church_id) m where m.leader and m.area_type = x->>'tipo' and m.area_id = nullif(x->>'id', '')::uuid
              and private.v39_sp_covers(v_est, m.area_type, m.area_id))) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Lider cria compromisso de estrategia, so nas suas areas');
      end if;
    end if;
    if p_id is null then
      insert into app.sp_events (id, church_id, plan_id, cycle_id, strategy_id, action_id, title, date_mode, day, created_by, updated_by)
      values (v_id, p_church_id, v_plan_id, v_ciclo, v_est, v_acao, t, 'absolute', coalesce(nullif(p->>'data', '')::date, v_plan.starts_on), v_acc, v_acc);
    end if;
    update app.sp_events set cycle_id = v_ciclo, strategy_id = v_est, action_id = v_acao, kind = coalesce(p->>'tipo', 'event'), title = t,
      notes = p->>'obs', minutes = p->>'ata', location_text = p->>'local', location_id = nullif(p->>'localId', '')::uuid,
      reminder_minutes = (select array_agg(x::integer) from jsonb_array_elements_text(coalesce(p->'lembretes', '[]'::jsonb)) x), date_mode = coalesce(p->>'modoData', 'absolute'),
      day = case when coalesce(p->>'modoData', 'absolute') = 'absolute' then nullif(p->>'data', '')::date end,
      offset_days = case when p->>'modoData' = 'relative' then (p->>'dias')::integer end,
      starts_time = nullif(p->>'inicio', '')::time, ends_time = nullif(p->>'fim', '')::time, participation = coalesce(p->>'participacao', 'info'),
      vis_church = coalesce((p->>'veIgreja')::boolean, false), vis_areas = coalesce((p->>'veAreas')::boolean, false),
      vis_leaders = coalesce((p->>'veLideres')::boolean, false), person_ids = private.v39_sp_people(p_church_id, p->'pessoas', nullif(p->>'grupoId', '')::uuid),
      updated_at = now(), updated_by = v_acc where id = v_id and church_id = p_church_id;
    perform private.v39_sp_set_areas(p_church_id, 'event', v_id, v_areas);
  end if;
  return v_id;
end $f$;

/* situação: nada é apagado; cancelar, bloquear e reabrir pedem motivo */
create function app.v39_sp_status(p_church_id uuid, p_entidade text, p_id uuid, p_status text, p_motivo text default null, p_resultado text default null)
returns void language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_ger boolean; v_acc uuid := app.current_user_account_id(); v_me uuid; a app.sp_actions; v_tab text; v_motivo text := nullif(btrim(p_motivo), '');
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id); v_me := private.v39_sp_person();
  if p_status in ('cancelled','blocked') and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  perform set_config('app.sp_reason', coalesce(v_motivo, ''), true);
  if p_entidade = 'acao' then
    select * into a from app.sp_actions where id = p_id and church_id = p_church_id;
    if a.id is null then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if;
    if not (v_ger or private.v39_sp_leads(p_church_id, 'action', p_id)
        or (p_status <> 'cancelled' and coalesce(a.responsible_person_id = v_me or v_me = any (a.participant_ids), false))) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao nesta acao'); end if;
    if exists (select 1 from app.sp_strategies s join app.sp_objectives o on o.id = s.objective_id join app.sp_plans p on p.id = o.plan_id
          where s.id = a.strategy_id and p.status in ('closed','cancelled')) then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado'); end if;
    if p_status = 'done' and exists (select 1 from app.sp_actions d where d.id = any (a.depends_on) and d.status not in ('done','cancelled')) then
      perform app.raise_domain_error('DEPENDENCY_PENDING', 'Conclua antes as acoes das quais esta depende'); end if;
    update app.sp_actions set status = p_status, status_reason = v_motivo, actual_result = coalesce(nullif(btrim(p_resultado), ''), actual_result),
      done_at = case when p_status = 'done' then now() end, updated_at = now(), updated_by = v_acc where id = p_id;
    return;
  end if;
  if p_entidade = 'compromisso' then
    if p_status not in ('planned','cancelled') then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
    update app.sp_events set status = p_status, status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where id = p_id and church_id = p_church_id and (v_ger or created_by = v_acc);
    if not found then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste compromisso'); end if;
    return;
  end if;
  if not v_ger then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  v_tab := case p_entidade when 'plano' then 'sp_plans' when 'ciclo' then 'sp_cycles' when 'material' then 'sp_materials'
    when 'objetivo' then 'sp_objectives' when 'meta' then 'sp_goals' when 'estrategia' then 'sp_strategies' end;
  -- publicar e encerrar têm função própria: aqui só cancelar
  if v_tab is null or p_status <> 'cancelled' then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
  execute format('update app.%I set status = $1, status_reason = $2, updated_at = now(), updated_by = $3 where id = $4 and church_id = $5 and status <> ''closed''', v_tab)
    using p_status, v_motivo, v_acc, p_id, p_church_id;
  if not found then perform app.raise_domain_error('NOT_FOUND', 'Item nao encontrado ou encerrado'); end if;
end $f$;

create function app.v39_sp_read_material(p_church_id uuid, p_material_id uuid) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not exists (select 1 from app.sp_materials m join app.sp_cycles c on c.id = m.cycle_id join app.sp_plans p on p.id = c.plan_id
        where m.id = p_material_id and m.church_id = p_church_id and p.status in ('published','closed'))
     or not (app.v39_sp_access(p_church_id)->>'usa')::boolean then perform app.raise_domain_error('NOT_FOUND', 'Material nao encontrado'); end if;
  insert into app.sp_material_reads (material_id, user_account_id) values (p_material_id, app.current_user_account_id()) on conflict do nothing;
end $f$;

create function app.v39_sp_goal_value(p_church_id uuid, p_goal_id uuid, p_data date, p_valor numeric, p_nota text default null) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  if not exists (select 1 from app.sp_goals g join app.sp_objectives o on o.id = g.objective_id join app.sp_plans p on p.id = o.plan_id
        where g.id = p_goal_id and g.church_id = p_church_id and g.source = 'manual' and g.status = 'active' and p.status in ('draft','published')) then
    perform app.raise_domain_error('GOAL_INVALID', 'Lancamento manual so em meta manual de plano aberto'); end if;
  insert into app.sp_goal_values (church_id, goal_id, period_ref, value, note, recorded_by)
  values (p_church_id, p_goal_id, p_data, p_valor, p_nota, app.current_user_account_id());
end $f$;

create function app.v39_sp_report(p_church_id uuid, p_action_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare a app.sp_actions; v_me uuid; v_id uuid;
begin
  perform private.v39_sp_gate(p_church_id);
  v_me := private.v39_sp_person();
  select * into a from app.sp_actions where id = p_action_id and church_id = p_church_id and status <> 'cancelled';
  if a.id is null or not (private.v39_sp_manage(p_church_id) or coalesce(a.responsible_person_id = v_me or v_me = any (a.participant_ids), false)
       or private.v39_sp_leads(p_church_id, 'action', a.id)) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao nesta acao'); end if;
  if nullif(btrim(coalesce(p->>'resultados', '') || coalesce(p->>'dificuldades', '') || coalesce(p->>'evidencia', '')), '') is null
     and nullif(p->>'progresso', '') is null then perform app.raise_domain_error('REPORT_EMPTY', 'Descreva o andamento'); end if;
  insert into app.sp_reports (church_id, action_id, progress, results, difficulties, evidence, created_by)
  values (p_church_id, a.id, nullif(p->>'progresso', '')::integer, p->>'resultados', p->>'dificuldades', p->>'evidencia', app.current_user_account_id())
  returning id into v_id;
  return v_id;
end $f$;

create function app.v39_sp_review(p_church_id uuid, p_report_id uuid, p_decisao text, p_nota text default null) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r app.sp_reports;
begin
  perform private.v39_sp_gate(p_church_id);
  select * into r from app.sp_reports where id = p_report_id and church_id = p_church_id and status = 'submitted';
  if r.id is null then perform app.raise_domain_error('NOT_FOUND', 'Devolutiva nao encontrada ou ja avaliada'); end if;
  if r.created_by = app.current_user_account_id() or not (private.v39_sp_manage(p_church_id) or exists (
       select 1 from app.sp_areas x join app.growth_groups g on x.area_type = 'gc' and g.id = x.area_id
         join private.v39_sp_my_areas(p_church_id) m on m.area_type = 'sector' and m.area_id = g.sector_id and m.leader
        where x.owner_type = 'action' and x.owner_id = r.action_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Voce nao avalia esta devolutiva'); end if;
  if p_decisao not in ('approved','adjust') then perform app.raise_domain_error('STATUS_INVALID', 'Decisao invalida'); end if;
  if p_decisao = 'adjust' and nullif(btrim(p_nota), '') is null then perform app.raise_domain_error('REASON_REQUIRED', 'Diga o que ajustar'); end if;
  update app.sp_reports set status = p_decisao, review_note = p_nota, reviewed_at = now(), reviewed_by = app.current_user_account_id() where id = r.id;
end $f$;

-- ───────── publicação ─────────
create function app.v39_sp_preview(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  return (
    with ac as (select a.* from app.sp_actions a join app.sp_strategies s on s.id = a.strategy_id join app.sp_objectives o on o.id = s.objective_id
                 where o.plan_id = p_plan_id and a.status <> 'cancelled' and s.status = 'active' and o.status = 'active'),
    ev as (select e, e.id, e.title, e.location_id loc, private.v39_sp_event_day(e) d, e.starts_time i, coalesce(e.ends_time, e.starts_time + interval '1 hour') f
             from app.sp_events e where e.plan_id = p_plan_id and e.status = 'planned'),
    ar as (select distinct x.area_type, x.area_id from app.sp_areas x where
             (x.owner_type = 'strategy' and x.owner_id in (select s.id from app.sp_strategies s join app.sp_objectives o on o.id = s.objective_id where o.plan_id = p_plan_id and s.status = 'active'))
          or (x.owner_type = 'action' and x.owner_id in (select id from ac))
          or (x.owner_type = 'event' and x.owner_id in (select id from ev))),
    conf as (
      select ev.title compromisso, ev.d data, ce.name com from ev
        join app.church_events ce on ce.church_id = p_church_id and ce.status <> 'cancelled' and (ce.starts_at at time zone 'America/Sao_Paulo')::date = ev.d
         and (ce.ministry_id is null or exists (select 1 from app.sp_areas x where x.owner_type = 'event' and x.owner_id = ev.id and x.area_id = ce.ministry_id))
       where ev.i is null or ((ce.starts_at at time zone 'America/Sao_Paulo')::time < ev.f
         and coalesce((ce.ends_at at time zone 'America/Sao_Paulo')::time, (ce.starts_at at time zone 'America/Sao_Paulo')::time + interval '1 hour') > ev.i)
      union all
      select ev.title, ev.d, 'Encontro de GC: ' || g.name from ev
        join app.sp_areas x on x.owner_type = 'event' and x.owner_id = ev.id and x.area_type = 'gc'
        join app.growth_group_meetings m on m.growth_group_id = x.area_id and m.meeting_date = ev.d and m.status <> 'cancelled'
        join app.growth_groups g on g.id = m.growth_group_id
       where ev.i is null or m.starts_at is null or (m.starts_at < ev.f and coalesce(m.ends_at, m.starts_at + interval '1 hour') > ev.i)
      union all
      select ev.title, ev.d, 'Local ocupado: ' || r.nome from ev
        cross join lateral private.v39_cal_reservas(p_church_id, ev.loc,
          (ev.d + coalesce(ev.i, time '00:00')) at time zone private.v39_cal_tz(p_church_id),
          (ev.d + coalesce(ev.f, time '23:59')) at time zone private.v39_cal_tz(p_church_id), null) r
       where ev.loc is not null
      union all
      select ev.title, ev.d, 'Mesmo local no planejamento: ' || o.title from ev join ev o on o.loc = ev.loc and o.d = ev.d and o.id > ev.id
       where coalesce(ev.i, time '00:00') < coalesce(o.f, time '23:59') and coalesce(o.i, time '00:00') < coalesce(ev.f, time '23:59'))
    select jsonb_build_object(
      'areas', (select count(*) from ar),
      'participantes', (select count(distinct p) from (select responsible_person_id p from ac union all select unnest(participant_ids) from ac
                          union all select unnest((e).person_ids) from ev) x where p is not null),
      'compromissos', (select count(*) from ev),
      'entregas', (select count(*) from ac),
      'semResponsavel', (select count(*) from ac where responsible_person_id is null),
      'restritos', (select count(*) from ev where not ((e).vis_church or (e).vis_areas or (e).vis_leaders) and cardinality((e).person_ids) = 0),
      'conflitos', coalesce((select jsonb_agg(jsonb_build_object('compromisso', compromisso, 'data', data, 'com', com) order by data) from conf), '[]'::jsonb)));
end $f$;

create function private.v39_sp_avisar(p_church_id uuid, p_ref uuid, p_kind text, p_person uuid, p_titulo text, p_texto text, p_src text default 'sp_action')
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if p_person is null then return 0; end if;
  insert into app.sp_notified (ref_id, kind) values (p_ref, p_kind || ':' || p_person) on conflict do nothing;
  if not found then return 0; end if;
  -- sempre 'normal': prioridade alta dispara WhatsApp e e-mail
  return private.v39_notify(p_church_id, p_person, 'planning', p_titulo, p_texto, p_src, p_ref, '{}'::jsonb, 'normal');
end $f$;

/* publicar duas vezes não duplica nada: os calendários leem a mesma linha e cada aviso sai uma vez */
create function app.v39_sp_publish(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare p app.sp_plans; r record; v_n integer := 0;
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  select * into p from app.sp_plans where id = p_plan_id and church_id = p_church_id for update;
  if p.id is null or p.status not in ('draft','published') then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento nao pode ser publicado'); end if;
  if p.status = 'draft' then
    update app.sp_plans set status = 'published', published_at = now(), updated_at = now(), updated_by = app.current_user_account_id() where id = p.id;
  end if;
  for r in select a.id, a.title, a.responsible_person_id from app.sp_actions a join app.sp_strategies s on s.id = a.strategy_id
      join app.sp_objectives o on o.id = s.objective_id where o.plan_id = p.id and a.status not in ('done','cancelled') loop
    v_n := v_n + private.v39_sp_avisar(p_church_id, r.id, 'publicado', r.responsible_person_id, 'Planejamento: nova responsabilidade', r.title);
  end loop;
  return jsonb_build_object('situacao', 'published', 'avisos', v_n);
end $f$;

-- ───────── painel e encerramento ─────────
create function private.v39_sp_panel_json(p_church_id uuid, p_plan_id uuid, p_cycle_id uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ob as (select * from app.sp_objectives where church_id = p_church_id and plan_id = p_plan_id and status = 'active'
                and (p_cycle_id is null or cycle_id = p_cycle_id)),
  ac as (select a.*, a.status not in ('done','cancelled') and a.due_date < (now() at time zone 'America/Sao_Paulo')::date atrasada
           from app.sp_actions a join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active' join ob on ob.id = s.objective_id
          where a.status <> 'cancelled')
  select jsonb_build_object(
    'metas', coalesce((select jsonb_agg(private.v39_sp_goal_json(g) || jsonb_build_object('objetivo', ob.title) order by ob.created_at, g.created_at)
              from app.sp_goals g join ob on ob.id = g.objective_id where g.status = 'active'), '[]'::jsonb),
    'acoes', (select jsonb_build_object('total', count(*), 'concluidas', count(*) filter (where status = 'done'),
              'emAndamento', count(*) filter (where status = 'in_progress'), 'bloqueadas', count(*) filter (where status = 'blocked'),
              'atrasadas', count(*) filter (where atrasada)) from ac),
    'porArea', coalesce((select jsonb_agg(to_jsonb(y) order by y.nome) from (
        select x.area_type tipo, x.area_id id, coalesce(
            (select name from app.ministries m where m.id = x.area_id), (select name from app.growth_groups g where g.id = x.area_id),
            (select name from app.growth_group_sectors s where s.id = x.area_id), 'Toda a igreja') nome,
          count(*) total, count(*) filter (where ac.status = 'done') concluidas, count(*) filter (where ac.atrasada) atrasadas,
          case when x.area_type = 'gc' then private.v39_sp_indicator(p_church_id, 'gc_participation', current_date, current_date, 'gc', x.area_id) end participantes
        from app.sp_areas x join ac on x.owner_type = 'action' and x.owner_id = ac.id group by x.area_type, x.area_id) y), '[]'::jsonb),
    'pendencias', coalesce((select jsonb_agg(jsonb_build_object('acaoId', ac.id, 'titulo', ac.title, 'prazo', ac.due_date,
              'responsavel', private.v39_sp_nome(ac.responsible_person_id), 'tipo', case when ac.atrasada then 'atrasada' when ac.status = 'blocked' then 'bloqueada' else 'devolutiva' end) order by ac.due_date nulls last)
            from ac where ac.atrasada or ac.status = 'blocked' or exists (select 1 from app.sp_reports r where r.action_id = ac.id and r.status = 'submitted')), '[]'::jsonb))
$f$;

create function app.v39_sp_panel(p_church_id uuid, p_plan_id uuid, p_cycle_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_full(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id
        and (private.v39_sp_manage(p_church_id) or status in ('published','closed'))) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Painel restrito a quem ve o planejamento'); end if;
  return coalesce(
    case when p_cycle_id is null
      then (select closing_snapshot || jsonb_build_object('retratoDe', closed_at) from app.sp_plans where id = p_plan_id and status = 'closed')
      else (select closing_snapshot || jsonb_build_object('retratoDe', closed_at) from app.sp_cycles where id = p_cycle_id and plan_id = p_plan_id and status = 'closed') end,
    private.v39_sp_panel_json(p_church_id, p_plan_id, p_cycle_id));
end $f$;

create function app.v39_sp_close(p_church_id uuid, p_entidade text, p_id uuid, p_resumo text, p_aprendizados text default null) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_plan uuid;
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  if nullif(btrim(p_resumo), '') is null then perform app.raise_domain_error('REASON_REQUIRED', 'Escreva o resumo do encerramento'); end if;
  if p_entidade = 'ciclo' then
    select c.plan_id into v_plan from app.sp_cycles c join app.sp_plans p on p.id = c.plan_id
     where c.id = p_id and c.church_id = p_church_id and c.status = 'active' and p.status = 'published';
    if v_plan is null then perform app.raise_domain_error('NOT_FOUND', 'Ciclo nao esta aberto'); end if;
    update app.sp_cycles set status = 'closed', closed_at = now(), closing_summary = p_resumo, lessons = p_aprendizados,
      closing_snapshot = private.v39_sp_panel_json(p_church_id, v_plan, p_id), updated_at = now(), updated_by = app.current_user_account_id() where id = p_id;
  elsif p_entidade = 'plano' then
    update app.sp_plans set status = 'closed', closed_at = now(), closing_summary = p_resumo, lessons = p_aprendizados,
      closing_snapshot = private.v39_sp_panel_json(p_church_id, id, null), updated_at = now(), updated_by = app.current_user_account_id()
     where id = p_id and church_id = p_church_id and status = 'published';
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Planejamento nao esta publicado'); end if;
  else perform app.raise_domain_error('ENTITY_INVALID', 'Tipo invalido'); end if;
end $f$;

-- ───────── lembretes: véspera, atraso e escalonamento (7 dias) pelo sino ─────────
create function private.v39_sp_lembretes() returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r record; m record; v_n integer := 0; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_hora int := extract(hour from now() at time zone 'America/Sao_Paulo');
begin
  if not pg_try_advisory_xact_lock(hashtextextended('v39_sp_lembretes', 0)) then return 0; end if;
  -- compromissos: criador, pessoas escolhidas e liderança das áreas que o veem
  for r in select e.id, e.church_id, e.title, e.created_by, e.person_ids, e.vis_areas, e.vis_leaders, x.base, rm.min
      from app.sp_events e join app.sp_plans p on p.id = e.plan_id and p.status = 'published'
      cross join lateral (select (private.v39_sp_event_day(e) + coalesce(e.starts_time, time '09:00')) at time zone private.v39_cal_tz(e.church_id) base) x
      cross join lateral unnest(e.reminder_minutes) rm(min)
     where e.status = 'planned' and x.base - make_interval(mins => rm.min) <= now() and x.base - make_interval(mins => rm.min) > now() - interval '1 hour' loop
    for m in
      select person_id pid from app.user_accounts where id = r.created_by
      union select unnest(r.person_ids)
      union select l.pid from app.sp_areas a cross join lateral (
          select gm.person_id pid from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
           where g.church_id = a.church_id and gm.status = 'active' and gm.role_type = 'leader'
             and ((a.area_type = 'gc' and g.id = a.area_id) or (a.area_type = 'sector' and g.sector_id = a.area_id))
          union all select unnest(array[mi.leader_person_id, mi.assistant_person_id]) from app.ministries mi where a.area_type = 'ministry' and mi.id = a.area_id) l
       where a.owner_type = 'event' and a.owner_id = r.id and (r.vis_areas or r.vis_leaders)
    loop
      v_n := v_n + private.v39_sp_avisar(r.church_id, r.id, 'lembrete:' || extract(epoch from r.base)::bigint || ':' || r.min, m.pid,
        'Planejamento: ' || to_char(r.base at time zone private.v39_cal_tz(r.church_id), 'DD/MM HH24:MI'), r.title, 'sp_event');
    end loop;
  end loop;
  if v_hora < 8 or v_hora >= 20 then return v_n; end if;   -- prazos de ação só de dia
  for r in select a.id, a.church_id, a.title, a.due_date, a.responsible_person_id, p.created_by
      from app.sp_actions a join app.sp_strategies s on s.id = a.strategy_id join app.sp_objectives o on o.id = s.objective_id
      join app.sp_plans p on p.id = o.plan_id and p.status = 'published'
     where a.status not in ('done','cancelled') and a.due_date <= v_hoje + 1 loop
    if r.due_date >= v_hoje then
      v_n := v_n + private.v39_sp_avisar(r.church_id, r.id, 'vence:' || r.due_date, r.responsible_person_id, 'Planejamento: prazo chegando', r.title);
    else
      v_n := v_n + private.v39_sp_avisar(r.church_id, r.id, 'atraso:' || r.due_date, r.responsible_person_id, 'Planejamento: ação atrasada', r.title);
      if r.due_date <= v_hoje - 7 then
        for m in select person_id from app.user_accounts where id = r.created_by loop
          v_n := v_n + private.v39_sp_avisar(r.church_id, r.id, 'escala:' || r.due_date, m.person_id, 'Planejamento: atraso de mais de 7 dias', r.title);
        end loop;
      end if;
    end if;
  end loop;
  return v_n;
end $f$;

-- ───────── grants: só as app.v39_sp_* para usuário logado ─────────
do $g$ declare r record; begin
  for r in select n.nspname, p.oid::regprocedure f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'app' and p.proname like 'v39\_sp\_%') or (n.nspname = 'private' and p.proname like 'v39\_sp\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', r.f);
    if r.nspname = 'app' then execute format('grant execute on function %s to authenticated', r.f); end if;
  end loop;
end $g$;

select cron.schedule('v39_sp_lembretes', '*/10 * * * *', 'select private.v39_sp_lembretes()');
do $t$
declare
  c uuid; ch2 uuid; um uuid; ul uuid; uv uuid; pm uuid; pl uuid; pv uuid; gc uuid; gc2 uuid;
  pln uuid; cic uuid; obj uuid; met uuid; est uuid; ac1 uuid; ac2 uuid; acl uuid; ev1 uuid; evr uuid; mat uuid; rep uuid;
  j jsonb; n int; ok text := '';
begin
  -- contas reais (só ids): líder de GC sem perfil pastor/master, master da mesma igreja e um voluntário sem liderança
  select cua.church_id, ua.auth_user_id, ua.person_id, gm.growth_group_id into c, ul, pl, gc
    from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.status = 'active'
    join app.user_accounts ua on ua.person_id = gm.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = g.church_id and cua.status = 'active'
   where gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null
     and not exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                      where a.church_user_access_id = cua.id and p.code in ('master','pastor','supervisor'))
     and exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                  join app.church_user_access x on x.id = a.church_user_access_id and x.church_id = cua.church_id and x.status = 'active'
                  where p.code = 'master') limit 1;
  select ua.auth_user_id, ua.person_id into um, pm from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments a on a.church_user_access_id = cua.id join app.access_profiles p on p.id = a.profile_id and p.code = 'master'
   where cua.church_id = c and cua.status = 'active' limit 1;
  select ua.auth_user_id, ua.person_id into uv, pv from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
   where cua.church_id = c and cua.status = 'active' and ua.person_id is not null
     and not exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                      where a.church_user_access_id = cua.id and p.code in ('master','pastor','supervisor','leader'))
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = ua.person_id and m.status = 'active' and m.role_type <> 'participant')
     and not exists (select 1 from app.ministries m where ua.person_id in (m.leader_person_id, m.assistant_person_id))
     and not exists (select 1 from app.ministry_memberships m where m.person_id = ua.person_id and m.status = 'active' and m.membership_type <> 'volunteer')
     and not exists (select 1 from app.growth_group_sectors s where s.pastor_person_id = ua.person_id)
     and not exists (select 1 from app.growth_group_sector_supervisors s where s.person_id = ua.person_id and s.ended_at is null) limit 1;
  select id into gc2 from app.growth_groups g where g.church_id = c and g.status = 'active' and g.id <> gc
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id and m.person_id in (pl, pv) and m.status = 'active') limit 1;
  select id into ch2 from app.churches where id <> c limit 1;
  if um is null or ul is null or uv is null or gc is null then raise exception 'PLAN_1: sem usuarios de teste (um=% ul=% uv=%)', um is not null, ul is not null, uv is not null; end if;

  -- como master
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  pln := app.v39_sp_save(c, 'plano', null, jsonb_build_object('titulo','TESTE plano','inicio',current_date - 40,'fim',current_date + 200,'proposito','p'));
  cic := app.v39_sp_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 60));
  mat := app.v39_sp_save(c, 'material', null, jsonb_build_object('cicloId',cic,'titulo','TESTE material','obrigatorio',true,'url','https://exemplo.test'));
  obj := app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'cicloId',cic,'titulo','TESTE objetivo'));
  met := app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','Participacao em GC','fonte','gc_participation','meta',500,'linhaBase',0));
  foreach j in array array['"active_members"','"net_growth"','"unique_visitors"','"culto_attendance"','"gc_attendance"','"leaders_formed"','"manual"']::jsonb[] loop
    perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','m','fonte',j#>>'{}','meta',10,'periodo','monthly'));
  end loop;
  est := app.v39_sp_save(c, 'estrategia', null, jsonb_build_object('objetivoId',obj,'titulo','TESTE estrategia','areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  ac1 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','A1','responsavelId',pl,'prazo',current_date - 9,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  ac2 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','A2','responsavelId',pm,'prazo',current_date + 1,'dependeDe',jsonb_build_array(ac1)));
  ev1 := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'cicloId',cic,'titulo','TESTE reuniao','tipo','meeting','modoData','relative','dias',15,'inicio','19:00','veLideres',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  evr := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'titulo','TESTE restrito','data',current_date + 5));
  j := app.v39_sp_preview(c, pln);
  if (j->>'compromissos')::int <> 2 or (j->>'entregas')::int <> 2 or (j->>'restritos')::int <> 1 then raise exception 'T1 previa: %', j; end if;
  ok := ok || ' T1';

  -- rascunho invisível ao líder
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  if jsonb_array_length(app.v39_sp_calendar(c, current_date - 30, current_date + 90)) <> 0 or jsonb_array_length(app.v39_sp_plans(c)) <> 0 then raise exception 'T2 rascunho vazou'; end if;
  ok := ok || ' T2';

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  j := app.v39_sp_publish(c, pln);
  if (app.v39_sp_publish(c, pln)->>'avisos')::int <> 0 then raise exception 'T3 publicacao nao idempotente'; end if;
  ok := ok || ' T3(avisos=' || (j->>'avisos') || ')';
  begin perform app.v39_sp_save(c, 'meta', met, jsonb_build_object('titulo','Participacao em GC','fonte','gc_participation','meta',600,'linhaBase',0)); raise exception 'T4 meta mudou sem motivo';
  exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
  perform app.v39_sp_save(c, 'meta', met, jsonb_build_object('titulo','Participacao em GC','fonte','gc_participation','meta',600,'linhaBase',0,'motivoAlteracao','revisao'));
  ok := ok || ' T4';

  -- líder: vê só o que é dele, cria dentro da sua área, não mexe em meta
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  j := app.v39_sp_calendar(c, current_date - 30, current_date + 90);
  if not exists (select 1 from jsonb_array_elements(j) x where x->>'id' = ev1::text) or exists (select 1 from jsonb_array_elements(j) x where x->>'id' = evr::text) then raise exception 'T5 visibilidade lider: %', j; end if;
  ok := ok || ' T5';
  j := app.v39_sp_plan(c, pln);
  if (j->>'gerencia')::boolean then raise exception 'T6 lider gerencia'; end if;
  acl := app.v39_sp_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','do lider','responsavelId',pl,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_save(c, 'meta', met, '{"titulo":"x","meta":1}'); raise exception 'T6 lider alterou meta';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  if gc2 is not null then
    begin perform app.v39_sp_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','fora','responsavelId',pl,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc2)))); raise exception 'T6 lider criou em outro GC';
    exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  end if;
  begin perform app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','igreja','data',current_date,'veIgreja',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc)))); raise exception 'T6 lider publicou para a igreja';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  perform app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','do lider','data',current_date + 3,'veAreas',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_panel(c, pln); raise exception 'T6 lider viu o painel';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  ok := ok || ' T6';
  perform app.v39_sp_read_material(c, mat);
  begin perform app.v39_sp_status(c, 'acao', ac1, 'cancelled'); raise exception 'T7 cancelou sem motivo';
  exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
  rep := app.v39_sp_report(c, ac1, '{"progresso":"50","resultados":"andando"}');
  begin perform app.v39_sp_review(c, rep, 'approved'); raise exception 'T7 aprovou a propria';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  ok := ok || ' T7';

  -- voluntário sem vínculo de liderança: nada restrito, nada de líderes, nada de escrita
  perform set_config('request.jwt.claims', json_build_object('sub', uv, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uv::text, true);
  j := app.v39_sp_calendar(c, current_date - 30, current_date + 90);
  if exists (select 1 from jsonb_array_elements(j) x where x->>'id' in (evr::text, ev1::text)) then raise exception 'T8 voluntario ve restrito: %', j; end if;
  begin perform app.v39_sp_save(c, 'plano', null, '{"titulo":"x","inicio":"2027-01-01","fim":"2027-12-31"}'); raise exception 'T8 voluntario criou plano';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin execute 'select count(*) from app.sp_events' into n; raise exception 'T8 leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || ' T8';
  if ch2 is not null then
    begin perform app.v39_sp_save(ch2, 'plano', null, '{"titulo":"x","inicio":"2027-01-01","fim":"2027-12-31"}'); raise exception 'T9 outra igreja';
    exception when others then if sqlerrm not like '%ACCESS_DENIED%' and sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  if ch2 is not null then
    begin perform app.v39_sp_plan(ch2, pln); raise exception 'T9 plano de outra igreja';
    exception when others then if sqlerrm not like '%ACCESS_DENIED%' and sqlerrm not like '%NOT_FOUND%' then raise; end if; end;
  end if;
  ok := ok || ' T9';
  begin perform app.v39_sp_status(c, 'acao', ac2, 'done'); raise exception 'T10 dependencia ignorada';
  exception when others then if sqlerrm not like '%DEPENDENCY_PENDING%' then raise; end if; end;
  perform app.v39_sp_review(c, rep, 'adjust', 'detalhar');
  perform app.v39_sp_status(c, 'acao', ac1, 'done', null, 'feito');
  perform app.v39_sp_status(c, 'acao', ac2, 'done');
  perform app.v39_sp_status(c, 'compromisso', ev1, 'cancelled', 'chuva');
  perform app.v39_sp_goal_value(c, (select (x->>'id')::uuid from jsonb_array_elements(app.v39_sp_plan(c, pln)->'objetivos'->0->'metas') x where x->>'fonte' = 'manual'), current_date, 7);
  begin perform app.v39_sp_save(c, 'acao', ac1, jsonb_build_object('titulo','A1','responsavelId',pl,'dependeDe',jsonb_build_array(ac2),'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc)))); raise exception 'T10 ciclo aceito';
  exception when others then if sqlerrm not like '%DEPENDENCY_CYCLE%' then raise; end if; end;
  begin perform app.v39_sp_save(c, 'estrategia', gen_random_uuid(), jsonb_build_object('objetivoId',obj,'titulo','x')); raise exception 'T10 editou inexistente';
  exception when others then if sqlerrm not like '%NOT_FOUND%' then raise; end if; end;
  ev1 := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'titulo','TESTE lembrete','data',(now() at time zone 'America/Sao_Paulo')::date,
      'inicio',to_char((now() at time zone 'America/Sao_Paulo') - interval '1 minute','HH24:MI'),'lembretes',jsonb_build_array(0)));
  ok := ok || ' T10';
  j := app.v39_sp_panel(c, pln);
  if (j->'acoes'->>'total')::int <> 3 or (j->'acoes'->>'concluidas')::int <> 2 then raise exception 'T11 painel: %', j->'acoes'; end if;
  ok := ok || ' T11 metas=' || (select string_agg((x->>'fonte') || ':' || coalesce(x->>'realizado','-'), ',') from jsonb_array_elements(j->'metas') x);
  n := jsonb_array_length(app.v39_sp_options(c)->'areas');
  j := app.v39_sp_preview(c, pln);
  reset role;
  perform private.v39_sp_lembretes();
  select count(*) into n from app.sp_notified where ref_id = ev1 and kind like 'lembrete:%';
  if n < 1 then raise exception 'T14 lembrete do compromisso nao saiu'; end if;
  if exists (select 1 from app.notifications where notification_type = 'planning' and priority <> 'normal') then raise exception 'T14 prioridade'; end if;
  ok := ok || ' T14';
  set local role authenticated;
  perform app.v39_sp_close(c, 'ciclo', cic, 'fim do ciclo', 'aprendi');
  perform app.v39_sp_close(c, 'plano', pln, 'fim do plano');
  begin perform app.v39_sp_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','x','inicio',current_date,'fim',current_date)); raise exception 'T12 alterou encerrado';
  exception when others then if sqlerrm not like '%PLAN_CLOSED%' then raise; end if; end;
  if app.v39_sp_panel(c, pln)->>'retratoDe' is null or app.v39_sp_plan(c, pln)->'plano'->'retrato' is null then raise exception 'T12 sem retrato'; end if;
  if not (app.v39_my_menu(c)->'chaves'->>'planejamento')::boolean then raise exception 'T12 menu'; end if;
  ok := ok || ' T12';

  reset role;
  select count(*) into n from app.sp_history; if n = 0 then raise exception 'T13 sem historico'; end if;
  perform private.v39_sp_lembretes();
  if private.v39_sp_lembretes() <> 0 then raise exception 'T13 lembrete repetido'; end if;
  ok := ok || ' T13 hist=' || n;

  raise exception 'TESTE PLAN_1 CONCLUIDO (nada foi gravado):%', ok;
end $t$;
rollback;
