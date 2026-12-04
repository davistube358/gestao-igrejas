-- PERFIS_FIM_A_reverter (03/12/2026): desfaz a PERFIS_FIM_A.
-- Volta app.has_permission, private.v39_fin_has e app.v39_my_module_access para as cópias guardadas em private.perfis_fim_a_backup,
-- tira as 59 funções de Módulos e níveis e o padrão por nível que a PERFIS_FIM_A criou, e volta "pronto" e módulos ligados como eram.
-- Se o master já ajustou alguma dessas funções nesta igreja (Módulos e níveis), o reverter para e avisa: reverter apagaria o ajuste.

begin;

do $r$
declare r record; v_lm jsonb; v_ready jsonb;
begin
  if to_regclass('private.perfis_fim_a_backup') is null then raise exception 'PERFIS_FIM_A não está aplicado'; end if;
  if (select count(*) from private.perfis_fim_a_backup where fname like '%(%') <> 3 then raise exception 'PERFIS_FIM_A_reverter: cópia incompleta'; end if;

  create temp table t_pfa on commit drop as
  select permission_id id from app.level_permission_defaults where church_id is null and reason like 'PERFIS_FIM_A%' group by permission_id;
  if (select count(*) from t_pfa) <> 59 then raise exception 'PERFIS_FIM_A_reverter: esperava 59 funções, achei %', (select count(*) from t_pfa); end if;
  if exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
              where d.church_id is not null and coalesce(d.reason, '') not like 'ADIC_1%'
                and d.updated_at > (select min(saved_at) from private.perfis_fim_a_backup))
     or exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                 where d.church_id is null and coalesce(d.reason, '') not like 'PERFIS_FIM_A%')
     or exists (select 1 from app.level_permission_changes c join t_pfa t on t.id = c.permission_id
                 where c.changed_at > (select min(saved_at) from private.perfis_fim_a_backup)) then
    raise exception 'PERFIS_FIM_A_reverter: o master já ajustou alguma dessas funções em Módulos e níveis. Reverter apagaria esse ajuste.';
  end if;

  -- 1. funções como eram (a porta nova do Financeiro sai antes da cópia da regra antiga)
  for r in select * from private.perfis_fim_a_backup where fname like '%(%' order by fname loop
    execute r.def;
  end loop;
  drop function private.v39_fin_has__pfa(uuid, text);

  -- 2. módulos ligados e "pronto" como eram
  select def::jsonb into v_lm from private.perfis_fim_a_backup where fname = 'level_modules';
  update app.level_modules x set enabled = false
   where x.church_id is null and exists (select 1 from jsonb_array_elements(v_lm) e where e->>'level' = x.level_code and e->>'module' = x.module_code);
  select def::jsonb into v_ready from private.perfis_fim_a_backup where fname = 'access_modules_ready';
  update app.access_modules set ready = false where code in (select jsonb_array_elements_text(v_ready));

  -- 3. padrão por nível e funções que a PERFIS_FIM_A criou
  delete from app.level_permission_defaults d using t_pfa t where d.permission_id = t.id and d.church_id is null and d.reason like 'PERFIS_FIM_A%';
  delete from app.access_module_functions f using t_pfa t where f.permission_id = t.id;

  drop table private.perfis_fim_a_backup;
  drop table t_pfa;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_module_functions) = 11 as funcoes_como_antes,
       not exists (select 1 from app.level_permission_defaults where reason like 'PERFIS_FIM_A%') as padrao_removido,
       pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) not like '%PERFIS_FIM_A%' as regra_central_como_antes,
       to_regprocedure('private.v39_fin_has__pfa(uuid,text)') is null as financeiro_como_antes,
       to_regclass('private.perfis_fim_a_backup') is null as copia_removida;
