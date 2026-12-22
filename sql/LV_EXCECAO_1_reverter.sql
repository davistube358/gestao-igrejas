-- LV_EXCECAO_1 · REVERTER. A tabela e a coluna ficam (nada é apagado); as regras deixam de valer.
begin;
do $r$ declare r record; begin
  for r in select def from private.lvexc1_backup loop execute r.def; end loop;
end $r$;
drop trigger life_home_assignments_lv_excecao on app.life_home_assignments;
drop trigger life_home_assignments_lv_excecao_aviso on app.life_home_assignments;
drop trigger life_home_journeys_lv_excecao on app.life_home_journeys;
drop function app.v39_lv_excecao_get(uuid, uuid), app.v39_lv_excecao_set(uuid, uuid, uuid, boolean, date, text);
notify pgrst, 'reload schema';
commit;
