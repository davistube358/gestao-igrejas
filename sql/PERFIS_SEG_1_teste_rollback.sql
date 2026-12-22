-- Teste PERFIS_SEG_1: aplica, testa e desfaz tudo no raise final.
do $t$
declare
  v_church uuid; v_past uuid; v_past_auth uuid; v_mast uuid; v_mast_auth uuid; v_alvo uuid; v_req uuid;
  v_p_pastor uuid; v_p_tes uuid; v_p_vol uuid; v_c text; v_e text;
begin
  execute $patch$
do $p$
declare r record; d text; n integer;
begin
  for r in select * from (values
    ('app.approve_access_request(uuid,uuid,text,uuid,uuid,text,text)', $de0$if v_code = 'master' and not private.v32_has_master_profile(v_actor, v_req.church_id) then$de0$, $pa0$/* PERFIS_SEG_1: a aprovacao aceita so nivel; nivel Pastor so pelo Master */
  if not exists (select 1 from app.access_profiles ap where ap.id = p_profile_id and ap.role_group in ('jornada', 'master')
                   and (ap.church_id is null or ap.church_id = v_req.church_id)) then
    perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Escolha o nivel da pessoa');
  end if;
  if v_code = 'pastor' and not private.v32_has_master_profile(v_actor, v_req.church_id) then
    perform app.raise_domain_error('PROFILE_CHANGE_RESTRICTED', 'Somente o master atribui o perfil pastor');
  end if;
  if v_code = 'master' and not private.v32_has_master_profile(v_actor, v_req.church_id) then$pa0$),
    ('app.change_user_profile(uuid,uuid,text,text)', $de1$where ap.code = p_profile_code and ap.is_active;$de1$, $pa1$where ap.code = p_profile_code and ap.is_active and ap.role_group in ('jornada', 'master') and (ap.church_id is null or ap.church_id = p_church_id);  /* PERFIS_SEG_1 */$pa1$),
    ('app.v39_user_profile_set(uuid,uuid,text,uuid,boolean,text)', $de2$if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id$de2$, $pa2$/* PERFIS_SEG_1: acesso sensivel so o Master da e tira */
  if v_ap.code in ('treasury', 'health_professional', 'secretary', 'atend_manager')
     and not private.v32_has_master_profile(v_actor, p_church_id) then
    perform app.raise_domain_error('SENSITIVE_MASTER_ONLY', 'Somente o master da ou tira este acesso');
  end if;
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id$pa2$),
    ('app.edge_authorize_admin_action(uuid,uuid,text)', $de3$return jsonb_build_object('actor_user_account_id', v_actor,$de3$, $pa3$/* PERFIS_SEG_1: senha e login de Pastor ou de quem tem acesso sensivel so o Master mexe */
  if p_target_user_account_id is distinct from v_actor
     and p_permission_code in ('auth.user.reset_password', 'auth.user.correct_login')
     and exists (
       select 1 from app.church_user_access cua
         join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
         join app.access_profiles ap on ap.id = upa.profile_id
        where cua.user_account_id = p_target_user_account_id
          and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
          and ap.code in ('pastor', 'treasury', 'health_professional', 'secretary', 'atend_manager')
          and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
          and not exists (
            select 1 from app.church_user_access a2
              join app.user_profile_assignments u2 on u2.church_user_access_id = a2.id
              join app.access_profiles p2 on p2.id = u2.profile_id
             where a2.user_account_id = v_actor and a2.church_id = cua.church_id
               and a2.status = 'active' and p2.code = 'master'
               and u2.valid_from <= now() and (u2.valid_until is null or u2.valid_until > now()))) then
    perform app.raise_domain_error('MASTER_ONLY', 'Somente o master age sobre esta conta');
  end if;
  return jsonb_build_object('actor_user_account_id', v_actor,$pa3$)
  ) t(fn, de, para) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position('PERFIS_SEG_1' in d) > 0 then raise exception 'PERFIS_SEG_1 ja aplicado em %', r.fn; end if;
    n := (length(d) - length(replace(d, r.de, ''))) / length(r.de);
    if n <> 1 then raise exception 'Trecho esperado aparece % vez(es) em %', n, r.fn; end if;
    execute replace(d, r.de, r.para);
  end loop;
end $p$;
  $patch$;

  -- cenario: igreja com Pastor, Master e usuario comum
  select cua.church_id, ua.id, ua.auth_user_id into v_church, v_past, v_past_auth
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active' and ua.revoked_at is null and ua.suspended_at is null
    join app.user_profile_assignments u on u.church_user_access_id = cua.id and u.valid_until is null and u.is_primary
    join app.access_profiles ap on ap.id = u.profile_id and ap.code = 'pastor'
   where cua.status = 'active' and not private.v32_has_master_profile(ua.id, cua.church_id) limit 1;
  select ua.id, ua.auth_user_id into v_mast, v_mast_auth
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active' and ua.revoked_at is null and ua.suspended_at is null
   where cua.church_id = v_church and cua.status = 'active' and private.v32_has_master_profile(ua.id, cua.church_id) limit 1;
  select ua.id into v_alvo
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = cua.id and u.valid_until is null and u.is_primary
    join app.access_profiles ap on ap.id = u.profile_id and ap.code in ('volunteer_level', 'disciple')
   where cua.church_id = v_church and cua.status = 'active'
     and not exists (select 1 from app.church_user_access o where o.user_account_id = ua.id and o.church_id <> v_church)
     and not exists (select 1 from app.user_profile_assignments x join app.access_profiles p on p.id = x.profile_id
                      where x.church_user_access_id = cua.id and (x.valid_until is null or x.valid_until > now())
                        and p.code in ('treasury', 'health_professional', 'secretary', 'atend_manager', 'institute_volunteer', 'master', 'pastor'))
   limit 1;
  select id into v_req from app.access_requests where church_id = v_church and status = 'pending' limit 1;
  if v_req is null then
    select id into v_req from app.access_requests where church_id = v_church limit 1;
    update app.access_requests set status = 'pending' where id = v_req;
  end if;
  if v_past is null or v_mast is null or v_alvo is null or v_req is null then
    raise exception 'Sem cenario: pastor=% master=% alvo=% pedido=%', v_past, v_mast, v_alvo, v_req;
  end if;
  select id into v_p_pastor from app.access_profiles where code = 'pastor' and church_id is null;
  select id into v_p_tes from app.access_profiles where code = 'treasury' and church_id is null;
  select id into v_p_vol from app.access_profiles where code = 'volunteer_level' and church_id is null;

  -- como Pastor
  perform set_config('request.jwt.claim.sub', v_past_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_past_auth, 'role', 'authenticated')::text, true);

  begin perform app.approve_access_request(v_req, gen_random_uuid(), null, v_p_pastor); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'PROFILE_CHANGE_RESTRICTED' then raise exception 'T1 pastor aprovar como pastor: %', v_e; end if;

  begin perform app.approve_access_request(v_req, gen_random_uuid(), null, v_p_tes); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'PROFILE_NOT_AVAILABLE' then raise exception 'T2 aprovar com adicional como nivel: %', v_e; end if;

  -- nivel comum passa da trava e so para na pessoa inexistente
  begin perform app.approve_access_request(v_req, gen_random_uuid(), null, v_p_vol); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'PERSON_CONFIRMATION_REQUIRED' then raise exception 'T3 pastor aprovar voluntario: %', v_e; end if;

  begin perform app.change_user_profile(v_alvo, v_church, 'treasury', 'teste'); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'PROFILE_NOT_AVAILABLE' then raise exception 'T4 tesouraria como perfil principal: %', v_e; end if;

  begin perform app.change_user_profile(v_alvo, v_church, 'pastor', 'teste'); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'PROFILE_CHANGE_RESTRICTED' then raise exception 'T5 pastor trocar para pastor: %', v_e; end if;

  perform app.change_user_profile(v_alvo, v_church, 'leader', 'teste');   -- T6 troca de nivel comum continua

  foreach v_c in array array['treasury', 'health_professional', 'secretary', 'atend_manager'] loop
    begin perform app.v39_user_function_set(v_church, v_alvo, v_c, true, 'teste'); v_e := 'passou';
    exception when others then v_e := sqlerrm; end;
    if v_e <> 'SENSITIVE_MASTER_ONLY' then raise exception 'T7 pastor dar %: %', v_c, v_e; end if;
  end loop;

  perform app.v39_user_function_set(v_church, v_alvo, 'institute_volunteer', true, 'teste');   -- T8 operacional continua

  -- antes do adicional sensivel, o Pastor ainda redefine a senha do usuario comum
  perform app.edge_authorize_admin_action(v_past_auth, v_alvo, 'auth.user.reset_password');   -- T9

  -- como Master
  perform set_config('request.jwt.claim.sub', v_mast_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_mast_auth, 'role', 'authenticated')::text, true);
  perform app.v39_user_function_set(v_church, v_alvo, 'treasury', true, 'teste');   -- T10 master da

  perform set_config('request.jwt.claim.sub', v_past_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_past_auth, 'role', 'authenticated')::text, true);
  begin perform app.v39_user_function_set(v_church, v_alvo, 'treasury', false, 'teste'); v_e := 'passou';
  exception when others then v_e := sqlerrm; end;
  if v_e <> 'SENSITIVE_MASTER_ONLY' then raise exception 'T11 pastor tirar tesouraria: %', v_e; end if;

  foreach v_c in array array['auth.user.reset_password', 'auth.user.correct_login'] loop
    begin perform app.edge_authorize_admin_action(v_past_auth, v_alvo, v_c); v_e := 'passou';
    exception when others then v_e := sqlerrm; end;
    if v_e <> (case when v_c = 'auth.user.reset_password' then 'MASTER_ONLY' else 'PERMISSION_DENIED' end) then raise exception 'T12 pastor % na tesouraria: %', v_c, v_e; end if;   -- corrigir login o Pastor ja nao tem
  end loop;

  perform app.edge_authorize_admin_action(v_past_auth, v_past, 'auth.user.reset_password');   -- T13 a propria conta continua
  perform app.edge_authorize_admin_action(v_mast_auth, v_alvo, 'auth.user.reset_password');   -- T14 master redefine tesouraria
  perform app.edge_authorize_admin_action(v_mast_auth, v_past, 'auth.user.correct_login');    -- T15 master corrige o pastor

  raise exception 'TESTE PERFIS_SEG_1 CONCLUIDO (nada foi gravado): T1 a T15 ok';
end $t$;
