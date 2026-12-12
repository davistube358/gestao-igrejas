-- =====================================================================
-- LOGIN_GOOGLE_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de proposito, nada fica gravado)
--   T1 conta com pedido: devolve a situacao do pedido mais recente
--   T2 conta sem pedido / null: devolve null
--   T3 grants: so service_role
--   T4 REVERTER: a funcao sai
-- =====================================================================
begin;
-- APLICAR (identico ao _aplicar, sem begin/commit)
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

do $t$
declare v_res text := ''; v_uid uuid; v_st text;
begin
  -- T1
  select r.requested_auth_user_id into v_uid from app.access_requests r
   where r.requested_auth_user_id is not null order by r.requested_at desc nulls last limit 1;
  if v_uid is null then raise exception 'FALHOU T1: nenhum pedido com conta de login para testar'; end if;
  select r.status::text into v_st from app.access_requests r where r.requested_auth_user_id = v_uid
   order by r.requested_at desc nulls last, r.created_at desc limit 1;
  if app.edge_google_pedido(v_uid) is distinct from v_st then raise exception 'FALHOU T1'; end if;
  v_res := v_res || 'T1 ok (' || v_st || '); ';

  -- T2
  if app.edge_google_pedido(gen_random_uuid()) is not null or app.edge_google_pedido(null) is not null then raise exception 'FALHOU T2'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3
  if has_function_privilege('anon', 'app.edge_google_pedido(uuid)', 'execute') or has_function_privilege('authenticated', 'app.edge_google_pedido(uuid)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_google_pedido(uuid)', 'execute') then raise exception 'FALHOU T3 grants'; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 REVERTER
  execute 'drop function if exists app.edge_google_pedido(uuid)';
  if to_regprocedure('app.edge_google_pedido(uuid)') is not null then raise exception 'FALHOU T4'; end if;
  v_res := v_res || 'T4 ok';

  raise exception 'TESTE LOGIN_GOOGLE_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
commit;
