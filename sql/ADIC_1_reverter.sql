-- ADIC_1_reverter (03/12/2026): desfaz a ADIC_1.
-- Volta app.has_permission, private.v39_pode e app.v39_set_profile_permissions para a cópia guardada em private.adic1_backup,
-- tira as funções novas e volta a tabela de funções por nível a aceitar só os níveis e a Secretaria.
-- Nada é apagado à força: se o master já ajustou algum módulo adicional nesta igreja, o reverter para e avisa.

begin;

do $r$
declare r record; v_n int;
begin
  if to_regclass('private.adic1_backup') is null then raise exception 'ADIC_1 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_defaults where church_id is not null and level_code in ('secretary', 'treasury', 'health_professional'))
     or exists (select 1 from app.level_permission_changes where level_code in ('secretary', 'treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: o master já ajustou módulos adicionais nesta igreja (app.level_permission_changes). Reverter apagaria esse ajuste.';
  end if;
  if exists (select 1 from app.level_permission_defaults where level_code in ('treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: há linhas de Tesouraria ou Profissional de saúde em app.level_permission_defaults';
  end if;
  select count(*) into v_n from private.adic1_backup;
  if v_n <> 3 then raise exception 'ADIC_1_reverter: cópia incompleta (% de 3)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra do adicional, que has_permission usa)
  for r in select * from private.adic1_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_addon_function_set(uuid, text, text, boolean, text);
  drop function app.v39_addon_functions_get(uuid, text);
  drop function private.v39_adic_permite(uuid, text, uuid);

  -- 3. a tabela volta a aceitar só os níveis e a Secretaria
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary'));

  drop table private.adic1_backup;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select to_regprocedure('private.v39_adic_permite(uuid,text,uuid)') is null as regra_removida,
       pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) not like '%v39_adic_permite%' as regra_central_como_antes,
       pg_get_functiondef('app.v39_set_profile_permissions(uuid,text,jsonb,text)'::regprocedure) not like '%ADDON_MOVED%' as tela_antiga_como_antes,
       to_regclass('private.adic1_backup') is null as copia_removida;
