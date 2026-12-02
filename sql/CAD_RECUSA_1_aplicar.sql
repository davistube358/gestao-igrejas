-- =====================================================================
-- CAD_RECUSA_1 · APLICAR · novo cadastro com o mesmo e-mail depois de um pedido recusado (decisão do Diogo, 02/12/2026)
--   O pedido recusado deixa a conta de login (auth.users) sem conta no app; o Supabase não deixa criar outra com o
--   mesmo e-mail. app.edge_signup_reuse_auth(e-mail) devolve essa conta para a Edge reaproveitar quando:
--     - não há conta no app (app.user_accounts) ligada a ela;
--     - não há pedido em aberto nem aprovado ligado a ela (só recusado ou cancelado).
--   Ao reaproveitar, o e-mail volta a "não confirmado": quem se cadastra de novo precisa confirmar que o e-mail é seu.
--   Nada é apagado: o pedido recusado e a pessoa dele ficam no histórico. Só a Edge (service_role) chama.
--   Reverter: CAD_RECUSA_1_reverter.sql
-- =====================================================================
begin;

-- RECUSA1-BODY-BEGIN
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
-- RECUSA1-BODY-END

commit;
