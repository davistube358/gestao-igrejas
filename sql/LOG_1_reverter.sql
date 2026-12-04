-- =====================================================================
-- LOG_1 · REVERTER (só se precisar desfazer o LOG_1)
--   Tira a limpeza diária e as funções. Nada é apagado: a tabela vira app.v39_app_events_revertido, com o que já foi gravado,
--   sem acesso. Depois de reverter, o LOG_1 pode ser aplicado de novo.
-- =====================================================================
begin;
do $r$
begin
  if to_regclass('app.v39_app_events') is null then
    raise exception 'LOG_1 REVERTER ABORTADO: LOG_1 nao esta aplicado';
  end if;
  if exists (select 1 from cron.job where jobname = 'v39_app_events_limpar') then perform cron.unschedule('v39_app_events_limpar'); end if;
  drop function app.v39_app_events_registrar(uuid, text, text, text, text);
  drop function app.v39_app_events_listar(uuid, integer, text, integer);
  drop function private.v39_app_events_servico(uuid, uuid, text, text, text);
  drop function private.v39_app_events_limpar();
  drop function private.v39_log_limpa(text);
  /* nada é apagado: a tabela fica com o que já foi gravado, sem uso e sem acesso */
  alter table app.v39_app_events rename to v39_app_events_revertido;
  alter index app.v39_app_events_pkey rename to v39_app_events_revertido_pkey;
  alter index app.v39_app_events_church_time_idx rename to v39_app_events_revertido_church_time_idx;
  alter index app.v39_app_events_user_time_idx rename to v39_app_events_revertido_user_time_idx;
  alter sequence app.v39_app_events_id_seq rename to v39_app_events_revertido_id_seq;
end
$r$;
commit;
