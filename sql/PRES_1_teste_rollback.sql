-- PRES_1: teste com rollback (nada é gravado)
do $t$
declare
  v_prof uuid; v_cua uuid; v_church uuid; v_conta uuid; v_def text; v_alvo text;
  c_motivo constant text := 'PRES_1: nivel Pastor Presidente (pedido do Diogo, 24/12/2026)';
  v_auth uuid; v_m_auth uuid; v_antes jsonb; v_depois jsonb; v_n int;
begin
  select private.v39_functions_of(cua.church_id, cua.id) into v_antes
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id join app.people p on p.id = ua.person_id
   where p.full_name = 'Rafael Henrique Ferreira' and cua.status = 'active';
  -- 1. grupo novo "marcador": fica fora de todas as listas de nível e de função (filtram 'jornada'/'funcao')
  alter table app.access_profiles drop constraint access_profiles_role_group_check;
  alter table app.access_profiles add constraint access_profiles_role_group_check
    check (role_group = any (array['master','jornada','funcao','marcador']));

  insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, kind, role_group, primary_allowed, scope_mode)
  values ('senior_pastor', 'Pastor Presidente',
          'Somado ao nível Pastor (não substitui). Nas telas a pessoa continua como Pastor.',
          'church', true, true, 'system', 'marcador', false, 'church')
  returning id into v_prof;

  -- 2. ponto único para a lógica do sistema (exige também o nível Pastor ativo)
  create or replace function private.v39_pastor_presidente(p_account uuid, p_church_id uuid)
   returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app'
  as $f$
    select count(distinct ap.code) = 2
      from app.church_user_access cua
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
     where cua.user_account_id = p_account and cua.church_id = p_church_id and cua.status = 'active'
       and (cua.ended_at is null or cua.ended_at > now())
       and ap.code in ('pastor', 'senior_pastor')
       and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
  $f$;
  revoke all on function private.v39_pastor_presidente(uuid, uuid) from public, anon, authenticated;

  -- 3. não aparece como "função" na ficha nem na lista de perfis
  v_def := pg_get_functiondef('private.v39_functions_of(uuid,uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, 'where not upa.is_primary and', ''))) / length('where not upa.is_primary and') <> 1 then
    raise exception 'v39_functions_of mudou: revisar';
  end if;
  execute replace(v_def, 'where not upa.is_primary and', 'where not upa.is_primary and ap.role_group <> ''marcador'' and');

  v_def := pg_get_functiondef('app.v39_profiles_admin(uuid)'::regprocedure);
  v_alvo := 'where (ap.kind = ''system'' and ap.is_active) or ap.church_id = p_church_id';
  if position(v_alvo in v_def) = 0 then raise exception 'v39_profiles_admin mudou: revisar'; end if;
  execute replace(v_def, v_alvo, 'where ap.role_group <> ''marcador'' and ((ap.kind = ''system'' and ap.is_active) or ap.church_id = p_church_id)');

  -- 4. Pastor Rafael (Rafael Henrique Ferreira, Viver Church Matão)
  select cua.id, cua.church_id, cua.user_account_id into strict v_cua, v_church, v_conta
    from app.church_user_access cua
    join app.user_accounts ua on ua.id = cua.user_account_id
    join app.people p on p.id = ua.person_id
    join app.churches c on c.id = cua.church_id
   where p.full_name = 'Rafael Henrique Ferreira' and c.name = 'Viver Church Matao' and cua.status = 'active'
     and exists (select 1 from app.user_profile_assignments x join app.access_profiles a on a.id = x.profile_id
                  where x.church_user_access_id = cua.id and a.code = 'pastor' and x.is_primary
                    and (x.valid_until is null or x.valid_until > now()));

  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assignment_reason)
  values (v_cua, v_prof, false, now(), c_motivo);
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, reason, metadata)
  values ('profile_assigned', v_church, v_cua, v_conta, c_motivo,
          jsonb_build_object('profile', 'senior_pastor', 'secundario', true, 'origem', 'PRES_1'));

  if not private.v39_pastor_presidente(v_conta, v_church) then raise exception 'F1: Rafael deveria ser presidente'; end if;
  if not private.v39_master_ou_pastor(v_conta, v_church) then raise exception 'F2: Rafael perdeu o nivel pastor'; end if;
  select count(*) into v_n from app.user_accounts ua where private.v39_pastor_presidente(ua.id, v_church) and ua.id <> v_conta;
  if v_n <> 0 then raise exception 'F3: outra pessoa virou presidente (%)', v_n; end if;
  v_depois := private.v39_functions_of(v_church, v_cua);
  if v_depois is distinct from v_antes then raise exception 'F4: ficha mudou: % / %', v_antes, v_depois; end if;

  select auth_user_id into v_auth from app.user_accounts where id = v_conta;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  if exists (select 1 from jsonb_array_elements(app.v39_list_access_profiles()) e where e->>'code' = 'senior_pastor') then
    raise exception 'F5: aparece na lista de niveis'; end if;

  select ua.auth_user_id into v_m_auth from app.church_user_access cua
    join app.user_accounts ua on ua.id = cua.user_account_id
    join app.user_profile_assignments x on x.church_user_access_id = cua.id and (x.valid_until is null or x.valid_until > now())
    join app.access_profiles a on a.id = x.profile_id and a.code = 'master'
   where cua.church_id = v_church and cua.status = 'active' and ua.auth_user_id is not null limit 1;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_m_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_m_auth::text, true);
  if exists (select 1 from jsonb_array_elements(app.v39_profiles_admin(v_church)->'perfis') e where e->>'code' = 'senior_pastor') then
    raise exception 'F6: aparece na tela de perfis'; end if;

  -- sem o nivel Pastor, a marca sozinha nao vale
  update app.user_profile_assignments x set valid_until = greatest(x.valid_from, now() - interval '1 second')
    from app.access_profiles a where a.id = x.profile_id and a.code = 'pastor' and x.church_user_access_id = v_cua;
  if private.v39_pastor_presidente(v_conta, v_church) then raise exception 'F7: presidente sem ser pastor'; end if;

  raise exception 'TESTE PRES_1 CONCLUIDO (nada foi gravado): 7 verificacoes ok';
end $t$;
