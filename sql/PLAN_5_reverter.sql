-- PLAN_5: REVERTER. Desfaz funções, tabelas e colunas novas. Combinados e registros por GC criados depois se perdem:
-- exporte antes se já houver dado. Aplicar junto com a volta do front PLAN-4.
begin;
create or replace function app.v39_sp_preview(p_church_id uuid, p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_sp_gate(p_church_id);
  if not private.v39_sp_manage(p_church_id) or not exists (select 1 from app.sp_plans where id = p_plan_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  return (
    with ac as (select a.* from app.sp_actions a join app.sp_objectives o on o.id = a.objective_id join app.sp_strategies s on s.id = o.strategy_id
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
      join app.sp_strategies s on s.id = o.strategy_id and s.status = 'active' where o.plan_id = p.id and a.status not in ('done','cancelled') loop
    v_n := v_n + private.v39_sp_avisar(p_church_id, r.id, 'publicado', r.responsible_person_id, 'Planejamento: nova responsabilidade', r.title);
  end loop;
  return jsonb_build_object('situacao', 'published', 'avisos', v_n);
end $f$;

create or replace function private.v39_sp_panel_json(p_church_id uuid, p_plan_id uuid, p_cycle_id uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ob as (select o.* from app.sp_objectives o join app.sp_strategies s on s.id = o.strategy_id and s.status = 'active'
                where o.church_id = p_church_id and o.plan_id = p_plan_id and o.status = 'active'
                and (p_cycle_id is null or o.cycle_id = p_cycle_id)),
  ac as (select a.*, a.status not in ('done','cancelled') and a.due_date < (now() at time zone 'America/Sao_Paulo')::date atrasada
           from app.sp_actions a join ob on ob.id = a.objective_id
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
  end if;
end $f$;

create or replace function private.v39_sp_goal_json(g app.sp_goals) returns jsonb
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
      from app.sp_cycles c where c.plan_id = p.id and c.status <> 'cancelled'), '[]'::jsonb),
    'estrategias', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'titulo', s.title, 'descricao', s.description,
        'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id),
        'podeAcao', p.status <> 'closed' and (v_ger or exists (select 1 from private.v39_sp_my_areas(p_church_id) m
              where p.status = 'published' and m.leader and private.v39_sp_covers(s.id, m.area_type, m.area_id))),
        'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'cicloId', o.cycle_id, 'titulo', o.title, 'descricao', o.description,
        'metas', case when v_full or exists (select 1 from private.v39_sp_my_areas(p_church_id) where leader) then
            coalesce(
              (select jsonb_agg(x) from jsonb_array_elements(coalesce(
                  case when p.status = 'closed' then p.closing_snapshot end,
                  (select c.closing_snapshot from app.sp_cycles c where c.id = o.cycle_id and c.status = 'closed'))->'metas') x
                where x->>'objetivoId' = o.id::text),
              (select jsonb_agg(private.v39_sp_goal_json(g) order by g.created_at) from app.sp_goals g
                where g.objective_id = o.id and g.status = 'active' and p.status <> 'closed'), '[]'::jsonb) else '[]'::jsonb end,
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
                  from app.sp_actions a where a.objective_id = o.id and private.v39_sp_action_ve(p_church_id, a.id)), '[]'::jsonb)) order by o.created_at)
            from app.sp_objectives o where o.strategy_id = s.id and o.status = 'active'), '[]'::jsonb)) order by s.created_at)
      from app.sp_strategies s where s.plan_id = p.id and s.status = 'active'), '[]'::jsonb),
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
    select o.plan_id, o.strategy_id into v_plan_id, v_est from app.sp_objectives o where o.id = v_obj and o.church_id = p_church_id;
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
      insert into app.sp_actions (id, church_id, objective_id, title, description, responsible_person_id, participant_ids, priority, due_date,
        depends_on, expected_result, created_by, updated_by)
      values (v_id, p_church_id, v_obj, t, p->>'descricao', v_resp, private.v39_sp_people(p_church_id, p->'participantes', nullif(p->>'grupoId', '')::uuid), coalesce(p->>'prioridade', 'normal'),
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
    if v_acao is not null then select o.strategy_id into v_est from app.sp_actions x join app.sp_objectives o on o.id = x.objective_id where x.id = v_acao and x.church_id = p_church_id;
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

drop function app.v39_sp_ciclo(uuid,uuid,uuid);
drop function app.v39_sp_ciclo_save(uuid,text,uuid,jsonb);
drop function private.v39_sp_acao_json(uuid,app.sp_actions);
drop function private.v39_sp_alcanca(uuid,uuid);
update app.sp_objectives o set strategy_id = (select s.id from app.sp_strategies s where s.objective_id = o.id
  order by (s.status = 'active') desc, s.created_at, s.id limit 1) where o.strategy_id is null;
update app.sp_cycles set status = 'active' where status = 'draft';
alter table app.sp_cycles drop constraint sp_cycles_status_check;
alter table app.sp_cycles add constraint sp_cycles_status_check check (status in ('active','closed','cancelled'));
drop table app.sp_group_checkins;
drop table app.sp_group_agreements;
alter table app.sp_materials drop column kind, drop column week;
alter table app.sp_actions drop column group_id, drop column repeats_weekly;
alter table app.sp_goals drop column strategy_id;
alter table app.sp_strategies drop column cycle_id, drop column group_request;
notify pgrst, 'reload schema';
commit;
