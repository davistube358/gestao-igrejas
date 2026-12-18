-- =====================================================================
-- GOOGLE_ORFAO_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de proposito, nada fica gravado)
--   T1 orfa Google antiga: edge_email_google_orfao = true; limpeza apaga
--   T2 orfa Google recente (<24 h): limpeza NAO apaga
--   T3 conta com e-mail/senha (identidade email) sem pedido: NAO e orfa Google, limpeza NAO apaga
--   T4 conta real com usuario no app e conta real com pedido: false e continuam existindo
--   T5 grants: anon/authenticated sem execute; service_role com execute
--   T6 pg_cron agendado
--   T7 p_horas < 1 recusa
-- =====================================================================
begin;
do $g$
begin
  if to_regprocedure('app.edge_email_google_orfao(text)') is not null then
    raise exception 'GOOGLE_ORFAO_1 ABORTADO: ja aplicado (app.edge_email_google_orfao existe). Nada foi alterado.';
  end if;
end $g$;

-- 1) A conta de login com este e-mail e uma conta Google "solta"? (so Google, sem conta no app, sem nenhum pedido)
create function app.edge_email_google_orfao(p_email text) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
  select exists (
    select 1 from auth.users u
     where lower(u.email::text) = lower(btrim(coalesce(p_email, '')))
       and exists (select 1 from auth.identities i where i.user_id = u.id and i.provider = 'google')
       and not exists (select 1 from auth.identities i where i.user_id = u.id and i.provider <> 'google')
       and not exists (select 1 from app.user_accounts ua where ua.auth_user_id = u.id)
       and not exists (select 1 from app.access_requests r where r.requested_auth_user_id = u.id)
  );
$f$;
revoke all on function app.edge_email_google_orfao(text) from public, anon, authenticated;
grant execute on function app.edge_email_google_orfao(text) to service_role;

-- 2) Limpeza: conta de login criada pelo Google que nunca virou pedido nem usuario do app e tem mais de p_horas.
--    Nada do app e apagado (a conta nao tem pessoa, pedido, usuario nem historico); as FKs RESTRICT impedem apagar
--    qualquer conta ligada ao app. Devolve quantas contas sairam.
create function app.v39_limpar_google_orfaos(p_horas int default 24) returns int
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
declare v_id uuid; v_n int := 0;
begin
  if coalesce(p_horas, 0) < 1 then raise exception 'GOOGLE_ORFAO_1: p_horas minimo = 1'; end if;
  for v_id in
    select u.id from auth.users u
     where u.created_at < now() - make_interval(hours => p_horas)
       and exists (select 1 from auth.identities i where i.user_id = u.id and i.provider = 'google')
       and not exists (select 1 from auth.identities i where i.user_id = u.id and i.provider <> 'google')
       and not exists (select 1 from app.user_accounts ua where ua.auth_user_id = u.id)
       and not exists (select 1 from app.access_requests r where r.requested_auth_user_id = u.id)
     for update of u skip locked
  loop
    begin
      delete from auth.users where id = v_id;
      v_n := v_n + 1;
    exception when foreign_key_violation then
      null;   -- ligada a algo do app: fica
    end;
  end loop;
  return v_n;
end $f$;
revoke all on function app.v39_limpar_google_orfaos(int) from public, anon, authenticated;
grant execute on function app.v39_limpar_google_orfaos(int) to service_role;

-- todo dia 03:30 (Brasilia) = 06:30 UTC
select cron.schedule('v39-google-orfaos', '30 6 * * *', 'select app.v39_limpar_google_orfaos(24)');

do $t$
declare
  v_old uuid := gen_random_uuid(); v_new uuid := gen_random_uuid(); v_pw uuid := gen_random_uuid();
  v_n int; v_real uuid; v_req uuid; v_antes int;
begin
  insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, email_confirmed_at)
  values (v_old, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.orfao.antigo@teste.invalid', now() - interval '3 days', now(), now()),
         (v_new, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.orfao.novo@teste.invalid', now(), now(), now()),
         (v_pw,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.senha.antigo@teste.invalid', now() - interval '3 days', now(), now());
  insert into auth.identities (id, user_id, provider_id, provider, identity_data, created_at, updated_at)
  values (gen_random_uuid(), v_old, 'g-old', 'google', jsonb_build_object('sub','g-old','email','zz.orfao.antigo@teste.invalid'), now() - interval '3 days', now()),
         (gen_random_uuid(), v_new, 'g-new', 'google', jsonb_build_object('sub','g-new','email','zz.orfao.novo@teste.invalid'), now(), now()),
         (gen_random_uuid(), v_pw,  'zz.senha.antigo@teste.invalid', 'email', jsonb_build_object('sub',v_pw::text,'email','zz.senha.antigo@teste.invalid'), now() - interval '3 days', now());

  -- T1
  if not app.edge_email_google_orfao('ZZ.Orfao.Antigo@teste.invalid') then raise exception 'T1 FALHOU: orfa Google antiga nao detectada'; end if;
  if app.edge_email_google_orfao('zz.senha.antigo@teste.invalid') then raise exception 'T3 FALHOU: conta com senha tratada como orfa Google'; end if;
  if app.edge_email_google_orfao('nao.existe@teste.invalid') then raise exception 'T1 FALHOU: e-mail inexistente = true'; end if;

  -- limpeza (conta as de teste; outras orfas reais com mais de 24 h, se houver, entram no total)
  v_n := app.v39_limpar_google_orfaos(24);
  if exists (select 1 from auth.users where id = v_old) then raise exception 'T1 FALHOU: orfa antiga nao foi apagada'; end if;
  if not exists (select 1 from auth.users where id = v_new) then raise exception 'T2 FALHOU: orfa recente foi apagada'; end if;
  if not exists (select 1 from auth.users where id = v_pw)  then raise exception 'T3 FALHOU: conta com senha foi apagada'; end if;

  -- T4
  select ua.auth_user_id into v_real from app.user_accounts ua limit 1;
  select r.requested_auth_user_id into v_req from app.access_requests r where r.requested_auth_user_id is not null limit 1;
  select count(*) into v_antes from auth.users;
  perform app.v39_limpar_google_orfaos(1);
  if v_real is not null and (not exists (select 1 from auth.users where id = v_real)) then raise exception 'T4 FALHOU: usuario do app apagado'; end if;
  if v_req  is not null and (not exists (select 1 from auth.users where id = v_req))  then raise exception 'T4 FALHOU: conta com pedido apagada'; end if;
  if v_real is not null and exists (select 1 from auth.users u where u.id = v_real and app.edge_email_google_orfao(u.email::text)) then raise exception 'T4 FALHOU: usuario do app marcado como orfao'; end if;

  -- T5
  if has_function_privilege('anon', 'app.v39_limpar_google_orfaos(int)', 'execute') or has_function_privilege('authenticated', 'app.v39_limpar_google_orfaos(int)', 'execute')
     or has_function_privilege('anon', 'app.edge_email_google_orfao(text)', 'execute') or has_function_privilege('authenticated', 'app.edge_email_google_orfao(text)', 'execute') then
    raise exception 'T5 FALHOU: anon/authenticated com execute'; end if;
  if not (has_function_privilege('service_role', 'app.v39_limpar_google_orfaos(int)', 'execute') and has_function_privilege('service_role', 'app.edge_email_google_orfao(text)', 'execute')) then
    raise exception 'T5 FALHOU: service_role sem execute'; end if;

  -- T6
  if not exists (select 1 from cron.job where jobname = 'v39-google-orfaos' and schedule = '30 6 * * *') then raise exception 'T6 FALHOU: cron nao agendado'; end if;

  -- T7
  begin perform app.v39_limpar_google_orfaos(0); raise exception 'T7 FALHOU: aceitou 0 hora';
  exception when others then if sqlerrm like 'T7 FALHOU%' then raise; end if; end;

  raise exception 'TESTE GOOGLE_ORFAO_1 CONCLUIDO (nada foi gravado): T1..T7 ok; orfas antigas apagadas no teste = %', v_n;
end $t$;
rollback;
