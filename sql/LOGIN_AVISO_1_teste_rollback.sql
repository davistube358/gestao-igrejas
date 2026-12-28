-- LOGIN_AVISO_1 (teste): nada e gravado.
do $t$
declare v_id uuid; r jsonb;
begin
  execute $ddl$
create or replace function app.edge_login_attempts(p_user_account_id uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'private' as $g$
  select coalesce((select jsonb_build_object('failed', s.failed_attempts, 'lock_count', s.lock_count,
                          'locked_until', case when s.locked_until > now() then s.locked_until end,
                          'permanent', s.blocked_at is not null)
                     from private.auth_login_state s where s.user_account_id = p_user_account_id),
                  jsonb_build_object('failed', 0, 'lock_count', 0, 'locked_until', null, 'permanent', false))
$g$;
  $ddl$;
  execute 'revoke all on function app.edge_login_attempts(uuid) from public, anon, authenticated';
  execute 'grant execute on function app.edge_login_attempts(uuid) to service_role';
  if has_function_privilege('anon', 'app.edge_login_attempts(uuid)', 'execute') or has_function_privilege('authenticated', 'app.edge_login_attempts(uuid)', 'execute') then raise exception 'F1: aberta a anon/authenticated'; end if;
  select id into v_id from app.user_accounts where status = 'active' limit 1;
  delete from private.auth_login_state where user_account_id = v_id;
  r := app.edge_login_attempts(v_id);
  if (r->>'failed')::int <> 0 then raise exception 'F2: %', r; end if;
  perform private.auth_login_register_failure(v_id, 'teste');
  r := app.edge_login_attempts(v_id);
  if (r->>'failed')::int <> 1 or r->>'locked_until' is not null then raise exception 'F3: %', r; end if;
  for i in 2..5 loop perform private.auth_login_register_failure(v_id, 'teste'); end loop;
  r := app.edge_login_attempts(v_id);
  if (r->>'failed')::int <> 5 or r->>'locked_until' is null or (r->>'lock_count')::int <> 1 or (r->>'permanent')::boolean then raise exception 'F4: %', r; end if;
  update private.auth_login_state set locked_until = now() - interval '1 minute' where user_account_id = v_id;
  for i in 1..5 loop perform private.auth_login_register_failure(v_id, 'teste'); end loop;
  r := app.edge_login_attempts(v_id);
  if not (r->>'permanent')::boolean then raise exception 'F5: %', r; end if;
  raise exception 'TESTE LOGIN_AVISO_1 CONCLUIDO (nada foi gravado): tudo ok';
end $t$;
