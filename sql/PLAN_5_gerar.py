"""Gera PLAN_5_aplicar / _teste_rollback / _reverter a partir do corpo, dos casos e das funções já publicadas."""
import re, pathlib

D = pathlib.Path(__file__).parent
ler = lambda n: (D / n).read_text(encoding="utf-8")


def funcao(arquivo, nome):
    m = re.search(r"create (?:or replace )?function " + re.escape(nome) + r"\(.*?as \$f\$.*?\$f\$;", ler(arquivo), re.S)
    f = m.group(0)
    return f if f.startswith("create or replace") else f.replace("create function", "create or replace function", 1)


def trocar(f, antes, depois):
    assert f.count(antes) == 1, (antes, f.count(antes))
    return f.replace(antes, depois)


preview = funcao("PLAN_2_aplicar.sql", "app.v39_sp_preview")
publish = funcao("PLAN_2_aplicar.sql", "app.v39_sp_publish")
panel = funcao("PLAN_2_aplicar.sql", "private.v39_sp_panel_json")
status = funcao("PLAN_3_aplicar.sql", "app.v39_sp_status")
goal = funcao("PLAN_1_aplicar.sql", "private.v39_sp_goal_json")
plan = funcao("PLAN_2_aplicar.sql", "app.v39_sp_plan")
save = funcao("PLAN_2_aplicar.sql", "app.v39_sp_save")
originais = [preview, publish, panel, status, goal, plan, save]

# tela: estratégia -> o objetivo que ela atende, com as metas e ações DESTA estratégia
plan = trocar(plan, "where c.plan_id = p.id and c.status <> 'cancelled'), '[]'::jsonb),",
              "where c.plan_id = p.id and c.status <> 'cancelled' and (v_ger or c.status <> 'draft')), '[]'::jsonb),\n"
              "    'objetivos', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'titulo', o.title, 'descricao', o.description) order by o.created_at)\n"
              "      from app.sp_objectives o where o.plan_id = p.id and o.status = 'active'), '[]'::jsonb),")
plan = trocar(plan, "'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id),\n",
              "'areas', private.v39_sp_areas_json(p_church_id, 'strategy', s.id), 'cicloId', s.cycle_id, 'objetivoId', s.objective_id, 'pedido', s.group_request,\n")
plan = trocar(plan, "'cicloId', o.cycle_id,", "'cicloId', s.cycle_id,")
plan = trocar(plan, "(select c.closing_snapshot from app.sp_cycles c where c.id = o.cycle_id and c.status = 'closed'))->'metas') x\n                where x->>'objetivoId' = o.id::text),",
              "(select c.closing_snapshot from app.sp_cycles c where c.id = s.cycle_id and c.status = 'closed'))->'metas') x\n"
              "                where x->>'objetivoId' = o.id::text and coalesce(x->>'estrategiaId', s.id::text) = s.id::text),")
plan = trocar(plan, "where g.objective_id = o.id and g.status = 'active' and p.status <> 'closed'),",
              "where g.objective_id = o.id and g.strategy_id = s.id and g.status = 'active' and p.status <> 'closed'),")
plan = trocar(plan, "'dependeDe', a.depends_on,", "'dependeDe', a.depends_on, 'grupoId', a.group_id, 'semanal', a.repeats_weekly,")
plan = trocar(plan, "where a.objective_id = o.id and private.v39_sp_action_ve(p_church_id, a.id)),",
              "where a.objective_id = o.id and a.strategy_id = s.id and private.v39_sp_action_ve(p_church_id, a.id)),")
plan = trocar(plan, "from app.sp_objectives o where o.strategy_id = s.id and o.status = 'active'),",
              "from app.sp_objectives o where o.id = s.objective_id and o.status = 'active'),")
plan = trocar(plan, "where s.plan_id = p.id and s.status = 'active'), '[]'::jsonb),",
              "where s.plan_id = p.id and s.status = 'active'\n        and (v_ger or not exists (select 1 from app.sp_cycles c where c.id = s.cycle_id and c.status = 'draft'))), '[]'::jsonb),")

plan = trocar(plan, "'obrigatorio', m.required,", "'obrigatorio', m.required, 'tipo', m.kind, 'semana', m.week,")

# gravação: a ação passa a achar a estratégia por ela mesma, não pelo objetivo
save = trocar(save, "select o.plan_id, o.strategy_id into v_plan_id, v_est from app.sp_objectives o where o.id = v_obj and o.church_id = p_church_id;",
              "select o.plan_id into v_plan_id from app.sp_objectives o where o.id = v_obj and o.church_id = p_church_id;\n"
              "    v_est := coalesce((select strategy_id from app.sp_actions where id = p_id and church_id = p_church_id), nullif(p->>'estrategiaId', '')::uuid);\n"
              "    if not exists (select 1 from app.sp_strategies where id = v_est and church_id = p_church_id and plan_id = v_plan_id and objective_id = v_obj) then\n"
              "      perform app.raise_domain_error('STRATEGY_INVALID', 'Escolha a estrategia da acao'); end if;")
save = trocar(save, "insert into app.sp_actions (id, church_id, objective_id, title,", "insert into app.sp_actions (id, church_id, objective_id, strategy_id, title,")
save = trocar(save, "values (v_id, p_church_id, v_obj, t, p->>'descricao', v_resp,", "values (v_id, p_church_id, v_obj, v_est, t, p->>'descricao', v_resp,")
save = trocar(save, "select o.strategy_id into v_est from app.sp_actions x join app.sp_objectives o on o.id = x.objective_id where x.id = v_acao and x.church_id = p_church_id;",
              "select x.strategy_id into v_est from app.sp_actions x where x.id = v_acao and x.church_id = p_church_id;")

preview = trocar(preview, "join app.sp_strategies s on s.id = o.strategy_id\n", "join app.sp_strategies s on s.id = a.strategy_id\n")
publish = trocar(publish, "join app.sp_strategies s on s.id = o.strategy_id and s.status = 'active' where",
                 "join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active' where")
panel = trocar(panel, "select o.* from app.sp_objectives o join app.sp_strategies s on s.id = o.strategy_id and s.status = 'active'\n",
               "select o.* from app.sp_objectives o\n")
panel = trocar(panel, "and (p_cycle_id is null or o.cycle_id = p_cycle_id)),",
               "and (p_cycle_id is null or exists (select 1 from app.sp_strategies s where s.objective_id = o.id and s.cycle_id = p_cycle_id and s.status = 'active'))),")
panel = trocar(panel, "from app.sp_actions a join ob on ob.id = a.objective_id\n",
               "from app.sp_actions a join ob on ob.id = a.objective_id\n           join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active' and (p_cycle_id is null or s.cycle_id = p_cycle_id)\n")
panel = trocar(panel, "where g.status = 'active'), '[]'::jsonb),",
               "where g.status = 'active' and exists (select 1 from app.sp_strategies s where s.id = g.strategy_id and s.status = 'active'\n                and (p_cycle_id is null or s.cycle_id = p_cycle_id))), '[]'::jsonb),")
status = trocar(status, "       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);\n  end if;\nend $f$;",
                """       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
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
end $f$;""")
goal = trocar(goal, "'objetivoId', g.objective_id,", "'objetivoId', g.objective_id, 'estrategiaId', g.strategy_id,")
goal = trocar(goal, "left join app.sp_cycles c on c.id = o.cycle_id where",
              "left join app.sp_cycles c on c.id = coalesce((select s.cycle_id from app.sp_strategies s where s.id = g.strategy_id), o.cycle_id) where")

apoio = """-- ───────── apoio ─────────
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
"""

corpo = ler("PLAN_5_corpo.sql.tpl").replace("-- ───────── leitura das telas do ciclo", apoio + "\n-- ───────── leitura das telas do ciclo")
trocas = "-- ───────── funções trocadas ─────────\n" + "\n\n".join([preview, publish, panel, status, goal, plan, save])
grants = """do $g$ declare f text; begin
  foreach f in array array['app.v39_sp_ciclo(uuid,uuid,uuid)','app.v39_sp_ciclo_save(uuid,text,uuid,jsonb)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['private.v39_sp_alcanca(uuid,uuid)','private.v39_sp_acao_json(uuid,app.sp_actions)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $g$;"""
tudo = f"{corpo}\n{trocas}\n\n{grants}\n\nnotify pgrst, 'reload schema';\n"

(D / "PLAN_5_aplicar.sql").write_text(f"-- PLAN_5: APLICAR (tudo ou nada). Rode antes o teste com rollback.\nbegin;\n{tudo}commit;\n", encoding="utf-8", newline="\n")
(D / "PLAN_5_teste_rollback.sql").write_text(
    f"-- PLAN_5: teste com rollback (gerado: aplicar + casos). Termina em exceção; nada é gravado.\nbegin;\n{tudo}\n{ler('PLAN_5_casos.sql.tpl')}rollback;\n",
    encoding="utf-8", newline="\n")

reverter = """-- PLAN_5: REVERTER. Desfaz funções, tabelas e colunas novas. Combinados e registros por GC criados depois se perdem:
-- exporte antes se já houver dado. Aplicar junto com a volta do front PLAN-4.
begin;
""" + "\n\n".join(originais) + """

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
"""
(D / "PLAN_5_reverter.sql").write_text(reverter, encoding="utf-8", newline="\n")
print("ok")
