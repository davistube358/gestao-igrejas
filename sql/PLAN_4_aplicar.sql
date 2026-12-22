-- PLAN_4: APLICAR (tudo ou nada). Rode antes o teste com rollback.
begin;
-- PLAN_4: revisão mensal com ações corretivas, meta por ministério e histórico de alterações.
-- Acrescenta 1 tabela, 1 coluna em sp_actions e 4 funções; troca só private.v39_sp_indicator.

create table app.sp_checkins (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), plan_id uuid not null references app.sp_plans(id),
  month date not null check (extract(day from month) = 1),
  summary text not null check (btrim(summary) <> ''), difficulties text, decisions text,
  snapshot jsonb,
  status text not null default 'active' check (status in ('active','cancelled')), status_reason text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid);
create unique index sp_checkins_mes on app.sp_checkins (plan_id, month) where status = 'active';
alter table app.sp_checkins enable row level security;
revoke all on app.sp_checkins from anon, authenticated;
create trigger sp_checkins_log after update on app.sp_checkins for each row execute function private.v39_sp_log();

alter table app.sp_actions add column checkin_id uuid references app.sp_checkins(id);

-- meta por ministério: só fontes que sabem recortar por ministério (as demais dariam o número da igreja toda)
alter table app.sp_goals drop constraint sp_goals_area_type_check;
alter table app.sp_goals add constraint sp_goals_area_type_check check (area_type in ('church','sector','gc','ministry'));
alter table app.sp_goals drop constraint sp_goals_source_check;
alter table app.sp_goals add constraint sp_goals_source_check check (source in ('manual','active_members','net_growth','unique_visitors',
   'culto_attendance','gc_attendance','gc_participation','leaders_formed','ministry_volunteers'));
alter table app.sp_goals add constraint sp_goals_ministry_check check (
   (area_type <> 'ministry' or source in ('manual','ministry_volunteers','culto_attendance','unique_visitors'))
   and (source <> 'ministry_volunteers' or area_type = 'ministry'));

create or replace function private.v39_sp_indicator(p_church_id uuid, p_source text, p_de date, p_ate date, p_area_type text default 'church', p_area_id uuid default null)
returns numeric language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v numeric; v_gcs uuid[];
begin
  if p_area_type = 'ministry' then
    if p_source = 'ministry_volunteers' then
      select count(distinct person_id) into v from app.ministry_memberships where church_id = p_church_id and ministry_id = p_area_id
         and coalesce(approved_at, created_at)::date <= p_ate
         and case when ended_at is null then status = 'active' else ended_at::date > p_ate end;
    elsif p_source = 'culto_attendance' then
      select coalesce(sum(s.attendance_total), 0) into v from app.church_event_summaries s join app.church_events e on e.id = s.record_id
       where s.church_id = p_church_id and e.church_id = p_church_id and e.ministry_id = p_area_id and e.status <> 'cancelled'
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate;
    elsif p_source = 'unique_visitors' then
      select count(distinct coalesce(pe.merged_into_person_id, pe.id)) into v from app.church_event_participants x
        join app.church_events e on e.id = x.event_id and e.church_id = p_church_id and e.ministry_id = p_area_id
        join app.people pe on pe.id = x.person_id
       where x.participation_role = 'visitante' and x.registration_status <> 'cancelled' and x.attendance_status = 'present'
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate;
    end if;
    return v;   -- fonte sem recorte por ministério: sem número, nunca o da igreja toda
  end if;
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

create function app.v39_sp_checkins(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_full(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id
        and (private.v39_sp_manage(p_church_id) or status in ('published','closed'))) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Revisoes restritas a quem ve o planejamento'); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'mes', to_char(k.month, 'YYYY-MM'), 'resumo', k.summary,
      'dificuldades', k.difficulties, 'decisoes', k.decisions, 'retrato', k.snapshot, 'autor', private.v39_sp_nome(u.person_id),
      'acoes', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.title, 'situacao', a.status, 'prazo', a.due_date,
                  'responsavel', private.v39_sp_nome(a.responsible_person_id)) order by a.due_date, a.created_at)
                from app.sp_actions a where a.checkin_id = k.id and a.status <> 'cancelled'), '[]'::jsonb)) order by k.month desc)
    from app.sp_checkins k left join app.user_accounts u on u.id = k.created_by
   where k.church_id = p_church_id and k.plan_id = p_plan_id and k.status = 'active'), '[]'::jsonb);
end $f$;

create function app.v39_sp_checkin_save(p_church_id uuid, p_plan_id uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_pl app.sp_plans; v_id uuid := coalesce(p_id, gen_random_uuid()); v_acc uuid := app.current_user_account_id(); v_mes date;
  v_motivo text := nullif(btrim(p->>'motivo'), '');
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  select * into v_pl from app.sp_plans where id = p_plan_id and church_id = p_church_id for update;
  if v_pl.id is null or v_pl.status <> 'published' then perform app.raise_domain_error('PLAN_CLOSED', 'A revisao e feita com o plano publicado'); end if;
  if coalesce((p->>'excluir')::boolean, false) then
    if v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    perform set_config('app.sp_reason', v_motivo, true);
    update app.sp_checkins set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where id = p_id and church_id = p_church_id and plan_id = p_plan_id and status = 'active';
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Revisao nao encontrada'); end if;
    update app.sp_actions set checkin_id = null, updated_at = now(), updated_by = v_acc where checkin_id = p_id;   -- a ação continua no objetivo
    return p_id;
  end if;
  if nullif(btrim(p->>'resumo'), '') is null then perform app.raise_domain_error('REASON_REQUIRED', 'Escreva o que aconteceu no mes'); end if;
  if p_id is not null then
    update app.sp_checkins set summary = btrim(p->>'resumo'), difficulties = p->>'dificuldades', decisions = p->>'decisoes',
      updated_at = now(), updated_by = v_acc where id = p_id and church_id = p_church_id and plan_id = p_plan_id and status = 'active';
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Revisao nao encontrada'); end if;
    return p_id;
  end if;
  v_mes := date_trunc('month', (p->>'mes' || '-01')::date)::date;
  if v_mes is null or v_mes > (now() at time zone 'America/Sao_Paulo')::date
     or v_mes < date_trunc('month', v_pl.starts_on)::date or v_mes > v_pl.ends_on then
    perform app.raise_domain_error('DATE_INVALID', 'Escolha um mes do plano que ja comecou'); end if;
  if exists (select 1 from app.sp_checkins where plan_id = p_plan_id and month = v_mes and status = 'active') then
    perform app.raise_domain_error('CHECKIN_EXISTS', 'Este mes ja tem revisao'); end if;
  insert into app.sp_checkins (id, church_id, plan_id, month, summary, difficulties, decisions, snapshot, created_by, updated_by)
  values (v_id, p_church_id, p_plan_id, v_mes, btrim(p->>'resumo'), p->>'dificuldades', p->>'decisoes',
    private.v39_sp_panel_json(p_church_id, p_plan_id, null), v_acc, v_acc);
  return v_id;
end $f$;

create function app.v39_sp_checkin_action(p_church_id uuid, p_checkin_id uuid, p_action_id uuid) returns void
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  update app.sp_actions a set checkin_id = k.id, updated_at = now(), updated_by = app.current_user_account_id()
    from app.sp_checkins k, app.sp_objectives o
   where k.id = p_checkin_id and k.church_id = p_church_id and k.status = 'active'
     and a.id = p_action_id and a.church_id = p_church_id and o.id = a.objective_id and o.plan_id = k.plan_id;
  if not found then perform app.raise_domain_error('NOT_FOUND', 'Acao ou revisao nao encontrada neste plano'); end if;
end $f$;

create function app.v39_sp_history_list(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  return (
    with itens(entity, id, nome) as (
      select 'sp_plans', id, title from app.sp_plans where id = p_plan_id
      union all select 'sp_cycles', id, title from app.sp_cycles where plan_id = p_plan_id
      union all select 'sp_materials', m.id, m.title from app.sp_materials m join app.sp_cycles c on c.id = m.cycle_id where c.plan_id = p_plan_id
      union all select 'sp_strategies', id, title from app.sp_strategies where plan_id = p_plan_id
      union all select 'sp_objectives', id, title from app.sp_objectives where plan_id = p_plan_id
      union all select 'sp_goals', g.id, g.name from app.sp_goals g join app.sp_objectives o on o.id = g.objective_id where o.plan_id = p_plan_id
      union all select 'sp_actions', a.id, a.title from app.sp_actions a join app.sp_objectives o on o.id = a.objective_id where o.plan_id = p_plan_id
      union all select 'sp_events', id, title from app.sp_events where plan_id = p_plan_id
      union all select 'sp_checkins', id, to_char(month, 'MM/YYYY') from app.sp_checkins where plan_id = p_plan_id),
    h as (
      select x.*, i.nome from app.sp_history x join itens i on i.entity = x.entity and i.id = x.entity_id
       where x.church_id = p_church_id order by x.id desc limit 200)
    select coalesce(jsonb_agg(jsonb_build_object('quando', h.changed_at, 'tipo', h.entity, 'nome', h.nome, 'motivo', h.reason,
        'quem', private.v39_sp_nome(u.person_id),
        'campos', coalesce((select jsonb_agg(jsonb_build_object('campo', n.key, 'de', h.old_row->>n.key, 'para', n.value) order by n.key)
              from jsonb_each_text(h.new_row) n
             where n.value is distinct from h.old_row->>n.key
               and n.key not in ('updated_at','updated_by','closing_snapshot','snapshot')), '[]'::jsonb)) order by h.id desc), '[]'::jsonb)
      from h left join app.user_accounts u on u.id = h.changed_by);
end $f$;

do $g$ declare f text; begin
  foreach f in array array['app.v39_sp_checkins(uuid,uuid)','app.v39_sp_checkin_save(uuid,uuid,uuid,jsonb)',
      'app.v39_sp_checkin_action(uuid,uuid,uuid)','app.v39_sp_history_list(uuid,uuid)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;
commit;

notify pgrst, 'reload schema';
