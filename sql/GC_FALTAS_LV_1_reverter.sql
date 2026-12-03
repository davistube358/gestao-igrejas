-- =====================================================================
-- GC_FALTAS_LV_1 · REVERTER (só se precisar desfazer o GC_FALTAS_LV_1)
--   Remove o job e as RPCs, volta a janela de 4h e a origem antiga (jornadas já criadas ficam); tabelas guardadas com sufixo _revertido.
-- =====================================================================
begin;
do $r$
declare v_def text; v_con text;
begin
  if to_regclass('private.gc_faltas_lv1_backup') is null then
    raise exception 'GC_FALTAS_LV_1 REVERTER ABORTADO: GC_FALTAS_LV_1 nao esta aplicado';
  end if;
  if exists (select 1 from cron.job where jobname = 'v39-gc-ciclo') then perform cron.unschedule('v39-gc-ciclo'); end if;

  select def into v_def from private.gc_faltas_lv1_backup where fn = 'private.v39_gc_janela';
  execute v_def;

  drop function app.v39_gc_absence_contact(uuid, uuid);
  drop function app.v39_gc_absence_reply(uuid, text, text);
  drop function app.v39_gc_absence_list(uuid);
  drop function private.v39_gc_ciclo();
  drop function private.v39_gc_falta_avaliar(uuid);
  drop function private.v39_gc_falta_encaminhar(uuid);
  drop function private.v39_gc_falta_fechar_lv(uuid, text, text, uuid);
  drop function private.v39_gc_falta_avisar_lideres(uuid, text, text, uuid, jsonb);
  drop function private.v39_gc_falta_pode(uuid);
  drop function private.v39_gc_ref_presenca(uuid, uuid);

  /* Origem antiga volta; jornadas já criadas com "gc_absence" ficam (NOT VALID: nada é apagado). */
  alter table app.life_home_journeys drop constraint life_home_journeys_gc_absence_gc_check;
  alter table app.life_home_journeys drop constraint life_home_journeys_source_type_check;
  select substr(fn, length('app.life_home_journeys.') + 1), def into v_con, v_def from private.gc_faltas_lv1_backup
   where fn like 'app.life_home_journeys.%';
  execute format('alter table app.life_home_journeys add constraint %I %s not valid', v_con, v_def);

  /* Tabelas de acompanhamento ficam guardadas (renomeadas), sem acesso. */
  alter table app.gc_absence_followup_events rename to gc_absence_followup_events_revertido;
  alter table app.gc_absence_followups rename to gc_absence_followups_revertido;
  alter table private.gc_faltas_lv1_backup rename to gc_faltas_lv1_backup_revertido;
end
$r$;
commit;
