-- ATEND_WA_1B_reverter (06/12/2026): desfaz a ATEND_WA_1B (agenda da fila do Atendimento WhatsApp).
-- Tira os jobs do cron, a função do tick, a conferência da chave, a configuração e o segredo do Vault.
-- O pg_net NÃO é removido (outras etapas, como o ALERTA_1, podem usar). A ATEND_WA_1 continua aplicada.

begin;

do $r$
begin
  if to_regclass('private.atend_cfg') is null then raise exception 'ATEND_WA_1B não está aplicado'; end if;
  if exists (select 1 from cron.job where jobname = 'v39-atend-fila') then perform cron.unschedule('v39-atend-fila'); end if;
  if exists (select 1 from cron.job where jobname = 'v39-atend-retencao') then perform cron.unschedule('v39-atend-retencao'); end if;
  drop function private.atend_tick();
  drop function app.edge_atend_check_key(text);
  drop table private.atend_cfg;
  delete from vault.secrets where name = 'atend_chave_interna';
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select not exists (select 1 from cron.job where jobname like 'v39-atend%') as jobs_removidos,
       to_regclass('private.atend_cfg') is null as cfg_removida,
       not exists (select 1 from vault.secrets where name = 'atend_chave_interna') as segredo_removido;
