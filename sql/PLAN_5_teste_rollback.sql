-- PLAN_5: teste com rollback (gerado: aplicar + casos). Termina em exceção; nada é gravado.
begin;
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

-- ───────── apoio ─────────
/* a estratégia vale para o GC: sem áreas, vale para todos */
create function private.v39_sp_alcanca(p_strategy uuid, p_gc uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select not exists (select 1 from app.sp_areas where owner_type = 'strategy' and owner_id = p_strategy)
      or private.v39_sp_covers(p_strategy, 'gc', p_gc)
$f$;

create function private.v39_sp_acao_json(p_church_id uuid, a app.sp_actions) returns jsonb
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select jsonb_build_object('id', a.id, 'titulo', a.title, 'descricao', a.description, 'estrategiaId', a.strategy_id, 'grupoId', a.group_id,
    'responsavelId', a.responsible_person_id, 'responsavel', private.v39_sp_nome(a.responsible_person_id), 'participantes', to_jsonb(a.participant_ids),
    'prioridade', a.priority, 'situacao', a.status, 'motivo', a.status_reason, 'prazo', a.due_date, 'semanal', a.repeats_weekly,
    'dependeDe', to_jsonb(a.depends_on), 'esperado', a.expected_result, 'realizado', a.actual_result,
    'areas', private.v39_sp_areas_json(p_church_id, 'action', a.id))
$f$;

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

-- ───────── funções trocadas ─────────
create or replace function app.v39_sp_preview(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  return (
    with ac as (select a.* from app.sp_actions a join app.sp_objectives o on o.id = a.objective_id join app.sp_strategies s on s.id = a.strategy_id
                 where o.plan_id = p_plan_id and a.status <> 'cancelled' and s.status = 'active' and o.status = 'active'),
    ev as (select e, e.id, e.title, e.location_id loc, private.v39_sp_event_day(e) d, e.starts_time i, coalesce(e.ends_time, e.starts_time + interval '1 hour') f
             from app.sp_events e where e.plan_id = p_plan_id and e.status = 'planned'),
    ar as (select distinct x.area_type, x.area_id from app.sp_areas x where
             (x.owner_type = 'strategy' and x.owner_id in (select s.id from app.sp_strategies s where s.plan_id = p_plan_id and s.status = 'active'))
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

create or replace function app.v39_sp_publish(p_church_id uuid, p_plan_id uuid) returns jsonb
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
  for r in select a.id, a.title, a.responsible_person_id from app.sp_actions a join app.sp_objectives o on o.id = a.objective_id and o.status = 'active'
      join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active' where o.plan_id = p.id and a.status not in ('done','cancelled') loop
    v_n := v_n + private.v39_sp_avisar(p_church_id, r.id, 'publicado', r.responsible_person_id, 'Planejamento: nova responsabilidade', r.title);
  end loop;
  return jsonb_build_object('situacao', 'published', 'avisos', v_n);
end $f$;

create or replace function private.v39_sp_panel_json(p_church_id uuid, p_plan_id uuid, p_cycle_id uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ob as (select o.* from app.sp_objectives o
                where o.church_id = p_church_id and o.plan_id = p_plan_id and o.status = 'active'
                and (p_cycle_id is null or exists (select 1 from app.sp_strategies s where s.objective_id = o.id and s.cycle_id = p_cycle_id and s.status = 'active'))),
  ac as (select a.*, a.status not in ('done','cancelled') and a.due_date < (now() at time zone 'America/Sao_Paulo')::date atrasada
           from app.sp_actions a join ob on ob.id = a.objective_id
           join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active' and (p_cycle_id is null or s.cycle_id = p_cycle_id)
          where a.status <> 'cancelled')
  select jsonb_build_object(
    'metas', coalesce((select jsonb_agg(private.v39_sp_goal_json(g) || jsonb_build_object('objetivo', ob.title) order by ob.created_at, g.created_at)
              from app.sp_goals g join ob on ob.id = g.objective_id where g.status = 'active' and exists (select 1 from app.sp_strategies s where s.id = g.strategy_id and s.status = 'active'
                and (p_cycle_id is null or s.cycle_id = p_cycle_id))), '[]'::jsonb),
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

create or replace function app.v39_sp_status(p_church_id uuid, p_entidade text, p_id uuid, p_status text, p_motivo text default null, p_resultado text default null)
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
    if exists (select 1 from app.sp_objectives o join app.sp_plans p on p.id = o.plan_id
          where o.id = a.objective_id and p.status in ('closed','cancelled')) then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado'); end if;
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
  -- excluir um nível leva junto o que está abaixo dele (nada é apagado; o histórico registra cada item)
  if p_entidade = 'estrategia' then
    update app.sp_objectives set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where strategy_id = p_id and church_id = p_church_id and status = 'active';
  end if;
  if p_entidade in ('estrategia','objetivo') then
    update app.sp_goals set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status = 'active' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
    update app.sp_actions set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status <> 'cancelled' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
    -- PLAN_5: metas e ações ligadas direto à estratégia; excluir o objetivo leva junto as estratégias dele
    if p_entidade = 'objetivo' then
      update app.sp_strategies set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
       where objective_id = p_id and church_id = p_church_id and status = 'active';
    else
      update app.sp_goals set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
       where strategy_id = p_id and church_id = p_church_id and status = 'active';
      update app.sp_actions set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
       where strategy_id = p_id and church_id = p_church_id and status <> 'cancelled';
    end if;
  end if;
end $f$;

create or replace function private.v39_sp_goal_json(g app.sp_goals) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_de date; v_ate date; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; v_real numeric; v_meses jsonb; v_ref date;
begin
  select coalesce(case when g.period = 'cycle' then c.starts_on end, p.starts_on), coalesce(case when g.period = 'cycle' then c.ends_on end, p.ends_on)
    into v_de, v_ate
    from app.sp_objectives o join app.sp_plans p on p.id = o.plan_id left join app.sp_cycles c on c.id = coalesce((select s.cycle_id from app.sp_strategies s where s.id = g.strategy_id), o.cycle_id) where o.id = g.objective_id;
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
  return jsonb_build_object('id', g.id, 'objetivoId', g.objective_id, 'estrategiaId', g.strategy_id, 'nome', g.name, 'periodo', g.period, 'fonte', g.source,
    'areaTipo', g.area_type, 'areaId', g.area_id, 'unidade', g.unit, 'linhaBase', g.baseline, 'meta', g.target, 'formula', g.formula,
    'situacao', g.status, 'realizado', v_real, 'desvio', v_real - g.target,
    'atingimento', case when v_real is null or g.target = coalesce(g.baseline, 0) then null
                        else round(100 * (v_real - coalesce(g.baseline, 0)) / (g.target - coalesce(g.baseline, 0)), 1) end,
    'meses', v_meses);
end $f$;

create or replace function app.v39_sp_plan(p_church_id uuid, p_plan_id uuid) returns jsonb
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
      from app.sp_cycles c where c.plan_id = p.id and c.status <> 'cancelled' and (v_ger or c.status <> 'draft')), '[]'::jsonb),
    'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'titulo', o.title, 'descricao', o.description) order by o.created_at)
      from app.sp_objectives o where o.plan_id = p.id and o.status = 'active'), '[]'::jsonb),
    'estrategias', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'titulo', s.title, 'descricao', s.description,
        'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id), 'cicloId', s.cycle_id, 'objetivoId', s.objective_id, 'pedido', s.group_request,
        'podeAcao', p.status <> 'closed' and (v_ger or exists (select 1 from private.v39_sp_my_areas(p_church_id) m
              where p.status = 'published' and m.leader and private.v39_sp_covers(s.id, m.area_type, m.area_id))),
        'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'cicloId', s.cycle_id, 'titulo', o.title, 'descricao', o.description,
        'metas', case when v_full or exists (select 1 from private.v39_sp_my_areas(p_church_id) where leader) then
            coalesce(
              (select jsonb_agg(x) from jsonb_array_elements(coalesce(
                  case when p.status = 'closed' then p.closing_snapshot end,
                  (select c.closing_snapshot from app.sp_cycles c where c.id = s.cycle_id and c.status = 'closed'))->'metas') x
                where x->>'objetivoId' = o.id::text and coalesce(x->>'estrategiaId', s.id::text) = s.id::text),
              (select jsonb_agg(private.v39_sp_goal_json(g) order by g.created_at) from app.sp_goals g
                where g.objective_id = o.id and g.strategy_id = s.id and g.status = 'active' and p.status <> 'closed'), '[]'::jsonb) else '[]'::jsonb end,
              'acoes', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.title, 'descricao', a.description,
                    'responsavelId', a.responsible_person_id, 'responsavel', private.v39_sp_nome(a.responsible_person_id),
                    'participantes', a.participant_ids, 'prioridade', a.priority, 'situacao', a.status, 'motivo', a.status_reason, 'prazo', a.due_date,
                    'atrasada', a.status not in ('done','cancelled') and a.due_date < (now() at time zone 'America/Sao_Paulo')::date,
                    'dependeDe', a.depends_on, 'grupoId', a.group_id, 'semanal', a.repeats_weekly, 'esperado', a.expected_result, 'realizado', a.actual_result,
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
                  from app.sp_actions a where a.objective_id = o.id and a.strategy_id = s.id and private.v39_sp_action_ve(p_church_id, a.id)), '[]'::jsonb)) order by o.created_at)
            from app.sp_objectives o where o.id = s.objective_id and o.status = 'active'), '[]'::jsonb)) order by s.created_at)
      from app.sp_strategies s where s.plan_id = p.id and s.status = 'active'
        and (v_ger or not exists (select 1 from app.sp_cycles c where c.id = s.cycle_id and c.status = 'draft'))), '[]'::jsonb),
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

create or replace function app.v39_sp_save(p_church_id uuid, p_entidade text, p_id uuid, p jsonb) returns uuid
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
  elsif p_entidade in ('ciclo','objetivo','estrategia') then
    select plan_id into v_plan_id from app.sp_cycles where p_entidade = 'ciclo' and id = p_id and church_id = p_church_id;
    if v_plan_id is null then select plan_id into v_plan_id from app.sp_objectives where p_entidade = 'objetivo' and id = p_id and church_id = p_church_id; end if;
    if v_plan_id is null then select plan_id into v_plan_id from app.sp_strategies where p_entidade = 'estrategia' and id = p_id and church_id = p_church_id; end if;
    v_plan_id := coalesce(v_plan_id, (p->>'planoId')::uuid);
  elsif p_entidade = 'material' then
    v_ciclo := coalesce((select cycle_id from app.sp_materials where id = p_id and church_id = p_church_id), (p->>'cicloId')::uuid);
    select plan_id into v_plan_id from app.sp_cycles where id = v_ciclo and church_id = p_church_id;
  elsif p_entidade = 'meta' then
    v_obj := coalesce((select objective_id from app.sp_goals where id = p_id and church_id = p_church_id), (p->>'objetivoId')::uuid);
    select plan_id into v_plan_id from app.sp_objectives where id = v_obj and church_id = p_church_id;
  elsif p_entidade = 'acao' then
    v_obj := coalesce((select objective_id from app.sp_actions where id = p_id and church_id = p_church_id), (p->>'objetivoId')::uuid);
    select o.plan_id into v_plan_id from app.sp_objectives o where o.id = v_obj and o.church_id = p_church_id;
    v_est := coalesce((select strategy_id from app.sp_actions where id = p_id and church_id = p_church_id), nullif(p->>'estrategiaId', '')::uuid);
    if not exists (select 1 from app.sp_strategies where id = v_est and church_id = p_church_id and plan_id = v_plan_id and objective_id = v_obj) then
      perform app.raise_domain_error('STRATEGY_INVALID', 'Escolha a estrategia da acao'); end if;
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
    v_est := coalesce(nullif(p->>'estrategiaId', '')::uuid, (select strategy_id from app.sp_objectives where id = p_id and church_id = p_church_id));
    if not exists (select 1 from app.sp_strategies where id = v_est and plan_id = v_plan_id and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('STRATEGY_INVALID', 'Escolha uma estrategia deste planejamento'); end if;
    if p_id is null then
      insert into app.sp_objectives (id, church_id, plan_id, strategy_id, cycle_id, title, description, created_by, updated_by)
      values (v_id, p_church_id, v_plan_id, v_est, v_ciclo, t, p->>'descricao', v_acc, v_acc);
    else
      update app.sp_objectives set strategy_id = v_est, cycle_id = v_ciclo, title = t, description = p->>'descricao', updated_at = now(), updated_by = v_acc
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
      insert into app.sp_strategies (id, church_id, plan_id, title, description, created_by, updated_by)
      values (v_id, p_church_id, v_plan_id, t, p->>'descricao', v_acc, v_acc);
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
      insert into app.sp_actions (id, church_id, objective_id, strategy_id, title, description, responsible_person_id, participant_ids, priority, due_date,
        depends_on, expected_result, created_by, updated_by)
      values (v_id, p_church_id, v_obj, v_est, t, p->>'descricao', v_resp, private.v39_sp_people(p_church_id, p->'participantes', nullif(p->>'grupoId', '')::uuid), coalesce(p->>'prioridade', 'normal'),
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
    if v_acao is not null then select x.strategy_id into v_est from app.sp_actions x where x.id = v_acao and x.church_id = p_church_id;
      if v_est is null then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if; end if;
    if v_est is not null and not exists (select 1 from app.sp_strategies s
          where s.id = v_est and s.plan_id = v_plan_id) then perform app.raise_domain_error('STRATEGY_INVALID', 'Estrategia de outro planejamento'); end if;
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

do $g$ declare f text; begin
  foreach f in array array['app.v39_sp_ciclo(uuid,uuid,uuid)','app.v39_sp_ciclo_save(uuid,text,uuid,jsonb)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['private.v39_sp_alcanca(uuid,uuid)','private.v39_sp_acao_json(uuid,app.sp_actions)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $g$;

notify pgrst, 'reload schema';

do $t$
declare
  c uuid; ch2 uuid; um uuid; ul uuid; uv uuid; pm uuid; pl uuid; pv uuid; gc uuid; gc2 uuid; j jsonb; g jsonb; ok text := '';
  pln uuid; cyc uuid; obj uuid; est uuid; met uuid; acl uuid; acg uuid; enc uuid; mat uuid;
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
  if um is null or ul is null or uv is null or gc is null or gc2 is null then
    raise exception 'PLAN_5: sem usuarios de teste (um=% ul=% uv=% gc2=%)', um is not null, ul is not null, uv is not null, gc2 is not null; end if;

  -- dados antigos migrados: nada fica sem estratégia
  if exists (select 1 from app.sp_actions where strategy_id is null) or exists (select 1 from app.sp_goals where strategy_id is null)
     or exists (select 1 from app.sp_objectives where strategy_id is not null)
     or exists (select 1 from app.sp_strategies where status = 'active' and objective_id is null and id in (select strategy_id from app.sp_actions)) then
    raise exception 'B1 migracao incompleta'; end if;
  ok := ok || ' B1';

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  pln := app.v39_sp_save(c, 'plano', null, jsonb_build_object('titulo','TESTE plano5','inicio',current_date - 70,'fim',current_date + 200));
  cyc := app.v39_sp_ciclo_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque','rascunho',true));
  cyc := app.v39_sp_ciclo_save(c, 'ciclo', cyc, jsonb_build_object('titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque 2'));
  obj := app.v39_sp_ciclo_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'titulo','TESTE objetivo'));
  est := app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','TESTE estrategia','pedido','Formar duplas','areas',jsonb_build_array(jsonb_build_object('tipo','church'))));
  met := app.v39_sp_ciclo_save(c, 'meta', null, jsonb_build_object('estrategiaId',est,'titulo','Duplas','fonte','manual','meta',60,'periodo','cycle'));
  acl := app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','Treinar','responsavelId',pm,'prazo',current_date + 5));
  mat := app.v39_sp_ciclo_save(c, 'material', null, jsonb_build_object('cicloId',cyc,'titulo','Livro','tipo','book','semana',1));
  j := app.v39_sp_ciclo(c, pln, cyc);
  g := j->'estrategias'->0;
  if j->'ciclos'->0->>'situacao' <> 'draft' or j->'ciclos'->0->>'orientacoes' <> 'porque 2' or g->>'pedido' <> 'Formar duplas'
     or jsonb_array_length(g->'metas') <> 1 or jsonb_array_length(g->'acoes') <> 1 or j->'materiais'->0->>'tipo' <> 'book'
     or j->'objetivos'->0->'estrategias'->0->>'id' <> est::text then raise exception 'M1 leitura do gestor: %', j; end if;
  perform app.v39_sp_save(c, 'acao', acl, jsonb_build_object('objetivoId',obj,'estrategiaId',est,'titulo','Treinar 2','responsavelId',pm,'prazo',current_date + 5));
  if app.v39_sp_ciclo(c, pln, cyc)->'estrategias'->0->'acoes'->0->>'titulo' <> 'Treinar 2' then raise exception 'M2 edicao antiga perdeu o vinculo'; end if;
  j := app.v39_sp_plan(c, pln);
  select x into g from jsonb_array_elements(j->'estrategias') x where x->>'id' = est::text;
  if g->>'cicloId' <> cyc::text or g->'objetivos'->0->>'id' <> obj::text or jsonb_array_length(g->'objetivos'->0->'metas') <> 1
     or jsonb_array_length(g->'objetivos'->0->'acoes') <> 1 or g->'objetivos'->0->'metas'->0->>'estrategiaId' <> est::text
     or jsonb_array_length(j->'objetivos') < 1 then raise exception 'M3 tela atual: %', g; end if;
  ok := ok || ' M1 M2 M3';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  set local role authenticated;
  begin perform app.v39_sp_ciclo(c, pln); raise exception 'L1 lider leu plano nao publicado';
  exception when others then if sqlerrm like 'L1%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','x')); raise exception 'L2 lider gravou em rascunho';
  exception when others then if sqlerrm like 'L2%' then raise; end if; end;

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  if (app.v39_sp_preview(c, pln)->>'entregas')::int <> 1 then raise exception 'P1 previa sem a acao'; end if;
  perform app.v39_sp_publish(c, pln);
  perform app.v39_sp_ciclo_save(c, 'ciclo', cyc, jsonb_build_object('titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque 2','rascunho',false));
  enc := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'titulo','Acompanhamento','tipo','meeting','data',current_date + 7,'veIgreja',true));
  ok := ok || ' L1 L2 P1';

  -- líder do GC: combinado, ação do grupo, concluir, registro da reunião
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  set local role authenticated;
  perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','a','compromete','b','precisa','c'));
  perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','a2','compromete','b','precisa','c'));
  acg := app.v39_sp_ciclo_save(c, 'acao_grupo', null, jsonb_build_object('grupoId',gc,'estrategiaId',est,'titulo','Formar 2 duplas','semanal',true));
  perform app.v39_sp_status(c, 'acao', acg, 'done');
  perform app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','Do formulario completo','responsavelId',pl,
    'areas', jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','x','responsavelId',pl,
    'areas', jsonb_build_array(jsonb_build_object('tipo','gc','id',gc2)))); raise exception 'G7 lider criou acao de outro GC';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  perform app.v39_sp_ciclo_save(c, 'reuniao_grupo', null, jsonb_build_object('grupoId',gc,'eventoId',enc,'obs','foi bem'));
  j := app.v39_sp_ciclo(c, pln);
  select x into g from jsonb_array_elements(j->'grupos') x where x->>'id' = gc::text;
  if g->'combinado'->>'espera' <> 'a2' or g->'acoes'->0->>'situacao' <> 'done' or g->'acoes'->0->>'responsavelId' <> pl::text
     or g->'registros'->0->>'obs' <> 'foi bem' or (g->'registros'->0->'retrato'->>'concluidas')::int <> 1 or not (g->>'lidero')::boolean
     or jsonb_array_length(j->'encontros') <> 1 then raise exception 'G1 grupo do lider: %', j; end if;
  if exists (select 1 from jsonb_array_elements(j->'grupos') x where x->>'id' = gc2::text) then raise exception 'G2 lider viu outro GC'; end if;
  begin perform app.v39_sp_ciclo_save(c, 'acao_grupo', null, jsonb_build_object('grupoId',gc2,'estrategiaId',est,'titulo','x')); raise exception 'G3 lider gravou em outro GC';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'titulo','x')); raise exception 'G4 lider criou objetivo';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','x')); raise exception 'G5 lider criou estrategia';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform 1 from app.sp_group_agreements; raise exception 'G6 leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || ' G1 G2 G3 G4 G5 G6 G7';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', uv, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uv::text, true);
  set local role authenticated;
  begin perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','x')); raise exception 'V1 voluntario gravou';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'acao_grupo', acg, jsonb_build_object('titulo','x')); raise exception 'V2 voluntario editou';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  j := app.v39_sp_ciclo(c, pln);
  if exists (select 1 from jsonb_array_elements(j->'grupos') x where jsonb_array_length(x->'registros') > 0 or (x->>'lidero')::boolean) then
    raise exception 'V3 voluntario viu registro de reuniao: %', j->'grupos'; end if;
  ok := ok || ' V1 V2 V3';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  if ch2 is not null then
    begin perform app.v39_sp_ciclo(ch2, pln); raise exception 'X1 leu por outra igreja';
    exception when others then if sqlerrm like 'X1%' then raise; end if; end;
    ok := ok || ' X1';
  end if;
  j := app.v39_sp_panel(c, pln, cyc);
  if (j->'acoes'->>'total')::int <> 3 or (j->'acoes'->>'concluidas')::int <> 1 or jsonb_array_length(j->'metas') <> 1 then
    raise exception 'N1 painel: %', j; end if;
  ok := ok || ' N1';

  perform app.v39_sp_status(c, 'estrategia', est, 'cancelled', 'teste');
  reset role;
  if exists (select 1 from app.sp_actions where strategy_id = est and status <> 'cancelled')
     or exists (select 1 from app.sp_goals where strategy_id = est and status <> 'cancelled')
     or (select status from app.sp_objectives where id = obj) <> 'active' then raise exception 'C1 exclusao da estrategia'; end if;
  set local role authenticated;
  est := app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','Outra'));
  perform app.v39_sp_status(c, 'objetivo', obj, 'cancelled', 'teste');
  reset role;
  if (select status from app.sp_strategies where id = est) <> 'cancelled' then raise exception 'C2 exclusao do objetivo'; end if;
  ok := ok || ' C1 C2';

  raise exception 'TESTE PLAN_5 CONCLUIDO (nada foi gravado):%', ok;
end $t$;
rollback;
