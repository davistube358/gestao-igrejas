-- ACESSO_MOD_2_reverter (03/12/2026): desfaz o ACESSO_MOD_2.
-- Volta as 18 funções para a cópia guardada em private.acesso_mod2_backup, tira as funções e tabelas novas e as 2 permissões novas,
-- e volta os 4 módulos a "próxima etapa".
-- Nada é apagado à força: se o master já mudou alguma função por nível nesta igreja (histórico em app.level_permission_changes),
-- ou se existe exceção na ficha com as permissões novas, o reverter para e avisa.

begin;

do $r$
declare r record; v_n int;
begin
  if to_regclass('private.acesso_mod2_backup') is null then raise exception 'ACESSO_MOD_2 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_changes) or exists (select 1 from app.level_permission_defaults where church_id is not null) then
    raise exception 'ACESSO_MOD_2_reverter: o master já mudou funções por nível (app.level_permission_changes). Reverter apagaria esse histórico.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where p.code in ('people.journey.manage', 'pastoral.schedule')) then
    raise exception 'ACESSO_MOD_2_reverter: há exceção na ficha com as permissões novas (etapas da jornada ou agenda pastoral).';
  end if;
  select count(*) into v_n from private.acesso_mod2_backup;
  if v_n <> 18 then raise exception 'ACESSO_MOD_2_reverter: cópia incompleta (% de 18)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra única, que elas usam)
  for r in select * from private.acesso_mod2_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_level_function_set(uuid, text, text, boolean, text);
  drop function app.v39_level_functions_get(uuid);
  drop function app.v39_my_menu(uuid);
  drop function private.v39_pode(uuid, text);

  -- 3. módulos voltam a "próxima etapa"
  update app.access_modules set ready = false where code in ('cultos', 'pessoas', 'pastoral', 'training');

  -- 4. tabelas novas (só têm o padrão do sistema, conferido acima)
  drop table app.level_permission_changes;
  drop table app.level_permission_defaults;
  drop table app.access_module_functions;

  -- 5. permissões novas (sem uso, conferido acima)
  delete from app.profile_permissions where permission_id in (select id from app.permissions where code in ('people.journey.manage', 'pastoral.schedule'));
  delete from app.permissions where code in ('people.journey.manage', 'pastoral.schedule');

  drop table private.acesso_mod2_backup;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select to_regclass('app.level_permission_defaults') is null as tabela_removida,
       to_regprocedure('private.v39_pode(uuid,text)') is null as regra_removida,
       pg_get_functiondef('app.save_worship_service(uuid,uuid,jsonb,text)'::regprocedure) not like '%v39_pode%' as culto_como_antes,
       (select count(*) from app.access_modules where code in ('cultos', 'pessoas', 'pastoral', 'training') and ready) = 0 as modulos_proxima_etapa;
