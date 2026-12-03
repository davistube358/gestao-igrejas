-- =====================================================================
-- LV_VISITA_1 · REVERTER (só se precisar desfazer o LV_VISITA_1)
--   Volta v39_save_life_home e a leitura do Lar de Vida como estavam (com o LV_PERM_1), tira o job e as RPCs novas.
--   Nada é apagado: as colunas novas (visitas, jornadas, configurações) ficam com o que já foi gravado, sem uso;
--   a tabela de avisos fica guardada como app.life_home_visit_alerts_revertido, sem acesso.
--   Depois de reverter, o LV_VISITA_1 não pode ser aplicado de novo sem ajuste (as colunas já existem).
-- =====================================================================
begin;
do $r$
declare v_def text;
begin
  if to_regclass('private.lvvisita1_backup') is null then
    raise exception 'LV_VISITA_1 REVERTER ABORTADO: LV_VISITA_1 nao esta aplicado';
  end if;
  if exists (select 1 from cron.job where jobname = 'v39-lv-avisos') then perform cron.unschedule('v39-lv-avisos'); end if;

  select def into v_def from private.lvvisita1_backup where fn = 'app.v39_save_life_home';
  execute v_def;
  select def into v_def from private.lvvisita1_backup where fn = 'private.v39_list_life_home__d5raw';
  execute v_def;

  drop function app.v39_lv_registrar_visita(uuid, uuid, jsonb);
  drop function app.v39_lv_combinar(uuid, uuid, jsonb);
  drop function app.v39_lv_endereco_geo(uuid, uuid);
  drop function app.edge_lv_geo_salvar(uuid, numeric, numeric, text);
  drop function app.v39_lv_relatorio(uuid, date, date);
  drop function private.v39_lv_avisar();
  drop function private.v39_lv_visita_json(app.life_home_visits);
  drop function private.v39_lv_inconsistencias(app.life_home_visits);
  drop function private.v39_lv_pode_registrar(uuid, uuid);
  drop function private.v39_lv_prevista(uuid);
  drop function private.v39_lv_classificar_local(integer, integer, integer);
  drop function private.v39_lv_distancia_m(numeric, numeric, numeric, numeric);
  drop function private.v39_lv_hoje();

  alter table app.life_home_visit_alerts rename to life_home_visit_alerts_revertido;
  alter table private.lvvisita1_backup rename to lvvisita1_backup_revertido;
end
$r$;
commit;
