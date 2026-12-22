-- PERFIS_SEG_1 (22/12/2026): correcoes da auditoria de perfis.
--  1) So o Master da o nivel Pastor, tambem na aprovacao de cadastro.
--  2) Tesouraria, Profissional de saude, Secretaria e Gestor do Atendimento: so o Master da ou tira.
--  3) Aprovacao e troca de perfil principal aceitam apenas nivel, filtrando a igreja.
--  4) Senha e login de Pastor ou de quem tem acesso sensivel: so o Master.
-- Altera so os trechos marcados; aborta se a funcao no banco nao for a esperada. Nenhum dado muda.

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
