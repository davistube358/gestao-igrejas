-- GAB_1 · reverter. Só antes de haver dado próprio do Gabinete: aborta se alguma igreja já virou ou se existe registro
-- que não seja cópia do Instituto. A agenda do Instituto (origem) não é tocada. As permissões novas ficam inativas
-- (exceções de ficha e padrões não são apagados). Rodar o arquivo inteiro de uma vez.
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
end $r$;
