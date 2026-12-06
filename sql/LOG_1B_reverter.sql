-- LOG_1B reverter: volta app.edge_login_register_failure à versão anterior (só o bloqueio).
-- Os registros login_falhou já gravados ficam (a limpeza de 90 dias apaga com o tempo).
create or replace function app.edge_login_register_failure(p_user_account_id uuid, p_request_fingerprint text default null)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$ select private.auth_login_register_failure(p_user_account_id, p_request_fingerprint) $function$;

comment on function app.edge_login_register_failure(uuid, text) is null;
