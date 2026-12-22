-- AUTH_IGREJA_1 (22/12/2026): admin de uma igreja nao redefine senha/e-mail de conta que tambem tem acesso a outra.
-- Publicar a Edge auth antes (mensagem OTHER_CHURCH).
begin;

create or replace function app.edge_authorize_admin_action(p_actor_auth_user_id uuid, p_target_user_account_id uuid, p_permission_code text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'app', 'auth'
as $function$
declare
  v_actor          uuid;
  v_target_auth    uuid;
  v_church         uuid;
  v_allowed_church uuid;
  v_target_master  boolean;
begin
  select ua.id into v_actor from app.user_accounts ua
   where ua.auth_user_id = p_actor_auth_user_id and ua.status = 'active'
     and ua.revoked_at is null and ua.suspended_at is null;
  if v_actor is null then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;

  select ua.auth_user_id into v_target_auth from app.user_accounts ua where ua.id = p_target_user_account_id;
  if v_target_auth is null then
    perform app.raise_domain_error('USER_ACCOUNT_NOT_FOUND', 'Usuario nao encontrado');
  end if;

  -- has_permission le auth.uid(): aponta o ator para esta transacao
  perform set_config('request.jwt.claim.sub', p_actor_auth_user_id::text, true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_actor_auth_user_id, 'role', 'authenticated')::text, true);

  for v_church in
    select cua.church_id from app.church_user_access cua
     where cua.user_account_id = p_target_user_account_id
       and cua.status in ('approved', 'active')
       and (cua.ended_at is null or cua.ended_at > now())
  loop
    if app.has_permission(p_permission_code, v_church, 'church', v_church) then
      v_allowed_church := v_church;
      exit;
    end if;
  end loop;
  if v_allowed_church is null then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;

  -- AUTH_IGREJA_1: conta com acesso (ativo ou suspenso) em outra igreja so pode ser mexida por quem tem a permissao em TODAS.
  --   A senha e o e-mail sao unicos para a conta: agir sobre eles vale para todas as igrejas dela.
  if p_target_user_account_id is distinct from v_actor then
    for v_church in
      select cua.church_id from app.church_user_access cua
       where cua.user_account_id = p_target_user_account_id
         and cua.status in ('active', 'suspended')
         and (cua.ended_at is null or cua.ended_at > now())
    loop
      if not app.has_permission(p_permission_code, v_church, 'church', v_church) then
        perform app.raise_domain_error('OTHER_CHURCH', 'Esta conta tambem tem acesso a outra igreja');
      end if;
    end loop;
  end if;

  -- AUTH_IGREJA_1: protecao do master vale em qualquer igreja do alvo, nao so na primeira encontrada.
  v_target_master := exists (
    select 1 from app.church_user_access cua
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.access_profiles ap on ap.id = upa.profile_id
     where cua.user_account_id = p_target_user_account_id
       and cua.status in ('active', 'suspended') and ap.code = 'master'
       and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
       and not exists (
         select 1 from app.church_user_access a2
           join app.user_profile_assignments u2 on u2.church_user_access_id = a2.id
           join app.access_profiles p2 on p2.id = u2.profile_id
          where a2.user_account_id = v_actor and a2.church_id = cua.church_id
            and a2.status = 'active' and p2.code = 'master'
            and u2.valid_from <= now() and (u2.valid_until is null or u2.valid_until > now())));

  if v_target_master then
    perform app.raise_domain_error('MASTER_ONLY', 'Somente o master age sobre outro master');
  end if;

  return jsonb_build_object('actor_user_account_id', v_actor,
                            'target_user_account_id', p_target_user_account_id,
                            'target_auth_user_id', v_target_auth,
                            'church_id', v_allowed_church);
end;
$function$;

commit;
