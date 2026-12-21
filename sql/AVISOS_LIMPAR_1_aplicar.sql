-- AVISOS_LIMPAR_1: "Limpar lidas" nos Avisos. So os avisos ja lidos da propria pessoa passam a 'dismissed' (nada e apagado).
do $a$
begin
  create or replace function app.v39_notification_clear_read(p_church_id uuid) returns jsonb
  language plpgsql security definer set search_path = pg_catalog, app as $f$
  declare v_me uuid := app.current_user_account_id(); v_n integer;
  begin
    if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
    update app.notifications set status = 'dismissed', dismissed_at = now()
     where user_account_id = v_me and church_id = p_church_id and status = 'read';
    get diagnostics v_n = row_count;
    return jsonb_build_object('ok', true, 'removidas', v_n);
  end $f$;
  revoke all on function app.v39_notification_clear_read(uuid) from public, anon;
  grant execute on function app.v39_notification_clear_read(uuid) to authenticated;
end $a$;
notify pgrst, 'reload schema';
