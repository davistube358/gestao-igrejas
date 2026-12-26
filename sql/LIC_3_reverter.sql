-- Reversão da LIC_3. Não apaga igrejas já criadas nem as compras: só retira as funções novas
-- e devolve a limpeza de contas Google ao que era. A coluna period_months e o modelo de perfis ficam.
begin;
drop function if exists app.v39_igreja_criar(jsonb);
drop function if exists app.v39_compra_status();
drop function if exists app.v39_plat_compra_liberar(text, text, text[], int, text);

create or replace function app.v39_limpar_google_orfaos(p_horas integer default 24)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'auth'
as $function$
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
      null;
    end;
  end loop;
  return v_n;
end $function$;
commit;
