-- LIC_2: trava por licença (permissões + gravação). Não cobre a Edge (chave de serviço).
-- TESTE: termina com erro proposital e não grava nada.
do $t$
declare r record; v_oid oid; v_def text; v_ch uuid; v_auth uuid; v_ok int := 0; a1 text; a2 text; b1 text; b2 text;
  t0 timestamptz; ms1 numeric; ms2 numeric; j jsonb; v_n int;
begin
  set local lock_timeout = '5s';
  select c.church_id, u.auth_user_id into v_ch, v_auth
    from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id
    join app.user_profile_assignments a on a.church_user_access_id = c.id and (a.valid_until is null or a.valid_until > now())
    join app.access_profiles p on p.id = a.profile_id and p.code = 'master'
   where c.status = 'active' and u.status = 'active' and u.auth_user_id is not null and u.suspended_at is null and u.revoked_at is null
   order by (select count(*) from app.growth_groups g where g.church_id = c.church_id) desc limit 1;
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  a1 := (select string_agg(a.id::text || ':' || p.code || '=' || private.v39_pode_conta(a.church_id, a.user_account_id, p.code)::text, ',' order by a.id, p.code)
      from (select c.id, c.church_id, c.user_account_id from app.church_user_access c
              where c.status = 'active' order by c.church_id, c.id limit 25) a
      join app.permissions p on p.is_active and exists (select 1 from app.access_module_functions f where f.permission_id = p.id));
  b1 := (select string_agg(p.code || '=' || app.has_permission(p.code, v_ch)::text || '/' || coalesce(private.v39_fin_has(v_ch, p.code), false)::text, ',' order by p.code)
      from app.permissions p where p.is_active) || app.v39_my_module_access(v_ch)::text;
  t0 := clock_timestamp(); perform count(app.has_permission(p.code, v_ch)) from app.permissions p; ms1 := extract(epoch from clock_timestamp() - t0) * 1000;

-- Leves de propósito (um comando só, sem SECURITY DEFINER). O search_path fixo evita refazer o plano a cada chamada.
-- Só são usadas dentro de funções do dono; nomes sempre com o schema.
create function private.v39_lic_codigo(p_church_id uuid, p_code text) returns boolean
language plpgsql stable set search_path = pg_catalog as $f$
begin
  return not exists (
    select 1 from private.plat_licenses l
      join app.permissions p on p.code = p_code
      join private.plat_module_map mm on mm.perm_module = p.module_code
     where l.church_id = p_church_id and (
       l.status in ('blocked','canceled')
       or (l.status <> 'read_only' and l.valid_until is not null and l.read_only_days is not null and current_date > l.valid_until + l.grace_days + l.read_only_days)
       or (mm.module_code <> 'base' and (
            not exists (select 1 from private.plat_license_modules y where y.church_id = l.church_id and y.module_code = mm.module_code and y.enabled and (y.valid_until is null or y.valid_until >= current_date))
            or exists (select 1 from private.plat_module_deps dp where dp.module_code = mm.module_code and not exists (
                 select 1 from private.plat_license_modules y where y.church_id = l.church_id and y.module_code = dp.requires_code and y.enabled and (y.valid_until is null or y.valid_until >= current_date)))))));
end $f$;
create function private.v39_lic_mod_ok(p_church_id uuid, p_perm_module text) returns boolean
language plpgsql stable set search_path = pg_catalog as $f$
begin
  return not exists (
    select 1 from private.plat_licenses l
      join private.plat_module_map mm on mm.perm_module = p_perm_module
     where l.church_id = p_church_id and (
       l.status in ('blocked','canceled')
       or (l.status <> 'read_only' and l.valid_until is not null and l.read_only_days is not null and current_date > l.valid_until + l.grace_days + l.read_only_days)
       or (mm.module_code <> 'base' and (
            not exists (select 1 from private.plat_license_modules y where y.church_id = l.church_id and y.module_code = mm.module_code and y.enabled and (y.valid_until is null or y.valid_until >= current_date))
            or exists (select 1 from private.plat_module_deps dp where dp.module_code = mm.module_code and not exists (
                 select 1 from private.plat_license_modules y where y.church_id = l.church_id and y.module_code = dp.requires_code and y.enabled and (y.valid_until is null or y.valid_until >= current_date)))))));
end $f$;
create function private.v39_lic_trava() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private, auth as $f$
declare v_row jsonb; v_ch uuid; v_mod text := tg_argv[0]; l private.plat_licenses%rowtype;
begin
  -- rotinas agendadas, chave de serviço e páginas públicas não têm usuário: passam
  if auth.uid() is not null then
    if tg_nargs > 1 then
      if tg_op = 'DELETE' then v_row := to_jsonb(old); else v_row := to_jsonb(new); end if;
      execute format('select church_id from app.%I where id = $1', tg_argv[2]) into v_ch using (v_row ->> tg_argv[1])::uuid;
    elsif tg_op = 'DELETE' then v_ch := old.church_id;
    else v_ch := new.church_id;
    end if;
    select * into l from private.plat_licenses x where x.church_id = v_ch;
    if found then
      if l.status in ('read_only','blocked','canceled') or (l.valid_until is not null and current_date > l.valid_until + l.grace_days) then
        perform app.raise_domain_error('LICENSE_READ_ONLY', 'A assinatura está suspensa: é possível consultar, mas não gravar');
      end if;
      if v_mod <> 'base' and not private.v39_lic_modulo(v_ch, v_mod) then
        perform app.raise_domain_error('LICENSE_MODULE', 'Este módulo não faz parte do plano da igreja');
      end if;
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $f$;
revoke all on function private.v39_lic_codigo(uuid, text), private.v39_lic_mod_ok(uuid, text), private.v39_lic_trava() from public, anon, authenticated;

  for r in select * from (values ('app.has_permission','v_access_id := app.current_church_user_access_id(p_church_id);','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */ v_access_id := app.current_church_user_access_id(p_church_id);'),('private.v39_pode_conta','-- 1) master','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */
      -- 1) master'),('private.v39_min_pode','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if; if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */'),('private.v39_fin_has','select case when exists','select /* LIC_2 */ private.v39_lic_codigo(p_church_id, p_code) and case when exists'),('app.v39_my_module_access','''doPerfil'', m.do_perfil, ''excecao'', m.excecao, ''doMinisterio'', m.do_min','''doPerfil'', m.do_perfil and private.v39_lic_mod_ok(p_church_id, m.module_code), ''excecao'', case when private.v39_lic_mod_ok(p_church_id, m.module_code) then m.excecao end, ''doMinisterio'', m.do_min and private.v39_lic_mod_ok(p_church_id, m.module_code) /* LIC_2 */')) v(f, de, para) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = r.f;
    v_def := pg_get_functiondef(v_oid);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'LIC_2: trecho nao encontrado em %', r.f; end if;
    execute replace(v_def, r.de, r.para);
  end loop;
  for r in select * from (values ('gcs','growth_groups',null,null),('gcs','growth_group_sectors',null,null),('gcs','growth_group_encounters',null,null),('gcs','growth_group_meetings',null,null),('gcs','growth_group_meeting_summaries',null,null),('gcs','growth_group_financial_records',null,null),('gcs','gc_absence_followups',null,null),('gcs','gc_delegation_grants',null,null),('gcs','gc_delegation_settings',null,null),('gcs','gc_role_defaults',null,null),('gcs','life_home_journeys',null,null),('gcs','life_home_settings',null,null),('gcs','lv_leader_exceptions',null,null),('ministries','ministries',null,null),('ministries','ministry_schedules',null,null),('ministries','ministry_schedule_rules',null,null),('ministries','ministry_settings',null,null),('ministries','ministry_default_profiles',null,null),('ministries','ministry_event_comments',null,null),('ministries','ministry_event_details',null,null),('ministries','ministry_event_songs',null,null),('ministries','ministry_event_staff',null,null),('ministries','ministry_location_notes',null,null),('ministries','ministry_song_suggestions',null,null),('ministries','ministry_songs',null,null),('ministries','ministry_spots',null,null),('ministries','ministry_unavailable_days',null,null),('ministries','min_delegation_grants',null,null),('ministries','min_delegation_settings',null,null),('ministries','min_role_defaults',null,null),('ministries','v39_vaq',null,null),('ministries','v39_vaq_lanc',null,null),('ministries','v39_vaq_pedido',null,null),('kids','kids_checkins',null,null),('kids','kids_child_profiles',null,null),('kids','kids_confirm_links',null,null),('kids','kids_event_room_staff',null,null),('kids','kids_event_rooms',null,null),('kids','kids_rooms',null,null),('kids','kids_staff_transfers',null,null),('financial','financial_accounts',null,null),('financial','financial_campaigns',null,null),('financial','financial_card_statements',null,null),('financial','financial_cards',null,null),('financial','financial_categories',null,null),('financial','financial_expense_recurrences',null,null),('financial','financial_expense_requests',null,null),('financial','financial_expenses',null,null),('financial','financial_movements',null,null),('financial','financial_opening_balances',null,null),('financial','financial_payees',null,null),('financial','financial_payment_methods',null,null),('financial','financial_periods',null,null),('financial','financial_reconciliation_sessions',null,null),('financial','financial_settings',null,null),('financial','financial_source_batches',null,null),('financial','financial_source_definitions',null,null),('financial','financial_transfers',null,null),('financial','v39_fin_grants',null,null),('financial','v39_fin_config',null,null),('institute','institute_agendas',null,null),('institute','institute_appointments',null,null),('institute','institute_clinical_records',null,null),('institute','institute_course_offerings',null,null),('institute','institute_courses',null,null),('institute','institute_enrollments',null,null),('institute','institute_health_agendas',null,null),('institute','institute_health_appointments',null,null),('institute','institute_health_professionals',null,null),('institute','institute_health_records',null,null),('institute','institute_professionals',null,null),('institute','market_deliveries',null,null),('institute','market_inventory_adjustments',null,null),('institute','market_inventory_entries',null,null),('institute','pharmacy_deliveries',null,null),('institute','pharmacy_delivery_limits',null,null),('institute','pharmacy_prescriptions',null,null),('institute','pharmacy_settings',null,null),('institute','solidarity_deliveries',null,null),('institute','solidarity_delivery_limits',null,null),('institute','solidarity_inventory_counts',null,null),('institute','solidarity_inventory_locations',null,null),('institute','solidarity_inventory_lots',null,null),('institute','solidarity_inventory_movements',null,null),('institute','solidarity_market_settings',null,null),('institute','solidarity_product_categories',null,null),('institute','solidarity_products',null,null),('institute','v39_inst_consents',null,null),('institute','v39_inst_identity',null,null),('institute','v39_inst_prof_registry',null,null),('institute','v39_inst_records',null,null),('training','training_meetings',null,null),('whatsapp','atend_channels',null,null),('whatsapp','atend_settings',null,null),('whatsapp','atend_knowledge',null,null),('whatsapp','atend_automations',null,null),('whatsapp','atend_wa_groups',null,null),('planning','sp_plans',null,null),('planning','sp_areas',null,null),('planning','sp_cycles',null,null),('planning','sp_objectives',null,null),('planning','sp_strategies',null,null),('planning','sp_goals',null,null),('planning','sp_goal_values',null,null),('planning','sp_actions',null,null),('planning','sp_checkins',null,null),('planning','sp_events',null,null),('planning','sp_materials',null,null),('planning','sp_reports',null,null),('planning','sp_group_agreements',null,null),('planning','sp_group_checkins',null,null),('base','church_events',null,null),('base','church_locations',null,null),('base','church_calendar_blocks',null,null),('base','church_event_messages',null,null),('base','church_event_summaries',null,null),('base','church_event_financial_records',null,null),('base','worship_services',null,null),('base','worship_service_financial_records',null,null),('base','announcements',null,null),('base','wall_posts',null,null),('base','wall_reactions',null,null),('base','prayer_requests',null,null),('base','com_forms',null,null),('base','church_people',null,null),('base','families',null,null),('base','family_members',null,null),('base','ministry_memberships',null,null),('base','church_settings',null,null),('base','v39_church_settings',null,null),('base','app_invites',null,null),('base','event_invitees',null,null),('base','financial_commitments',null,null),('base','v39_fin_entities',null,null),('base','v39_est_product_rules',null,null),('base','v39_est_inventory_counts',null,null),('gcs','growth_group_memberships','growth_group_id','growth_groups'),('gcs','growth_group_schedules','growth_group_id','growth_groups'),('gcs','growth_group_attendance','meeting_id','growth_group_meetings'),('gcs','growth_group_attendance_list','encounter_id','growth_group_encounters'),('gcs','growth_group_meeting_assignments','meeting_id','growth_group_meetings'),('gcs','growth_group_sector_supervisors','sector_id','growth_group_sectors'),('gcs','life_home_assignments','journey_id','life_home_journeys'),('gcs','life_home_visits','journey_id','life_home_journeys'),('ministries','ministry_teams','ministry_id','ministries'),('ministries','ministry_functions','ministry_id','ministries'),('financial','financial_expense_bills','expense_id','financial_expenses'),('institute','institute_sessions','offering_id','institute_course_offerings'),('institute','institute_offering_staff','offering_id','institute_course_offerings'),('institute','institute_attendance','enrollment_id','institute_enrollments'),('training','training_meeting_participants','meeting_id','training_meetings'),('training','training_classes','meeting_id','training_meetings'),('planning','sp_material_reads','material_id','sp_materials'),('base','worship_service_assignments','worship_service_id','worship_services'),('base','worship_service_attendance','worship_service_id','worship_services'),('base','church_event_participants','event_id','church_events')) v(m, t, col, mae) loop
    execute format('create trigger zz_v39_lic before insert or update or delete on app.%I for each row execute function private.v39_lic_trava(%s)',
      r.t, case when r.col is null then quote_literal(r.m) else concat_ws(', ', quote_literal(r.m), quote_literal(r.col), quote_literal(r.mae)) end);
  end loop;
  select count(*) into v_n from pg_trigger where tgname = 'zz_v39_lic';
  a2 := (select string_agg(a.id::text || ':' || p.code || '=' || private.v39_pode_conta(a.church_id, a.user_account_id, p.code)::text, ',' order by a.id, p.code)
      from (select c.id, c.church_id, c.user_account_id from app.church_user_access c
              where c.status = 'active' order by c.church_id, c.id limit 25) a
      join app.permissions p on p.is_active and exists (select 1 from app.access_module_functions f where f.permission_id = p.id));
  b2 := (select string_agg(p.code || '=' || app.has_permission(p.code, v_ch)::text || '/' || coalesce(private.v39_fin_has(v_ch, p.code), false)::text, ',' order by p.code)
      from app.permissions p where p.is_active) || app.v39_my_module_access(v_ch)::text;
  t0 := clock_timestamp(); perform count(app.has_permission(p.code, v_ch)) from app.permissions p; ms2 := extract(epoch from clock_timestamp() - t0) * 1000;
  assert a1 is not null and a1 = a2, 'T1 cortesia nao pode mudar permissoes (pode_conta)';
  assert b1 = b2, 'T2 cortesia nao pode mudar has_permission, financeiro e menus';
  update app.growth_groups set name = name where church_id = v_ch;
  update app.ministries set name = name where church_id = v_ch;
  v_ok := v_ok + 3;

  -- so Financeiro contratado
  update private.plat_licenses set status = 'active', valid_until = current_date + 30 where church_id = v_ch;
  update private.plat_license_modules set enabled = (module_code = 'financial') where church_id = v_ch;
  assert app.has_permission('people.view', v_ch), 'T3 base continua';
  assert not app.has_permission('gcs.view', v_ch) and not app.has_permission('kids.checkin', v_ch), 'T4 permissao de modulo fora do plano';
  assert app.has_permission('financial.reports.view', v_ch) and private.v39_fin_has(v_ch, 'financial.reports.view'), 'T5 modulo contratado';
  j := app.v39_my_module_access(v_ch);
  assert not exists (select 1 from jsonb_array_elements(j) e where e->>'modulo' in ('gcs','kids') and (e->>'doPerfil')::boolean), 'T6 menu';
  begin update app.growth_groups set name = name where church_id = v_ch;
    if found then raise exception 'T7 gravou em modulo fora do plano'; end if;
  exception when others then assert sqlerrm ~ 'LICENSE_MODULE', 'T7: ' || sqlerrm; end;
  begin update app.growth_group_memberships m set growth_group_id = m.growth_group_id from app.growth_groups g where g.id = m.growth_group_id and g.church_id = v_ch;
    if found then raise exception 'T8 gravou na tabela filha'; end if;
  exception when others then assert sqlerrm ~ 'LICENSE_MODULE', 'T8: ' || sqlerrm; end;
  update app.financial_accounts set church_id = church_id where church_id = v_ch;
  update app.church_people set church_id = church_id where church_id = v_ch;
  v_ok := v_ok + 7;

  -- somente leitura
  update private.plat_licenses set status = 'read_only' where church_id = v_ch;
  assert app.has_permission('people.view', v_ch), 'T9 somente leitura ainda consulta';
  begin update app.church_people set church_id = church_id where church_id = v_ch; raise exception 'T10 gravou';
  exception when others then assert sqlerrm ~ 'LICENSE_READ_ONLY', 'T10: ' || sqlerrm; end;
  update app.notifications set church_id = church_id where church_id = v_ch;
  -- sem usuario (rotinas e chave de servico) passa
  perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
  update app.church_people set church_id = church_id where church_id = v_ch;
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  v_ok := v_ok + 4;

  -- bloqueada
  update private.plat_licenses set status = 'blocked' where church_id = v_ch;
  assert not app.has_permission('people.view', v_ch) and not app.has_permission('financial.reports.view', v_ch), 'T11 bloqueada';
  -- igreja sem licenca segue como hoje
  delete from private.plat_license_modules where church_id = v_ch;
  delete from private.plat_licenses where church_id = v_ch;
  assert app.has_permission('gcs.view', v_ch), 'T12 sem licenca';
  update app.church_people set church_id = church_id where church_id = v_ch;
  v_ok := v_ok + 3;

  -- reversao devolve o original
  for r in select * from (values ('app.has_permission','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */ v_access_id := app.current_church_user_access_id(p_church_id);','v_access_id := app.current_church_user_access_id(p_church_id);'),('private.v39_pode_conta','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */
      -- 1) master','-- 1) master'),('private.v39_min_pode','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if; if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;'),('private.v39_fin_has','select /* LIC_2 */ private.v39_lic_codigo(p_church_id, p_code) and case when exists','select case when exists'),('app.v39_my_module_access','''doPerfil'', m.do_perfil and private.v39_lic_mod_ok(p_church_id, m.module_code), ''excecao'', case when private.v39_lic_mod_ok(p_church_id, m.module_code) then m.excecao end, ''doMinisterio'', m.do_min and private.v39_lic_mod_ok(p_church_id, m.module_code) /* LIC_2 */','''doPerfil'', m.do_perfil, ''excecao'', m.excecao, ''doMinisterio'', m.do_min')) v(f, de, para) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = r.f;
    v_def := pg_get_functiondef(v_oid);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'LIC_2: trecho nao encontrado em %', r.f; end if;
    execute replace(v_def, r.de, r.para);
  end loop;
  assert not exists (select 1 from pg_proc p where p.prosrc ~ 'LIC_2'), 'T13 reversao';
  v_ok := v_ok + 1;
  raise exception 'TESTE LIC_2 CONCLUIDO (nada foi gravado): % verificacoes ok, % gatilhos, has_permission % ms -> % ms', v_ok, v_n, round(ms1), round(ms2);
end $t$;
