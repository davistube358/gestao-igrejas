-- ATEND_PERM_1 — teste com rollback (nada é gravado)
-- Atendimento WhatsApp só por pessoa: adicionais "Atendente WhatsApp" (ver e responder) e "Gestor do Atendimento" (tudo).
-- Pastor e Secretaria deixam de ter o Atendimento automaticamente; quem tinha recebe o adicional (conferido pessoa a pessoa).
-- Esperado: TESTE ATEND_PERM_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 | migrados: ...
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_alvo uuid; v_cua uuid; v_r text; v_res text := ''; v_n int; v_resumo text;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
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
  -- T1: módulos adicionais visíveis para Módulos e níveis / ficha
  if not (private.v39_adicionais() @> array['atend_attendant', 'atend_manager']) then raise exception 'T1: adicionais'; end if;
  v_res := v_res || 'T1 ';
  -- T2: sem o adicional, pastor/secretaria não têm mais nenhuma função do Atendimento
  select upa.church_user_access_id into v_cua from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where ap.code = 'atend_manager' limit 1;
  if v_cua is not null then
    update app.user_profile_assignments set valid_until = now() where church_user_access_id = v_cua and profile_id = (select id from app.access_profiles where code = 'atend_manager' and church_id is null);
    if exists (select 1 from app.church_user_access c, unnest(array['atend.conversations.view','atend.conversations.reply','atend.sensitive.view','atend.manage']) k
                where c.id = v_cua and private.v39_pode_conta(c.church_id, c.user_account_id, k)) then raise exception 'T2: sem adicional ainda acessa'; end if;
  end if;
  v_res := v_res || 'T2 ';
  -- T3: atendente vê e responde, não vê sensíveis nem gerencia
  select upa.church_user_access_id into v_cua from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where ap.code = 'atend_attendant' and (upa.valid_until is null or upa.valid_until > now()) limit 1;
  if v_cua is not null then
    if not exists (select 1 from app.church_user_access c where c.id = v_cua
                     and private.v39_pode_conta(c.church_id, c.user_account_id, 'atend.conversations.view')
                     and private.v39_pode_conta(c.church_id, c.user_account_id, 'atend.conversations.reply')
                     and not private.v39_pode_conta(c.church_id, c.user_account_id, 'atend.sensitive.view')
                     and not private.v39_pode_conta(c.church_id, c.user_account_id, 'atend.manage')) then raise exception 'T3: atendente'; end if;
  end if;
  v_res := v_res || 'T3 ';
  -- T4: master dá e tira o adicional pela ficha (v39_user_function_set)
  select ua.auth_user_id::text into v_master from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id
    join app.user_profile_assignments upa on upa.church_user_access_id = c.id join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master'
   where c.church_id = v_ch and c.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null and (upa.valid_until is null or upa.valid_until > now()) limit 1;
  select a.ua into v_alvo from t_ap1_antes a where a.ch = v_ch and not a.ok and a.code = 'atend.conversations.view'
     and a.ua <> (select id from app.user_accounts where auth_user_id::text = v_master) limit 1;
  if v_master is null or v_alvo is null then raise exception 'T4: sem master/alvo na igreja de teste'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_user_function_set(%L, %L, %L, true, %L)::text', v_ch, v_alvo, 'atend_attendant', 'teste ATEND_PERM_1'));
  if v_r like 'X:%' then raise exception 'T4 dar: %', v_r; end if;
  if not private.v39_pode_conta(v_ch, v_alvo, 'atend.conversations.reply') or private.v39_pode_conta(v_ch, v_alvo, 'atend.manage') then raise exception 'T4: depois de dar'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_user_function_set(%L, %L, %L, true, %L)::text', v_ch, v_alvo, 'atend_manager', 'teste ATEND_PERM_1'));
  if v_r like 'X:%' or not private.v39_pode_conta(v_ch, v_alvo, 'atend.manage') then raise exception 'T4 gestor: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_user_function_set(%L, %L, %L, false, %L)::text', v_ch, v_alvo, 'atend_manager', 'teste ATEND_PERM_1'));
  v_r := pg_temp.g_como(v_master, format('select app.v39_user_function_set(%L, %L, %L, false, %L)::text', v_ch, v_alvo, 'atend_attendant', 'teste ATEND_PERM_1'));
  if v_r like 'X:%' or private.v39_pode_conta(v_ch, v_alvo, 'atend.conversations.view') then raise exception 'T4 tirar: %', v_r; end if;
  v_res := v_res || 'T4 ';
  -- T5: quem não é master não dá o adicional
  v_r := pg_temp.g_como((select ua.auth_user_id::text from app.user_accounts ua where ua.id = v_alvo),
                        format('select app.v39_user_function_set(%L, %L, %L, true, %L)::text', v_ch, v_alvo, 'atend_manager', 'teste'));
  if v_r not like 'X:%' then raise exception 'T5: não master deu o adicional'; end if;
  v_res := v_res || 'T5';
  select string_agg(c.name || ': ' || ap.code || ' → ' || coalesce(pe.preferred_name, pe.full_name, '?'), '; ' order by c.name, ap.code) into v_resumo
    from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('atend_attendant', 'atend_manager')
    join app.church_user_access cua on cua.id = upa.church_user_access_id join app.churches c on c.id = cua.church_id
    join app.user_accounts ua on ua.id = cua.user_account_id left join app.people pe on pe.id = ua.person_id
   where upa.assignment_reason like 'ATEND_PERM_1%';
  raise exception 'TESTE ATEND_PERM_1 CONCLUIDO (nada foi gravado): % | migrados: %', v_res, v_resumo;
end $t$;
