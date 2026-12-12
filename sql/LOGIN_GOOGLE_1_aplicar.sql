-- =====================================================================
-- LOGIN_GOOGLE_1 · APLICAR
--   A Edge auth (service_role) nao tem SELECT em app.access_requests: o "Entrar com Google" dava erro 500.
--   Em vez de liberar a tabela, uma funcao que devolve so a situacao do pedido mais recente da conta de login.
--   Rodar o LOGIN_GOOGLE_1_teste_rollback.sql antes.
-- =====================================================================
begin;
do $g$
begin
  if to_regprocedure('app.edge_google_pedido(uuid)') is not null then
    raise exception 'LOGIN_GOOGLE_1 ABORTADO: ja aplicado (app.edge_google_pedido existe). Nada foi alterado.';
  end if;
end $g$;

create function app.edge_google_pedido(p_auth_user_id uuid) returns text
language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  -- LOGIN_GOOGLE_1: situação do pedido de acesso mais recente da conta de login (null = sem pedido).
  --   Só a Edge auth (service_role) chama, para decidir se a conta Google abre o cadastro ou já está aguardando.
  select r.status::text from app.access_requests r
   where r.requested_auth_user_id = p_auth_user_id
   order by r.requested_at desc nulls last, r.created_at desc
   limit 1
$f$;
revoke all on function app.edge_google_pedido(uuid) from public, anon, authenticated;
grant execute on function app.edge_google_pedido(uuid) to service_role;
commit;
