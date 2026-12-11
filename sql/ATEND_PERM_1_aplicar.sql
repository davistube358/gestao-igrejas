-- ATEND_PERM_1 — aplicar (rodar só depois do teste com rollback)
-- Cria os adicionais Atendente WhatsApp e Gestor do Atendimento, passa a eles quem já usava o Atendimento
-- e tira o acesso automático do nível Pastor e da Secretaria. Para se alguém perder ou ganhar acesso.
do $a$
begin
  -- ===== ATEND_PERM_1: Atendimento WhatsApp só por pessoa (módulos adicionais) =====
  -- 0) quem tem hoje (contas não master), por função, em todas as igrejas
  create temp table t_ap1_antes on commit drop as
    select cua.id cua, cua.church_id ch, cua.user_account_id ua, x.code,
           private.v39_pode_conta(cua.church_id, cua.user_account_id, x.code) ok
      from app.church_user_access cua
      join app.user_accounts u on u.id = cua.user_account_id and u.status = 'active'
      cross join (values ('atend.conversations.view'), ('atend.conversations.reply'), ('atend.sensitive.view'), ('atend.manage')) x(code)
     where cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                        where upa.church_user_access_id = cua.id and ap.code = 'master' and ap.is_active
                          and (upa.valid_until is null or upa.valid_until > now()));
  -- 1) perfis e módulos adicionais
  if exists (select 1 from app.access_profiles where church_id is null and code in ('atend_attendant', 'atend_manager'))
     or exists (select 1 from app.access_modules where code in ('atend_attendant', 'atend_manager')) then
    raise exception 'ATEND_PERM_1 já aplicado (perfil ou módulo atend_attendant/atend_manager existe)';
  end if;
  insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, church_id, kind, role_group, primary_allowed, scope_mode) values
    ('atend_attendant', 'Atendente WhatsApp', 'Atende as conversas do WhatsApp da igreja: ver e responder (sem as conversas sensíveis).', 'church', true, true, null, 'system', 'funcao', false, 'church'),
    ('atend_manager', 'Gestor do Atendimento', 'Atendimento WhatsApp completo: conversas (inclusive sensíveis), IA, conexão, informações para a IA, Mensagens e comunicados.', 'church', true, true, null, 'system', 'funcao', false, 'church');
  insert into app.access_modules (code, name, description, kind, sort_order, ready, profile_code, is_active) values
    ('atend_attendant', 'Atendente WhatsApp', 'Módulo adicional, dado só à pessoa: ver e responder as conversas do WhatsApp da igreja (sem as conversas sensíveis).', 'adicional', 260, false, 'atend_attendant', true),
    ('atend_manager', 'Gestor do Atendimento', 'Módulo adicional, dado só à pessoa: Atendimento WhatsApp completo, com conversas sensíveis, ligar e desligar a IA, conexão do número, informações para a IA, Mensagens e comunicados.', 'adicional', 270, false, 'atend_manager', true);
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check check (level_code = any (array[
    'volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary', 'treasury', 'health_professional',
    'institute_volunteer', 'institute_teacher', 'atend_attendant', 'atend_manager']::text[]));
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, x.lv, p.id, true, 'ATEND_PERM_1'
    from (values ('atend_attendant', 'atend.conversations.view'), ('atend_attendant', 'atend.conversations.reply'),
                 ('atend_manager', 'atend.conversations.view'), ('atend_manager', 'atend.conversations.reply'),
                 ('atend_manager', 'atend.sensitive.view'), ('atend_manager', 'atend.manage')) x(lv, code)
    join app.permissions p on p.code = x.code and p.is_active;
  -- 2) quem tinha passa a ter pelo adicional (gestor se gerenciava; atendente se só via/respondia)
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
  select a.cua, ap.id, false, now(), null, 'ATEND_PERM_1: já tinha o Atendimento pelo nível ou pela Secretaria'
    from (select cua, case when bool_or(ok) filter (where code = 'atend.manage') then 'atend_manager'
                           when bool_or(ok) then 'atend_attendant' end perfil
            from t_ap1_antes group by cua) a
    join app.access_profiles ap on ap.code = a.perfil and ap.church_id is null
   where a.perfil is not null;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_assigned', cua.church_id, cua.id, cua.user_account_id, null, upa.assignment_reason,
         jsonb_build_object('profile', ap.code, 'secundario', true, 'origem', 'ATEND_PERM_1')
    from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('atend_attendant', 'atend_manager')
    join app.church_user_access cua on cua.id = upa.church_user_access_id;
  -- 3) o nível e a Secretaria deixam de dar o Atendimento
  update app.level_permission_defaults d set allowed = false, reason = 'ATEND_PERM_1: Atendimento só pelos adicionais', updated_at = now()
   where d.allowed and d.level_code not in ('atend_attendant', 'atend_manager')
     and d.permission_id in (select id from app.permissions where code in ('atend.conversations.view', 'atend.conversations.reply', 'atend.sensitive.view', 'atend.manage'));
  update app.level_modules set enabled = false, updated_at = now() where module_code = 'atendimento' and enabled;
  update app.access_modules set description = 'Conversas do WhatsApp da igreja com IA e equipe. Dado por pessoa: adicionais Atendente WhatsApp e Gestor do Atendimento.'
   where code = 'atendimento';
  -- 4) conferência: ninguém (fora o master) perdeu função do Atendimento
  if exists (select 1 from t_ap1_antes a where a.ok and not private.v39_pode_conta(a.ch, a.ua, a.code)) then
    raise exception 'ATEND_PERM_1: alguém perderia acesso: %',
      (select string_agg(a.ua::text || ' ' || a.code, ', ') from t_ap1_antes a where a.ok and not private.v39_pode_conta(a.ch, a.ua, a.code));
  end if;
  if exists (select 1 from t_ap1_antes a where not a.ok and private.v39_pode_conta(a.ch, a.ua, a.code)) then
    raise exception 'ATEND_PERM_1: alguém ganharia função que não tinha: %',
      (select string_agg(a.ua::text || ' ' || a.code, ', ') from t_ap1_antes a where not a.ok and private.v39_pode_conta(a.ch, a.ua, a.code));
  end if;
end $a$;

select c.name igreja, ap.name adicional, coalesce(pe.preferred_name, pe.full_name) pessoa
  from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('atend_attendant', 'atend_manager')
  join app.church_user_access cua on cua.id = upa.church_user_access_id join app.churches c on c.id = cua.church_id
  join app.user_accounts ua on ua.id = cua.user_account_id left join app.people pe on pe.id = ua.person_id
 where upa.valid_until is null or upa.valid_until > now()
 order by 1, 2, 3;
