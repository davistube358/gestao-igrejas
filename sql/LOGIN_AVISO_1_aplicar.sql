-- LOGIN_AVISO_1: a Edge auth passa a saber quantas senhas erradas faltam para bloquear e ate quando. So leitura.
create or replace function app.edge_login_attempts(p_user_account_id uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'private' as $f$
  select coalesce((select jsonb_build_object('failed', s.failed_attempts, 'lock_count', s.lock_count,
                          'locked_until', case when s.locked_until > now() then s.locked_until end,
                          'permanent', s.blocked_at is not null)
                     from private.auth_login_state s where s.user_account_id = p_user_account_id),
                  jsonb_build_object('failed', 0, 'lock_count', 0, 'locked_until', null, 'permanent', false))
$f$;
revoke all on function app.edge_login_attempts(uuid) from public, anon, authenticated;
grant execute on function app.edge_login_attempts(uuid) to service_role;
notify pgrst, 'reload schema';
