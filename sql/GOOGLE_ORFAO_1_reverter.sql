-- GOOGLE_ORFAO_1 · REVERTER (contas ja apagadas pela limpeza nao voltam; eram vazias)
begin;
do $r$ begin
  if exists (select 1 from cron.job where jobname = 'v39-google-orfaos') then perform cron.unschedule('v39-google-orfaos'); end if;
end $r$;
drop function if exists app.v39_limpar_google_orfaos(int);
drop function if exists app.edge_email_google_orfao(text);
commit;
