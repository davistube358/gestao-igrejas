begin;
-- SENHA_BANCO_1 (23/12/2026): limite de tentativas, troca obrigatoria e conta suspensa conferidas no banco.
--   So as chamadas RPC sao barradas: a leitura das tabelas no login continua, e a troca de senha vai pela Edge (service_role).

create table if not exists private.auth_rate_hits (bucket text not null, at timestamptz not null default now());
create index if not exists auth_rate_hits_ix on private.auth_rate_hits (bucket, at);

-- true = dentro do limite. p_hit = registra esta tentativa (quando dentro do limite).
create or replace function app.edge_rate_check(p_bucket text, p_max int, p_window int, p_hit boolean)
returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'private' as $f$
declare v_n int;
begin
  if p_bucket is null or length(p_bucket) > 200 or p_max < 1 or p_window < 1 or p_window > 86400 then return true; end if;
  perform pg_advisory_xact_lock(hashtextextended('rate:' || p_bucket, 0));
  delete from private.auth_rate_hits where bucket = p_bucket and at < now() - interval '1 day';
  select count(*) into v_n from private.auth_rate_hits where bucket = p_bucket and at > now() - make_interval(secs => p_window);
  if v_n >= p_max then return false; end if;
  if p_hit then insert into private.auth_rate_hits (bucket) values (p_bucket); end if;
  return true;
end $f$;
revoke all on function app.edge_rate_check(text, int, int, boolean) from public, anon, authenticated;
grant execute on function app.edge_rate_check(text, int, int, boolean) to service_role;

create or replace function private.v39_conta_barrada() returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select coalesce(current_setting('request.path', true), '') like '%/rpc/%'
     and exists (select 1 from app.user_accounts where auth_user_id = auth.uid() and (must_change_password or suspended_at is not null))
$f$;
revoke all on function private.v39_conta_barrada() from public, anon, authenticated;

create or replace function app.current_user_account_id() returns uuid
language sql stable security definer set search_path to 'app', 'auth', 'public' as $f$
  select ua.id from app.user_accounts ua where ua.auth_user_id = auth.uid() and not private.v39_conta_barrada() limit 1
$f$;
create or replace function private.current_app_user_account_id() returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select ua.id from app.user_accounts ua where ua.auth_user_id = auth.uid() and not private.v39_conta_barrada() order by ua.id limit 1
$f$;
create or replace function private.current_financial_user_account_id() returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select id from app.user_accounts where auth_user_id = auth.uid() and status = 'active' and not private.v39_conta_barrada() order by id limit 1
$f$;
create or replace function private.current_person_id() returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select ua.person_id from app.user_accounts ua where ua.auth_user_id = auth.uid() and not private.v39_conta_barrada() order by ua.id limit 1
$f$;
create or replace function private.v39_fin_me() returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select ua.id from app.user_accounts ua
   where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and not private.v39_conta_barrada() limit 1
$f$;
create or replace function private.v39_trn_me() returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select ua.id from app.user_accounts ua
   where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and not private.v39_conta_barrada() limit 1
$f$;
create or replace function private.v39_mural_me(p_church_id uuid, out account_id uuid, out person_id uuid, out gestor boolean)
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth', 'private' as $f$
  select ua.id, ua.person_id, private.has_active_profile_in_church(p_church_id, array['master','pastor'])
    from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
   where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null
     and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now()) and not private.v39_conta_barrada()
   limit 1
$f$;
create or replace function private.has_active_church_access(p_church_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select exists (select 1 from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where ua.auth_user_id = auth.uid() and cua.church_id = p_church_id and cua.status = 'active'
       and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null
       and (cua.ended_at is null or cua.ended_at > now())) and not private.v39_conta_barrada()
$f$;
create or replace function private.has_active_profile_in_church(p_church_id uuid, p_profile_codes text[]) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select exists (select 1
    from app.user_profile_assignments upa
    join app.church_user_access cua on cua.id = upa.church_user_access_id
    join app.user_accounts ua on ua.id = cua.user_account_id
    join app.access_profiles ap on ap.id = upa.profile_id
   where ua.auth_user_id = auth.uid() and cua.church_id = p_church_id and cua.status = 'active'
     and lower(ap.code) = any(p_profile_codes) and ap.is_active
     and (upa.valid_from is null or upa.valid_from <= now())
     and (upa.valid_until is null or upa.valid_until > now())) and not private.v39_conta_barrada()
$f$;
create or replace function app.v39_has_church_access(p_church_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select exists (select 1 from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
    where cua.church_id = p_church_id and ua.auth_user_id = auth.uid()
      and ua.status = 'active' and cua.status = 'active'
      and (cua.started_at is null or cua.started_at <= now())
      and (cua.ended_at is null or cua.ended_at > now())) and not private.v39_conta_barrada()
$f$;

-- senha temporaria vale 72h; quem pediu o link de recuperacao depois dela nao e barrado
create or replace function private.v39_senha_temp_vencida(p_user_account_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
  select coalesce((select ua.must_change_password and ua.password_reset_at < now() - interval '72 hours'
                          and (u.recovery_sent_at is null or u.recovery_sent_at < ua.password_reset_at)
                     from app.user_accounts ua join auth.users u on u.id = ua.auth_user_id
                    where ua.id = p_user_account_id), false)
$f$;
revoke all on function private.v39_senha_temp_vencida(uuid) from public, anon, authenticated;

-- edge_login_precheck passa a devolver temp_expired (troca so o trecho; o resto da funcao fica como esta)
do $p$
declare d text := pg_get_functiondef('app.edge_login_precheck(text)'::regprocedure);
  alvo text := '''login_email'', v_email, ''must_change_password'', v_ua.must_change_password);';
begin
  if position('temp_expired' in d) > 0 then return; end if;
  if position(alvo in d) = 0 then raise exception 'SENHA_BANCO_1: trecho nao encontrado em edge_login_precheck'; end if;
  execute replace(d, alvo, left(alvo, length(alvo) - 2) || ', ''temp_expired'', private.v39_senha_temp_vencida(v_ua.id));');
end $p$;

-- bloqueio: 5 erros = 10 minutos; mais 5 erros sem entrar = bloqueada ate o Master liberar ou a senha ser trocada
alter table private.auth_login_state add column if not exists lock_count smallint not null default 0;
alter table private.auth_login_state add column if not exists blocked_at timestamptz;

create or replace function private.auth_login_register_failure(p_user_account_id uuid, p_request_fingerprint text default null::text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'private' as $f$
declare v_n int;
begin
  insert into private.auth_login_state(user_account_id, failed_attempts, last_failed_at, updated_at)
  values (p_user_account_id, 1, now(), now())
  on conflict (user_account_id) do update set
    -- passados os 10 minutos comeca uma rodada nova de 5 (senao 1 erro ja bloquearia de vez)
    failed_attempts = case when private.auth_login_state.locked_until <= now() then 1 else least(private.auth_login_state.failed_attempts + 1, 5) end,
    locked_until = case when private.auth_login_state.locked_until <= now() then null else private.auth_login_state.locked_until end,
    last_failed_at = now(), updated_at = now()
  returning failed_attempts into v_n;
  if v_n >= 5 then
    update private.auth_login_state
       set lock_count = lock_count + case when locked_until is null or locked_until <= now() then 1 else 0 end,
           locked_until = case when locked_until > now() then locked_until else now() + interval '10 minutes' end
     where user_account_id = p_user_account_id;
    update private.auth_login_state set blocked_at = coalesce(blocked_at, now())
     where user_account_id = p_user_account_id and lock_count >= 2;
  end if;
  insert into private.auth_login_events(user_account_id, event_type, request_fingerprint)
  values (p_user_account_id, 'failure', p_request_fingerprint);
end $f$;

create or replace function private.auth_login_register_success(p_user_account_id uuid, p_request_fingerprint text default null::text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'private' as $f$
begin
  insert into private.auth_login_state(user_account_id, failed_attempts, locked_until, last_success_at, updated_at)
  values (p_user_account_id, 0, null, now(), now())
  on conflict (user_account_id) do update set failed_attempts = 0, locked_until = null, lock_count = 0, blocked_at = null,
    last_success_at = now(), updated_at = now();
  insert into private.auth_login_events(user_account_id, event_type, request_fingerprint)
  values (p_user_account_id, 'success', p_request_fingerprint);
end $f$;

-- senha trocada (recuperacao, senha temporaria do Master ou troca na conta) desbloqueia
create or replace function private.v39_senha_trocada_desbloqueia() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  begin
    update private.auth_login_state s set failed_attempts = 0, locked_until = null, lock_count = 0, blocked_at = null, updated_at = now()
      from app.user_accounts ua where ua.auth_user_id = new.id and s.user_account_id = ua.id;
  exception when others then null;   -- nunca impede a troca de senha
  end;
  return new;
end $f$;
revoke all on function private.v39_senha_trocada_desbloqueia() from public, anon, authenticated;
drop trigger if exists v39_senha_desbloqueia on auth.users;
create trigger v39_senha_desbloqueia after update of encrypted_password on auth.users
  for each row when (old.encrypted_password is distinct from new.encrypted_password)
  execute function private.v39_senha_trocada_desbloqueia();

create or replace function app.v39_user_lock_get(p_church_id uuid, p_user_account_id uuid) returns boolean
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  if app.current_user_account_id() is null or not private.v32_has_master_profile(app.current_user_account_id(), p_church_id)
     or not exists (select 1 from app.church_user_access where church_id = p_church_id and user_account_id = p_user_account_id) then
    return false;
  end if;
  return exists (select 1 from private.auth_login_state where user_account_id = p_user_account_id and blocked_at is not null);
end $f$;

create or replace function app.v39_user_unlock(p_church_id uuid, p_user_account_id uuid) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or not private.v32_has_master_profile(v_me, p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master libera a conta');
  end if;
  if not exists (select 1 from app.church_user_access where church_id = p_church_id and user_account_id = p_user_account_id) then
    perform app.raise_domain_error('USER_ACCESS_NOT_FOUND', 'Acesso nao encontrado nesta igreja');
  end if;
  update private.auth_login_state set failed_attempts = 0, locked_until = null, lock_count = 0, blocked_at = null, updated_at = now()
   where user_account_id = p_user_account_id;
  perform private.v39_audit_log(p_church_id, 'authorization', 'user_unlocked', 'app', 'user_accounts', p_user_account_id::text,
                                null, 'standard', 'success', null, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function app.v39_user_lock_get(uuid, uuid) from public, anon;
revoke all on function app.v39_user_unlock(uuid, uuid) from public, anon;
grant execute on function app.v39_user_lock_get(uuid, uuid) to authenticated;
grant execute on function app.v39_user_unlock(uuid, uuid) to authenticated;

do $p$
declare d text := pg_get_functiondef('app.edge_login_precheck(text)'::regprocedure);
  alvo text := 'select s.locked_until into v_locked from private.auth_login_state s where s.user_account_id = v_ua.id;';
begin
  if position('permanent' in d) > 0 then return; end if;
  if position(alvo in d) = 0 then raise exception 'SENHA_BANCO_1: trecho do bloqueio nao encontrado'; end if;
  execute replace(d, alvo, $n$if exists (select 1 from private.auth_login_state s where s.user_account_id = v_ua.id and s.blocked_at is not null) then
        insert into private.auth_login_events(user_account_id, event_type) values (v_ua.id, 'locked');
        return jsonb_build_object('state', 'locked', 'permanent', true, 'user_account_id', v_ua.id);
      end if;
      $n$ || alvo);
end $p$;

do $t$
declare v_ua uuid; v_auth uuid; v_church uuid := 'dec0de00-0000-4000-8000-000000000001'; v_m uuid; v_mauth uuid;
begin
  select id, auth_user_id into v_ua, v_auth from app.user_accounts where username = 'demo.juliana';
  if v_ua is null then raise exception 'PRE: sem usuario demo'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  perform set_config('request.path', '/rpc/x', true);
  if app.current_user_account_id() is distinct from v_ua then raise exception 'T1 normal'; end if;
  update app.user_accounts set must_change_password = true, password_reset_at = now() where id = v_ua;
  if app.current_user_account_id() is not null or private.v39_fin_me() is not null or app.v39_has_church_access(v_church)
     or private.has_active_church_access(v_church) or private.current_person_id() is not null then raise exception 'T2 troca pendente passou'; end if;
  begin perform app.assert_church_access(v_church); raise exception 'T3 passou'; exception when insufficient_privilege then null; end;
  perform set_config('request.path', '/user_accounts', true);
  if app.current_user_account_id() is distinct from v_ua then raise exception 'T4 leitura de tabela barrada'; end if;
  if (app.edge_login_precheck('demo.juliana')->>'temp_expired')::boolean then raise exception 'T5 temp nova vencida'; end if;
  update app.user_accounts set password_reset_at = now() - interval '4 days' where id = v_ua;
  if not (app.edge_login_precheck('demo.juliana')->>'temp_expired')::boolean then raise exception 'T6 temp velha valendo'; end if;
  update auth.users set recovery_sent_at = now() where id = v_auth;
  if (app.edge_login_precheck('demo.juliana')->>'temp_expired')::boolean then raise exception 'T7 recuperacao barrada'; end if;
  update app.user_accounts set must_change_password = false, status = 'suspended', suspended_at = now() where id = v_ua;
  perform set_config('request.path', '/rpc/x', true);
  if app.current_user_account_id() is not null then raise exception 'T8 suspensa passou'; end if;
  update app.user_accounts set status = 'active', suspended_at = null where id = v_ua;
  if app.current_user_account_id() is distinct from v_ua then raise exception 'T9 nao voltou'; end if;
  if not (app.edge_rate_check('t:1', 2, 60, true) and app.edge_rate_check('t:1', 2, 60, true)) or app.edge_rate_check('t:1', 2, 60, true)
     then raise exception 'T10 limite'; end if;
  if not app.edge_rate_check('t:2', 2, 60, false) then raise exception 'T11 outro bucket'; end if;
  if has_function_privilege('authenticated', 'app.edge_rate_check(text,int,int,boolean)', 'execute')
     or has_function_privilege('anon', 'app.edge_rate_check(text,int,int,boolean)', 'execute') then raise exception 'T12 grant'; end if;
  update private.auth_login_state set failed_attempts = 0, locked_until = null, lock_count = 0, blocked_at = null where user_account_id = v_ua;
  for i in 1..5 loop perform private.auth_login_register_failure(v_ua, 'teste'); end loop;
  if app.edge_login_precheck('demo.juliana')->>'state' <> 'locked' or app.edge_login_precheck('demo.juliana')->>'permanent' is not null then raise exception 'T13 primeiro bloqueio'; end if;
  update private.auth_login_state set locked_until = now() - interval '1 second' where user_account_id = v_ua;
  if app.edge_login_precheck('demo.juliana')->>'state' = 'locked' then raise exception 'T14 nao liberou apos 10 min'; end if;
  perform private.auth_login_register_failure(v_ua, 'teste');
  if app.edge_login_precheck('demo.juliana')->>'state' = 'locked' then raise exception 'T14b 1 erro apos a espera bloqueou'; end if;
  for i in 1..4 loop perform private.auth_login_register_failure(v_ua, 'teste'); end loop;
  update private.auth_login_state set locked_until = now() - interval '1 second' where user_account_id = v_ua;
  if app.edge_login_precheck('demo.juliana')->>'permanent' is distinct from 'true' then raise exception 'T15 segundo bloqueio'; end if;
  update auth.users set encrypted_password = coalesce(encrypted_password, '') || 'x' where id = v_auth;
  if exists (select 1 from private.auth_login_state where user_account_id = v_ua and blocked_at is not null) then raise exception 'T16 troca de senha nao liberou'; end if;
  update private.auth_login_state set blocked_at = now() where user_account_id = v_ua;
  begin perform app.v39_user_unlock(v_church, v_ua); raise exception 'T17 lider liberou'; exception when others then if sqlerrm like 'T17%' then raise; end if; end;
  select id, auth_user_id into v_m, v_mauth from app.user_accounts where username = 'teste.lider';
  perform set_config('request.jwt.claims', json_build_object('sub', v_mauth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_mauth::text, true);
  if not app.v39_user_lock_get(v_church, v_ua) then raise exception 'T18 master nao ve'; end if;
  perform app.v39_user_unlock(v_church, v_ua);
  if app.v39_user_lock_get(v_church, v_ua) then raise exception 'T19 nao liberou'; end if;
  raise exception 'TESTE SENHA_BANCO_1 CONCLUIDO (nada foi gravado): T1-T19 PASS';
end $t$;
rollback;
