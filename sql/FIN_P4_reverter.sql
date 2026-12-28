-- Gerado por sql/gerar_fin_p4.py. Não editar à mão.
begin;
select cron.unschedule(jobid) from cron.job where jobname = 'v39-fin-reaberto';
do $r$ declare r record; begin
  for r in select def from app.v39_fin_p4_backup loop execute r.def; end loop;
end $r$;
drop function if exists app.v39_fin_donor_list(uuid,uuid);
drop function if exists app.v39_fin_donor_add(uuid,uuid,uuid,numeric);
drop function if exists app.v39_fin_donor_remove(uuid,uuid);
drop function if exists private.v39_fin_period_locked(uuid,date);
drop function if exists private.v39_fin_reopen_remind(uuid);
drop index if exists app.financial_source_batches_source_unique_idx;
create unique index financial_source_batches_source_unique_idx on app.financial_source_batches (source_definition_id, source_entity_id) where status <> 'cancelled';
commit;
