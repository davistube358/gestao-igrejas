-- TESTE AVISOS_LIMPAR_1 (rollback: termina em excecao, nada e gravado)
do $t$
declare v_ch uuid; v_ua uuid; v_au uuid; v_out uuid; v_r jsonb; v_l jsonb; v_n int; v_antes int;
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

  select a.church_id, u.id, u.auth_user_id into v_ch, v_ua, v_au
    from app.church_user_access a join app.user_accounts u on u.id = a.user_account_id
   where a.status = 'active' and u.status = 'active' and u.auth_user_id is not null limit 1;
  select u.id into v_out from app.user_accounts u where u.id <> v_ua limit 1;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status, read_at)
  values (v_ch, v_ua,  'teste', 'T lida',  'x', 'normal', 'read',   now()),
         (v_ch, v_ua,  'teste', 'T nova',  'x', 'normal', 'unread', null),
         (v_ch, v_out, 'teste', 'T outro', 'x', 'normal', 'read',   now());
  select count(*) into v_antes from app.notifications;

  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  set local role authenticated;
  v_r := app.v39_notification_clear_read(v_ch);
  v_l := app.v39_my_notifications(v_ch, 100);
  begin
    perform app.v39_notification_clear_read(gen_random_uuid());
    raise exception 'T4 falhou: limpou em igreja sem acesso';
  exception when others then if sqlerrm like 'T4 %' then raise; end if; end;
  reset role;

  if (v_r->>'removidas')::int < 1 then raise exception 'T1 falhou: %', v_r; end if;
  if exists (select 1 from jsonb_array_elements(v_l->'itens') i where i->>'status' = 'read') then raise exception 'T2 falhou: lida ainda na lista'; end if;
  if not exists (select 1 from app.notifications where user_account_id = v_ua and title = 'T nova' and status = 'unread') then raise exception 'T3 falhou: nao lida mudou'; end if;
  if not exists (select 1 from app.notifications where user_account_id = v_out and title = 'T outro' and status = 'read') then raise exception 'T5 falhou: mexeu em outra pessoa'; end if;
  select count(*) into v_n from app.notifications; if v_n <> v_antes then raise exception 'T6 falhou: linha apagada'; end if;
  if has_function_privilege('anon', 'app.v39_notification_clear_read(uuid)', 'execute') then raise exception 'T7 falhou: anon executa'; end if;
  raise exception 'TESTE AVISOS_LIMPAR_1 CONCLUIDO (nada foi gravado): T1-T7 ok, removidas %', v_r->>'removidas';
end $t$;
