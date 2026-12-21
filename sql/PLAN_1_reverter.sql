-- Desfaz a PLAN_1. Aborta se já houver planejamento gravado (nada é apagado).
do $r$ declare r record; t text; begin
  if exists (select 1 from app.sp_plans) then raise exception 'PLAN_1: existem planejamentos gravados; nao reverter'; end if;
  perform cron.unschedule('v39_sp_lembretes');
  for r in select p.oid::regprocedure f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('app','private') and p.proname like 'v39\_sp\_%' loop
    execute format('drop function %s cascade', r.f);
  end loop;
  foreach t in array array['sp_notified','sp_history','sp_events','sp_reports','sp_areas','sp_actions','sp_strategies','sp_goal_values',
    'sp_goals','sp_objectives','sp_material_reads','sp_materials','sp_cycles','sp_plans'] loop
    execute format('drop table app.%I', t);
  end loop;
  delete from app.level_permission_defaults where permission_id in (select id from app.permissions where code like 'planning.%');
  delete from app.level_modules where module_code = 'planning';
  delete from app.access_module_functions where module_code = 'planning';
  delete from app.access_modules where code = 'planning';
  delete from app.permissions where code like 'planning.%';
end $r$;
notify pgrst, 'reload schema';
