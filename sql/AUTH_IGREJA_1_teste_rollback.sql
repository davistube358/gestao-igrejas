-- Teste AUTH_IGREJA_1: tudo desfeito pelo raise no final. Usa a conta que tem acesso a mais de uma igreja.
do $t$
declare
  v_multi uuid; v_multi_auth uuid; v_a uuid; v_b uuid; v_adm uuid; v_adm_auth uuid; v_adm_cua uuid;
  v_master uuid; v_past uuid; v_ok text := '';
begin
  execute $ddl$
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

  $ddl$;

  select cua.user_account_id into v_multi from app.church_user_access cua
   where cua.status = 'active' group by 1 having count(distinct cua.church_id) > 1 limit 1;
  if v_multi is null then raise exception 'sem conta em duas igrejas'; end if;
  select auth_user_id into v_multi_auth from app.user_accounts where id = v_multi;

  -- admin de UMA igreja so: outra conta, ativa, com um unico acesso numa igreja da conta multipla
  select ua.id, ua.auth_user_id, cua.church_id, cua.id into v_adm, v_adm_auth, v_a, v_adm_cua
    from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
   where ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and ua.id <> v_multi
     and (select count(*) from app.church_user_access x where x.user_account_id = ua.id and x.status in ('active','suspended')) = 1
     and cua.church_id in (select church_id from app.church_user_access where user_account_id = v_multi and status = 'active')
   limit 1;
  if v_adm is null then raise exception 'sem segunda conta para o teste'; end if;

  select id into v_master from app.access_profiles where code = 'master' limit 1;
  select id into v_past from app.access_profiles where code = 'pastor' limit 1;
  -- o admin de teste vira master so da igreja dele (desfeito no final)
  update app.user_profile_assignments set valid_until = greatest(now() - interval '1 second', valid_from) where church_user_access_id = v_adm_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from)
  values (v_adm_cua, v_master, now() - interval '1 minute');

  -- T1: admin de uma igreja NAO age sobre a conta que esta em duas
  begin
    perform app.edge_authorize_admin_action(v_adm_auth, v_multi, 'auth.user.reset_password');
    raise exception 'T1 FALHOU: autorizou conta de outra igreja';
  exception when others then
    if sqlerrm <> 'OTHER_CHURCH' then raise; end if; v_ok := v_ok || 'T1 ';
  end;
  begin
    perform app.edge_authorize_admin_action(v_adm_auth, v_multi, 'auth.user.correct_login');
    raise exception 'T2 FALHOU';
  exception when others then
    if sqlerrm <> 'OTHER_CHURCH' then raise; end if; v_ok := v_ok || 'T2 ';
  end;

  -- T3: master de todas as igrejas continua agindo sobre usuario de uma igreja
  perform app.edge_authorize_admin_action(v_multi_auth, v_adm, 'auth.user.reset_password'); v_ok := v_ok || 'T3 ';
  -- T4: agir sobre a propria conta continua permitido
  perform app.edge_authorize_admin_action(v_multi_auth, v_multi, 'auth.user.reset_password'); v_ok := v_ok || 'T4 ';

  -- T5: quem nao e master continua sem agir sobre um master de uma igreja so
  select ua.id into v_b from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active' and cua.church_id = v_a
   where ua.status = 'active' and ua.id not in (v_multi, v_adm)
     and (select count(*) from app.church_user_access x where x.user_account_id = ua.id and x.status in ('active','suspended')) = 1
   limit 1;
  if v_b is null then raise exception 'sem terceira conta para o teste'; end if;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from)
  select id, v_master, now() - interval '1 minute' from app.church_user_access where user_account_id = v_b and church_id = v_a and status = 'active'
     and not exists (select 1 from app.user_profile_assignments u where u.church_user_access_id = app.church_user_access.id and u.profile_id = v_master and (u.valid_until is null or u.valid_until > now()));
  delete from app.user_profile_assignments where church_user_access_id = v_adm_cua and profile_id = v_master and valid_from > now() - interval '5 minutes';
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from) values (v_adm_cua, v_past, now() - interval '1 minute');
  begin
    perform app.edge_authorize_admin_action(v_adm_auth, v_b, 'auth.user.reset_password');
    raise exception 'T5 FALHOU: nao master agiu sobre master';
  exception when others then
    if sqlerrm <> 'MASTER_ONLY' then raise; end if; v_ok := v_ok || 'T5 ';
  end;

  raise exception 'TESTE AUTH_IGREJA_1 CONCLUIDO (nada foi gravado): %', v_ok;
end
$t$;
