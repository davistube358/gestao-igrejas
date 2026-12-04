-- INST_PERM_1_reverter (04/12/2026): desfaz a INST_PERM_1.
-- Volta as funções para as cópias em private.inst_perm_1_backup, tira as 39 funções do Instituto de Módulos e níveis e o padrão criado,
-- os 2 módulos adicionais novos, o perfil Professor do Instituto e as 4 funções novas, e volta o módulo Instituto como era.
-- Para e avisa se: o master já ajustou alguma função do Instituto em Módulos e níveis; alguém recebeu o adicional Professor do Instituto;
-- alguma das 4 funções novas foi dada ou bloqueada na ficha de alguém. Vínculos de profissional criados pela agenda depois da aplicação ficam (são dados).
-- Rodar antes de qualquer reverter da PERFIS_FIM_A.

begin;

do $r$
declare r record; v_bk jsonb;
begin
  if to_regclass('private.inst_perm_1_backup') is null then raise exception 'INST_PERM_1 não está aplicado'; end if;
  if (select count(*) from private.inst_perm_1_backup where fname like '%(%') <> 9 then raise exception 'INST_PERM_1_reverter: cópia incompleta'; end if;

  create temp table t_ip on commit drop as
  select permission_id id from app.level_permission_defaults where church_id is null and reason like 'INST_PERM_1: padrão = o perfil de hoje +%' group by permission_id;
  if (select count(*) from t_ip) <> 39 then raise exception 'INST_PERM_1_reverter: esperava 39 funções, achei %', (select count(*) from t_ip); end if;
  if exists (select 1 from app.level_permission_defaults d where d.church_id is not null and d.updated_at > (select min(saved_at) from private.inst_perm_1_backup)
              and (d.permission_id in (select id from t_ip) or d.level_code in ('institute_volunteer', 'institute_teacher')))
     or exists (select 1 from app.level_permission_changes c where c.changed_at > (select min(saved_at) from private.inst_perm_1_backup)
                 and (c.permission_id in (select id from t_ip) or c.level_code in ('institute_volunteer', 'institute_teacher'))) then
    raise exception 'INST_PERM_1_reverter: o master já ajustou funções do Instituto ou os adicionais novos em Módulos e níveis. Reverter apagaria esse ajuste.';
  end if;
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id where ap.code = 'institute_teacher') then
    raise exception 'INST_PERM_1_reverter: há pessoa com o adicional Professor do Instituto. Encerrar com motivo antes de reverter.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where p.code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach')) then
    raise exception 'INST_PERM_1_reverter: alguma função nova foi dada ou bloqueada na ficha de alguém. Conferir antes de reverter.';
  end if;

  -- 1. funções como eram (v39_pode antes de tirar a v39_pode_conta; v39_adicionais por último)
  for r in select * from private.inst_perm_1_backup where fname like '%(%' order by (fname = 'private.v39_pode(uuid,text)') desc, fname loop
    execute r.def;
  end loop;
  drop function private.v39_pode_conta(uuid, uuid, text);
  drop function private.v39_adicionais();

  -- 2. padrão, funções em Módulos e níveis, módulos e perfil novos
  delete from app.level_permission_defaults where church_id is null and reason like 'INST_PERM_1%';
  delete from app.access_module_functions f using t_ip t where f.permission_id = t.id;
  delete from app.access_modules where code in ('institute_volunteer', 'institute_teacher');
  select def::jsonb into v_bk from private.inst_perm_1_backup where fname = 'institute_module';
  update app.access_modules set kind = v_bk->>'kind', ready = (v_bk->>'ready')::boolean where code = 'institute';
  delete from app.access_profiles where code = 'institute_teacher';

  -- 3. regra dos níveis como era
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  execute 'alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check '
          || (select def from private.inst_perm_1_backup where fname = 'level_code_check');

  -- 4. funções novas
  delete from app.permissions where code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach');

  drop table private.inst_perm_1_backup;
  drop table t_ip;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_module_functions) = 70 as funcoes_como_antes,
       not exists (select 1 from app.level_permission_defaults where reason like 'INST_PERM_1%') as padrao_removido,
       to_regprocedure('private.v39_pode_conta(uuid,uuid,text)') is null as regra_como_antes,
       not exists (select 1 from app.access_modules where code in ('institute_volunteer', 'institute_teacher')) as modulos_removidos,
       to_regclass('private.inst_perm_1_backup') is null as copia_removida;
