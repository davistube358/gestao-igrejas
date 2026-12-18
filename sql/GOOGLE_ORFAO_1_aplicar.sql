-- =====================================================================
-- GOOGLE_ORFAO_1 · APLICAR · conta Google sem pedido (caso Rafael Marcondes, 17/12/2026)
--   O Supabase cria a conta de login no 1o clique do Google, antes do "Solicitar acesso". Se a pessoa abandona e tenta o
--   cadastro com senha, o e-mail ja existe e a Edge devolvia a mensagem errada (EMAIL_IN_USE).
--   1) app.edge_email_google_orfao(e-mail): a Edge usa para dizer "entre com o Google" em vez de "esqueci a senha".
--   2) app.v39_limpar_google_orfaos(horas): apaga so a conta de login so-Google, sem usuario, sem pedido, com mais de 24 h.
--      Agendada todo dia 03:30 (pg_cron). Reverter: GOOGLE_ORFAO_1_reverter.sql
-- =====================================================================
begin;

-- GOOGLEORF-BODY-BEGIN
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
-- GOOGLEORF-BODY-END

commit;
