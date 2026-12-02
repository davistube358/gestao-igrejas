-- =====================================================================
-- CAD_RECUSA_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   T1 conta de login com pedido só recusado: devolve a conta e o e-mail volta a "não confirmado"
--   T2 com pedido em aberto: não devolve
--   T3 com conta no app: não devolve
--   T4 e-mail sem conta de login / vazio: não devolve
--   T5 grants: só service_role
--   T6 REVERTER: a função sai
-- =====================================================================
begin;
-- APLICAR (identico ao _aplicar, sem begin/commit)
do $g$
begin
  if to_regprocedure('app.edge_signup_reuse_auth(text)') is not null then
    raise exception 'CAD_RECUSA_1 ABORTADO: ja aplicado (app.edge_signup_reuse_auth existe). Nada foi alterado.';
  end if;
end $g$;

create function app.edge_signup_reuse_auth(p_email text) returns uuid
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
declare v_mail text := lower(btrim(coalesce(p_email, ''))); v_id uuid;
begin
  if v_mail = '' then return null; end if;
  select u.id into v_id from auth.users u where lower(u.email::text) = v_mail for update;
  if v_id is null then return null; end if;
  if exists (select 1 from app.user_accounts ua where ua.auth_user_id = v_id) then return null; end if;
  if exists (select 1 from app.access_requests r where r.requested_auth_user_id = v_id
              and r.status in ('pending', 'under_review', 'correction_requested', 'approved')) then return null; end if;
  if not exists (select 1 from app.access_requests r where r.requested_auth_user_id = v_id and r.status in ('rejected', 'cancelled')) then
    return null;   -- conta de login sem pedido recusado/cancelado: não é deste fluxo
  end if;
  update auth.users set email_confirmed_at = null, updated_at = now() where id = v_id;
  return v_id;
end $f$;
revoke all on function app.edge_signup_reuse_auth(text) from public, anon, authenticated;
grant execute on function app.edge_signup_reuse_auth(text) to service_role;

do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_res text := ''; v_au uuid; v_au2 uuid; v_au3 uuid; v_p uuid; v_id uuid;
  v_m text; v_m2 text; v_m3 text; v_ua uuid;
begin
  -- dados de teste (só nesta transação)
  v_au := gen_random_uuid(); v_au2 := gen_random_uuid(); v_au3 := gen_random_uuid();
  v_m := 'recusa1.' || substr(md5(v_au::text), 1, 8) || '@exemplo.invalid';
  v_m2 := 'recusa1b.' || substr(md5(v_au2::text), 1, 8) || '@exemplo.invalid';
  v_m3 := 'recusa1c.' || substr(md5(v_au3::text), 1, 8) || '@exemplo.invalid';
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
  values ('00000000-0000-0000-0000-000000000000', v_au, 'authenticated', 'authenticated', v_m, now(), now(), now(), '{}', '{}'),
         ('00000000-0000-0000-0000-000000000000', v_au2, 'authenticated', 'authenticated', v_m2, now(), now(), now(), '{}', '{}'),
         ('00000000-0000-0000-0000-000000000000', v_au3, 'authenticated', 'authenticated', v_m3, now(), now(), now(), '{}', '{}');
  insert into app.people (full_name) values ('Teste Recusa Um') returning id into v_p;
  select id into v_ua from app.user_accounts where status = 'active' limit 1;   -- quem "decidiu" (constraint exige)
  insert into app.access_requests (church_id, person_id, email, status, requested_username, requested_auth_user_id, decided_at, decided_by_user_account_id, decision_reason)
  values (v_ch, v_p, v_m, 'rejected', 'teste.recusa1a', v_au, now(), v_ua, 'teste'),
         (v_ch, v_p, v_m2, 'rejected', 'teste.recusa1b', v_au2, now(), v_ua, 'teste');
  insert into app.access_requests (church_id, person_id, email, status, requested_username, requested_auth_user_id)
  values (v_ch, v_p, v_m2, 'pending', 'teste.recusa1c', v_au2);

  -- T1
  v_id := app.edge_signup_reuse_auth(upper(v_m));
  if v_id is distinct from v_au then raise exception 'FALHOU T1: devolveu %', v_id; end if;
  if (select email_confirmed_at from auth.users where id = v_au) is not null then raise exception 'FALHOU T1: e-mail continuou confirmado'; end if;
  if (select count(*) from app.access_requests where requested_auth_user_id = v_au and status = 'rejected') <> 1 then raise exception 'FALHOU T1: mexeu no pedido recusado'; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2
  if app.edge_signup_reuse_auth(v_m2) is not null then raise exception 'FALHOU T2: devolveu com pedido em aberto'; end if;
  if (select email_confirmed_at from auth.users where id = v_au2) is null then raise exception 'FALHOU T2: desconfirmou indevidamente'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 (conta de login de alguém que já tem conta no app)
  select u.email::text into v_m3 from auth.users u join app.user_accounts ua on ua.auth_user_id = u.id where ua.status = 'active' limit 1;
  if app.edge_signup_reuse_auth(v_m3) is not null then raise exception 'FALHOU T3: devolveu conta com acesso ao app'; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4
  if app.edge_signup_reuse_auth('naoexiste.' || md5(random()::text) || '@exemplo.invalid') is not null
     or app.edge_signup_reuse_auth('') is not null or app.edge_signup_reuse_auth(null) is not null then raise exception 'FALHOU T4'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  if has_function_privilege('anon', 'app.edge_signup_reuse_auth(text)', 'execute') or has_function_privilege('authenticated', 'app.edge_signup_reuse_auth(text)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_signup_reuse_auth(text)', 'execute') then raise exception 'FALHOU T5 grants'; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 REVERTER
  execute 'drop function if exists app.edge_signup_reuse_auth(text)';
  if to_regprocedure('app.edge_signup_reuse_auth(text)') is not null then raise exception 'FALHOU T6'; end if;
  v_res := v_res || 'T6 ok';

  raise exception 'TESTE CAD_RECUSA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
commit;
