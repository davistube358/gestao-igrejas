-- CONTA_EXCLUIR_1 · REVERTER (as tabelas ficam: são histórico; exclusões já feitas não voltam)
begin;
select cron.unschedule('v39-igreja-cancelamento');
drop function if exists app.v39_account_deletion_preview();
drop function if exists app.edge_account_delete(uuid,text,boolean);
drop function if exists app.v39_church_subscription_status(uuid);
drop function if exists app.v39_church_subscription_cancel(uuid,text,text);
drop function if exists app.v39_church_subscription_resume(uuid);
drop function if exists private.v39_church_cancel_apply();
drop function if exists private.v39_master_ou_pastor(uuid,uuid);
drop function if exists private.v39_unico_master(uuid);
drop function if exists private.v39_pessoa_com_saude(uuid);
commit;
