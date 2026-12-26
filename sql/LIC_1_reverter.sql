-- Só antes da LIC_2. Apaga as tabelas novas (inclui o registro do painel): usar apenas se a LIC_1 não tiver dados de venda.
begin;
drop function app.v39_plat_licenca_salvar(uuid, text, text, date, int, int, text[], text), app.v39_plat_licencas(), app.v39_minha_licenca(uuid);
drop function private.v39_plat_need(), private.v39_lic_escrita(uuid), private.v39_lic_permite(uuid, text), private.v39_lic_modulo(uuid, text), private.v39_lic_estado(uuid);
do $g$ begin if exists (select 1 from private.plat_purchases) then raise exception 'HA COMPRAS GRAVADAS: nao reverter'; end if; end $g$;
drop table private.plat_events, private.plat_purchases, private.plat_license_modules, private.plat_licenses, private.plat_plan_modules,
  private.plat_plans, private.plat_module_map, private.plat_module_deps, private.plat_modules, private.plat_admins;
drop function private.plat_events_imutavel();
commit;
