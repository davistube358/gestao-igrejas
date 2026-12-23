-- PLAN_5: objetivo no plano > estratégia no ciclo > meta, ações da liderança e ações dos GCs.
-- Acrescenta 2 tabelas, colunas e 2 funções (v39_sp_ciclo, v39_sp_ciclo_save); troca 5 funções. Nada é apagado.
-- Aplicar junto com o front PLAN-5: a tela PLAN-4 não mostra objetivo ligado direto ao plano.

alter table app.sp_objectives alter column strategy_id drop not null;
alter table app.sp_strategies add column cycle_id uuid references app.sp_cycles(id), add column group_request text;
alter table app.sp_goals add column strategy_id uuid references app.sp_strategies(id);
alter table app.sp_actions add column group_id uuid references app.growth_groups(id), add column repeats_weekly boolean not null default false;
alter table app.sp_materials add column kind text not null default 'material' check (kind in ('book','material','message')),
  add column week integer check (week between 1 and 53);
alter table app.sp_cycles drop constraint sp_cycles_status_check;
alter table app.sp_cycles add constraint sp_cycles_status_check check (status in ('draft','active','closed','cancelled'));

create table app.sp_group_agreements (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), cycle_id uuid not null references app.sp_cycles(id),
  group_id uuid not null references app.growth_groups(id),
  leadership_expects text, group_commits text, group_needs text,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid,
  unique (cycle_id, group_id));
create table app.sp_group_checkins (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id), event_id uuid not null references app.sp_events(id),
  group_id uuid not null references app.growth_groups(id), notes text, snapshot jsonb,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid,
  unique (event_id, group_id));
alter table app.sp_group_agreements enable row level security;
alter table app.sp_group_checkins enable row level security;
revoke all on app.sp_group_agreements, app.sp_group_checkins from anon, authenticated;
create trigger sp_group_agreements_log after update on app.sp_group_agreements for each row execute function private.v39_sp_log();
create trigger sp_group_checkins_log after update on app.sp_group_checkins for each row execute function private.v39_sp_log();

-- dados que já existem: a estratégia passa a apontar o objetivo; metas e ações passam a apontar a estratégia
update app.sp_strategies s set objective_id = o.id, cycle_id = coalesce(o.cycle_id,
    (select c.id from app.sp_cycles c where c.plan_id = s.plan_id and c.status = 'active' order by c.starts_on limit 1))
  from (select distinct on (strategy_id) id, strategy_id, cycle_id from app.sp_objectives where strategy_id is not null
         order by strategy_id, (status = 'active') desc, created_at, id) o
 where o.strategy_id = s.id;
update app.sp_goals g set strategy_id = o.strategy_id from app.sp_objectives o where o.id = g.objective_id;
update app.sp_actions a set strategy_id = o.strategy_id from app.sp_objectives o where o.id = a.objective_id;
update app.sp_objectives set strategy_id = null where strategy_id is not null;
create index sp_strategies_cycle on app.sp_strategies (cycle_id);
create index sp_goals_strategy on app.sp_goals (strategy_id);
create index sp_actions_group on app.sp_actions (group_id);

-- ───────── leitura das telas do ciclo ─────────
create function app.v39_sp_ciclo(p_church_id uuid, p_plan_id uuid, p_cycle_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_pl app.sp_plans; v_ger boolean; v_full boolean; v_acc uuid := app.current_user_account_id(); v_ciclo uuid := p_cycle_id;
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; v_lidera uuid[]; v_ve uuid[];
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id); v_full := private.v39_sp_full(p_church_id);
  select * into v_pl from app.sp_plans where id = p_plan_id and church_id = p_church_id;
  if v_pl.id is null then perform app.raise_domain_error('NOT_FOUND', 'Planejamento nao encontrado'); end if;
  if not v_ger and v_pl.status not in ('published','closed') then perform app.raise_domain_error('PERMISSION_DENIED', 'Planejamento ainda nao publicado'); end if;
  if v_ciclo is null then
    select id into v_ciclo from app.sp_cycles where plan_id = v_pl.id and church_id = p_church_id and status <> 'cancelled' and (v_ger or status <> 'draft')
     order by (status = 'active') desc, (v_hoje between starts_on and ends_on) desc, starts_on limit 1;
  elsif not exists (select 1 from app.sp_cycles where id = v_ciclo and plan_id = v_pl.id and church_id = p_church_id and status <> 'cancelled'
                      and (v_ger or status <> 'draft')) then
    perform app.raise_domain_error('CYCLE_INVALID', 'Ciclo nao encontrado');
  end if;
  select coalesce(array_agg(distinct area_id) filter (where leader), '{}'), coalesce(array_agg(distinct area_id), '{}')
    into v_lidera, v_ve from private.v39_sp_my_areas(p_church_id) where area_type = 'gc';
  if v_full then select coalesce(array_agg(id), '{}') into v_ve from app.growth_groups where church_id = p_church_id and status = 'active'; end if;

  return jsonb_build_object(
    'podeGerir', v_ger, 'podeVerTudo', v_full, 'cicloId', v_ciclo, 'euPessoaId', private.v39_sp_person(),
    'plano', jsonb_build_object('id', v_pl.id, 'titulo', v_pl.title, 'situacao', v_pl.status, 'inicio', v_pl.starts_on, 'fim', v_pl.ends_on,
      'proposito', v_pl.purpose, 'direcionamento', v_pl.direction),
    'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'titulo', o.title, 'descricao', o.description,
        'estrategias', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'titulo', s.title, 'cicloId', s.cycle_id) order by s.created_at)
              from app.sp_strategies s join app.sp_cycles c on c.id = s.cycle_id and (v_ger or c.status <> 'draft')
             where s.objective_id = o.id and s.status = 'active'), '[]'::jsonb)) order by o.created_at)
      from app.sp_objectives o where o.plan_id = v_pl.id and o.church_id = p_church_id and o.status = 'active'), '[]'::jsonb),
    'ciclos', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'titulo', c.title, 'inicio', c.starts_on, 'fim', c.ends_on, 'situacao', c.status,
        'orientacoes', c.guidance) order by c.starts_on)
      from app.sp_cycles c where c.plan_id = v_pl.id and c.church_id = p_church_id and c.status <> 'cancelled' and (v_ger or c.status <> 'draft')), '[]'::jsonb),
    'materiais', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'titulo', m.title, 'url', m.url, 'texto', m.body, 'tipo', m.kind,
        'semana', m.week, 'obrigatorio', m.required,
        'lido', exists (select 1 from app.sp_material_reads r where r.material_id = m.id and r.user_account_id = v_acc)) order by m.week nulls first, m.created_at)
      from app.sp_materials m where m.cycle_id = v_ciclo and m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb),
    'estrategias', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'titulo', s.title, 'descricao', s.description, 'pedido', s.group_request,
        'objetivoId', s.objective_id, 'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id),
        'metas', coalesce((select jsonb_agg(private.v39_sp_goal_json(g) order by g.created_at) from app.sp_goals g
                  where g.strategy_id = s.id and g.status = 'active'), '[]'::jsonb),
        'acoes', coalesce((select jsonb_agg(private.v39_sp_acao_json(p_church_id, a) order by a.due_date nulls last, a.created_at) from app.sp_actions a
                  where a.strategy_id = s.id and a.group_id is null and a.status <> 'cancelled' and private.v39_sp_action_ve(p_church_id, a.id)), '[]'::jsonb))
        order by s.created_at)
      from app.sp_strategies s where s.plan_id = v_pl.id and s.church_id = p_church_id and s.cycle_id = v_ciclo and s.status = 'active'), '[]'::jsonb),
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('id', gg.id, 'nome', gg.name, 'lidero', gg.id = any (v_lidera),
        'lideres', coalesce((select jsonb_agg(private.v39_sp_nome(gm.person_id)) from app.growth_group_memberships gm
                  where gm.growth_group_id = gg.id and gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null), '[]'::jsonb),
        'pessoas', case when v_ger or gg.id = any (v_lidera) then coalesce((select jsonb_agg(jsonb_build_object('id', x.pid, 'nome', private.v39_sp_nome(x.pid))
                  order by private.v39_sp_nome(x.pid)) from (select distinct gm.person_id pid from app.growth_group_memberships gm
                  where gm.growth_group_id = gg.id and gm.status = 'active' and gm.ended_at is null) x), '[]'::jsonb) else '[]'::jsonb end,
        'estrategias', coalesce((select jsonb_agg(s.id) from app.sp_strategies s where s.cycle_id = v_ciclo and s.status = 'active'
                  and private.v39_sp_alcanca(s.id, gg.id)), '[]'::jsonb),
        'combinado', (select jsonb_build_object('espera', k.leadership_expects, 'compromete', k.group_commits, 'precisa', k.group_needs)
                  from app.sp_group_agreements k where k.cycle_id = v_ciclo and k.group_id = gg.id),
        'acoes', coalesce((select jsonb_agg(private.v39_sp_acao_json(p_church_id, a) order by a.due_date nulls last, a.created_at)
                  from app.sp_actions a join app.sp_strategies s on s.id = a.strategy_id and s.cycle_id = v_ciclo and s.status = 'active'
                  where a.group_id = gg.id and a.status <> 'cancelled'), '[]'::jsonb),
        'registros', case when v_full or gg.id = any (v_lidera) then coalesce((select jsonb_agg(jsonb_build_object('eventoId', k.event_id,
                  'obs', k.notes, 'retrato', k.snapshot, 'em', k.updated_at) order by k.updated_at) from app.sp_group_checkins k
                  join app.sp_events e on e.id = k.event_id and e.cycle_id = v_ciclo where k.group_id = gg.id), '[]'::jsonb) else '[]'::jsonb end)
        order by gg.name)
      from app.growth_groups gg where gg.church_id = p_church_id and gg.status = 'active' and gg.id = any (v_ve)), '[]'::jsonb),
    'encontros', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'titulo', e.title, 'tipo', e.kind, 'data', private.v39_sp_event_day(e),
        'inicio', e.starts_time, 'ata', e.minutes) order by private.v39_sp_event_day(e))
      from app.sp_events e where e.plan_id = v_pl.id and e.church_id = p_church_id and e.cycle_id = v_ciclo and e.status = 'planned'
       and e.kind in ('meeting','review') and private.v39_sp_event_ve(e)), '[]'::jsonb));
end $f$;

-- ───────── gravação das telas do ciclo ─────────
create function app.v39_sp_ciclo_save(p_church_id uuid, p_entidade text, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_acc uuid := app.current_user_account_id(); v_ger boolean; v_id uuid := coalesce(p_id, gen_random_uuid()); v_pl app.sp_plans;
  t text := nullif(btrim(p->>'titulo'), ''); s app.sp_strategies; c app.sp_cycles; a app.sp_actions; e app.sp_events;
  v_plan uuid; v_obj uuid; v_ciclo uuid; v_gc uuid; v_resp uuid; v_draft boolean; v_q jsonb := p;
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id);
  if p_entidade not in ('objetivo','ciclo','material','estrategia','meta','acao','combinado','acao_grupo','reuniao_grupo') then
    perform app.raise_domain_error('ENTITY_INVALID', 'Tipo invalido'); end if;
  if p_entidade not in ('acao','combinado','acao_grupo','reuniao_grupo') and not v_ger then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  perform set_config('app.sp_reason', coalesce(p->>'motivoAlteracao', ''), true);

  if p_entidade = 'objetivo' then
    if t is null then perform app.raise_domain_error('NAME_REQUIRED', 'Informe o titulo'); end if;
    v_plan := coalesce((select plan_id from app.sp_objectives where id = p_id and church_id = p_church_id), (p->>'planoId')::uuid);
    select * into v_pl from app.sp_plans where id = v_plan and church_id = p_church_id;
    if v_pl.id is null then perform app.raise_domain_error('NOT_FOUND', 'Planejamento nao encontrado'); end if;
    if v_pl.status in ('closed','cancelled') then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado nao pode ser alterado'); end if;
    if p_id is null then
      insert into app.sp_objectives (id, church_id, plan_id, title, description, created_by, updated_by)
      values (v_id, p_church_id, v_plan, t, p->>'descricao', v_acc, v_acc);
    else
      update app.sp_objectives set title = t, description = p->>'descricao', updated_at = now(), updated_by = v_acc
       where id = p_id and church_id = p_church_id and status = 'active';
      if not found then perform app.raise_domain_error('NOT_FOUND', 'Objetivo nao encontrado'); end if;
    end if;
    return v_id;

  elsif p_entidade = 'ciclo' then
    select * into c from app.sp_cycles where id = p_id and church_id = p_church_id;
    v_draft := coalesce((p->>'rascunho')::boolean, c.status = 'draft', false);
    if c.status = 'draft' then update app.sp_cycles set status = 'active' where id = c.id; end if;
    v_id := app.v39_sp_save(p_church_id, 'ciclo', p_id, p);
    if v_draft then update app.sp_cycles set status = 'draft' where id = v_id and church_id = p_church_id; end if;
    return v_id;

  elsif p_entidade = 'material' then
    v_id := app.v39_sp_save(p_church_id, 'material', p_id, p);
    update app.sp_materials set kind = coalesce(nullif(p->>'tipo', ''), kind), week = nullif(p->>'semana', '')::integer
     where id = v_id and church_id = p_church_id;
    return v_id;

  elsif p_entidade = 'estrategia' then
    select * into s from app.sp_strategies where id = p_id and church_id = p_church_id;
    v_plan := coalesce(s.plan_id, (p->>'planoId')::uuid);
    v_ciclo := coalesce(nullif(p->>'cicloId', '')::uuid, s.cycle_id);
    v_obj := coalesce(nullif(p->>'objetivoId', '')::uuid, s.objective_id);
    if not exists (select 1 from app.sp_cycles where id = v_ciclo and plan_id = v_plan and church_id = p_church_id and status in ('draft','active')) then
      perform app.raise_domain_error('CYCLE_INVALID', 'Escolha um ciclo aberto deste planejamento'); end if;
    if not exists (select 1 from app.sp_objectives where id = v_obj and plan_id = v_plan and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('OBJECTIVE_INVALID', 'Escolha um objetivo deste planejamento'); end if;
    if s.id is not null and s.objective_id is distinct from v_obj
       and (exists (select 1 from app.sp_goals where strategy_id = s.id and status = 'active')
         or exists (select 1 from app.sp_actions where strategy_id = s.id and status <> 'cancelled')) then
      perform app.raise_domain_error('OBJECTIVE_LOCKED', 'Estrategia com metas ou acoes nao troca de objetivo'); end if;
    if not p ? 'areas' and s.id is not null then v_q := p || jsonb_build_object('areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id)); end if;
    v_id := app.v39_sp_save(p_church_id, 'estrategia', p_id, v_q || jsonb_build_object('planoId', v_plan));
    update app.sp_strategies set cycle_id = v_ciclo, objective_id = v_obj, group_request = nullif(btrim(p->>'pedido'), '')
     where id = v_id and church_id = p_church_id;
    return v_id;

  elsif p_entidade in ('meta','acao') then
    select * into s from app.sp_strategies where church_id = p_church_id and status = 'active' and id = coalesce(
      case when p_entidade = 'meta' then (select strategy_id from app.sp_goals where id = p_id and church_id = p_church_id)
           else (select strategy_id from app.sp_actions where id = p_id and church_id = p_church_id) end,
      nullif(p->>'estrategiaId', '')::uuid);
    if s.id is null or s.objective_id is null then perform app.raise_domain_error('STRATEGY_INVALID', 'Estrategia nao encontrada'); end if;
    v_id := app.v39_sp_save(p_church_id, p_entidade, p_id, p || jsonb_build_object('objetivoId', s.objective_id, 'estrategiaId', s.id));
    if p_entidade = 'meta' then update app.sp_goals set strategy_id = s.id where id = v_id and church_id = p_church_id;
    end if;
    return v_id;
  end if;

  -- daqui para baixo: o que o GC grava (quem define o planejamento também pode)
  if p_entidade = 'acao_grupo' then
    select * into a from app.sp_actions where id = p_id and church_id = p_church_id;
    if p_id is not null and (a.id is null or a.group_id is null) then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if;
    v_gc := coalesce(a.group_id, (p->>'grupoId')::uuid);
    select * into s from app.sp_strategies where id = coalesce(a.strategy_id, (p->>'estrategiaId')::uuid) and church_id = p_church_id and status = 'active';
    v_ciclo := s.cycle_id;
  elsif p_entidade = 'combinado' then
    v_gc := (p->>'grupoId')::uuid; v_ciclo := (p->>'cicloId')::uuid;
  else
    v_gc := (p->>'grupoId')::uuid;
    select * into e from app.sp_events where id = (p->>'eventoId')::uuid and church_id = p_church_id and status = 'planned' and kind in ('meeting','review');
    if e.id is null then perform app.raise_domain_error('NOT_FOUND', 'Encontro nao encontrado'); end if;
    v_ciclo := e.cycle_id;
  end if;
  if not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id and status = 'active') then
    perform app.raise_domain_error('AREA_INVALID', 'GC nao encontrado'); end if;
  if not v_ger and not exists (select 1 from private.v39_sp_my_areas(p_church_id) m where m.leader and m.area_type = 'gc' and m.area_id = v_gc) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a lideranca deste GC'); end if;
  select * into c from app.sp_cycles where id = v_ciclo and church_id = p_church_id and status = 'active';
  if c.id is null then perform app.raise_domain_error('CYCLE_CLOSED', 'O ciclo nao esta ativo'); end if;
  select * into v_pl from app.sp_plans where id = c.plan_id and church_id = p_church_id;
  if v_pl.status in ('closed','cancelled') then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado nao pode ser alterado'); end if;
  if not v_ger and v_pl.status <> 'published' then perform app.raise_domain_error('PERMISSION_DENIED', 'Planejamento ainda nao publicado'); end if;

  if p_entidade = 'combinado' then
    insert into app.sp_group_agreements (church_id, cycle_id, group_id, leadership_expects, group_commits, group_needs, created_by, updated_by)
    values (p_church_id, c.id, v_gc, p->>'espera', p->>'compromete', p->>'precisa', v_acc, v_acc)
    on conflict (cycle_id, group_id) do update set leadership_expects = excluded.leadership_expects, group_commits = excluded.group_commits,
      group_needs = excluded.group_needs, updated_at = now(), updated_by = v_acc
    returning id into v_id;

  elsif p_entidade = 'reuniao_grupo' then
    insert into app.sp_group_checkins (church_id, event_id, group_id, notes, snapshot, created_by, updated_by)
    values (p_church_id, e.id, v_gc, p->>'obs', (select jsonb_build_object('total', count(*), 'concluidas', count(*) filter (where status = 'done'))
              from app.sp_actions where church_id = p_church_id and group_id = v_gc and status <> 'cancelled'
                and strategy_id in (select id from app.sp_strategies where cycle_id = c.id)), v_acc, v_acc)
    on conflict (event_id, group_id) do update set notes = excluded.notes, snapshot = excluded.snapshot, updated_at = now(), updated_by = v_acc
    returning id into v_id;

  else
    if t is null then perform app.raise_domain_error('NAME_REQUIRED', 'Informe a acao'); end if;
    if s.id is null or s.objective_id is null or not private.v39_sp_alcanca(s.id, v_gc) then
      perform app.raise_domain_error('STRATEGY_INVALID', 'Estrategia nao vale para este GC'); end if;
    v_resp := coalesce(nullif(p->>'responsavelId', '')::uuid, a.responsible_person_id, private.v39_sp_person());
    if v_resp is null then perform app.raise_domain_error('RESPONSIBLE_REQUIRED', 'Informe o responsavel'); end if;
    perform private.v39_sp_ids(p_church_id, jsonb_build_array(v_resp));
    if p_id is null then
      insert into app.sp_actions (id, church_id, objective_id, strategy_id, group_id, title, responsible_person_id, due_date, repeats_weekly, created_by, updated_by)
      values (v_id, p_church_id, s.objective_id, s.id, v_gc, t, v_resp, nullif(p->>'prazo', '')::date, coalesce((p->>'semanal')::boolean, false), v_acc, v_acc);
      perform private.v39_sp_set_areas(p_church_id, 'action', v_id, jsonb_build_array(jsonb_build_object('tipo', 'gc', 'id', v_gc)));
    else
      update app.sp_actions set title = t, responsible_person_id = v_resp, due_date = nullif(p->>'prazo', '')::date,
        repeats_weekly = coalesce((p->>'semanal')::boolean, repeats_weekly), updated_at = now(), updated_by = v_acc where id = p_id;
    end if;
  end if;
  return v_id;
end $f$;
