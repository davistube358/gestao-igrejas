-- ACESSO_MOD_2_teste_rollback: aplica o ACESSO_MOD_2 e prova que NINGUÉM muda de acesso:
--   R1  sondas reais (13 funções) como cada usuário da igreja, antes e depois: resultado ou erro idêntico;
--   R2  regra antiga (nome do perfil) × regra única, permissão a permissão, para cada usuário: igual;
--   R3  menu do banco (v39_my_menu) × menu do app de hoje (PERM_PADRAO_C + regras do app), para cada usuário: igual;
--   R4  Secretaria simulada (perfil dado só nesta transação): cultos, consulta, jornada e agenda pelo módulo adicional;
--   R5  o master liga/desliga função e módulo por nível e vale na hora (menu e gravação); travas (pastor, críticas, motivo, só master);
--   R6  Bloqueado e Liberado na ficha valem por cima do nível;
--   R7  aplicar 2x recusado; reverter recusa com histórico e volta idêntico.
-- Gerado a partir de ACESSO_MOD_2_aplicar.sql e ACESSO_MOD_2_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE ACESSO_MOD_2 CONCLUIDO (nada foi gravado): R1 ... R7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_outra uuid; v_vol record; v_pas record;
  v_md5_antes text; v_md5_depois text; v_r text; v_r2 text; v_res text := ''; v_n int; v_err int; v_k text; v_esp boolean;
  u record; s record; v_menu jsonb;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 120); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 120); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;

  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.id uid, ua.person_id pid, cua.id cua,
           (select string_agg(ap.code, ',' order by ap.code) from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())) perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  if v_master is null then raise exception 'TESTE ACESSO_MOD_2: nenhum master com conta na igreja'; end if;
  select * into v_vol from t_us where perfis not similar to '%(master|pastor|secretary)%' and (perfis like '%volunteer_level%') limit 1;
  select * into v_pas from t_us where perfis like '%pastor%' and perfis not like '%master%' limit 1;
  select cp.person_id into v_outra from app.church_people cp
   where cp.church_id = v_ch and cp.ended_at is null and cp.created_at < now() - interval '3 days'
     and cp.person_id not in (select pid from t_us where pid is not null) order by cp.created_at limit 1;
  if v_outra is null then raise exception 'TESTE ACESSO_MOD_2: sem pessoa antiga para as sondas'; end if;

  create temp table t_sonda (n text, q text) on commit drop;
  insert into t_sonda values
      ('list_worship_services', format($s$select app.list_worship_services(%L::uuid, null, null, null)::text$s$, v_ch)),
      ('save_worship_service', format($s$select app.save_worship_service(%L::uuid, null, '{"status":"zzz"}'::jsonb, null)::text$s$, v_ch)),
      ('v39_save_church_event', format($s$select app.v39_save_church_event(%L::uuid, null, '{"capacidade":"abc"}'::jsonb)::text$s$, v_ch)),
      ('v39_journey_stages', format($s$select app.v39_journey_stages(%L::uuid)->>'podeEditar'$s$, v_ch)),
      ('v39_journey_stages_save', format($s$select app.v39_journey_stages_save(%L::uuid, '{"etapas":"x"}'::jsonb)::text$s$, v_ch)),
      ('v39_pode_editar_pessoa', format($s$select app.v39_pode_editar_pessoa(%L::uuid, %L::uuid)::text$s$, v_ch, v_outra)),
      ('get_person_consents', format($s$select md5(app.get_person_consents(%L::uuid, %L::uuid)::text)$s$, v_ch, v_outra)),
      ('get_person', format($s$select md5(app.get_person(%L::uuid, %L::uuid)::text)$s$, v_ch, v_outra)),
      ('list_people', format($s$select md5(app.list_people(%L::uuid, null, null, null, null, null, null, null, null, 5, 0)::text)$s$, v_ch)),
      ('update_person', format($s$select app.update_person(%L::uuid, %L::uuid, '1900-01-01'::timestamptz, '{}'::jsonb)::text$s$, v_ch, v_outra)),
      ('set_person_cpf', format($s$select app.set_person_cpf(%L::uuid, %L::uuid, '123', 'teste ACESSO_MOD_2')::text$s$, v_ch, v_outra)),
      ('trn_manage', format($s$select private.v39_trn_manage(%L::uuid, 'trn')::text$s$, v_ch)),
      ('trn_manage_inst', format($s$select private.v39_trn_manage(%L::uuid, 'inst')::text$s$, v_ch));
  create temp table t_regra (p text, q text) on commit drop;
  insert into t_regra values
      ('worship.create', format($s$select (private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary']))::text$s$, v_ch)),
      ('worship.attendance.manage', format($s$select ((private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary']) or private.has_active_profile_in_church(%1$L::uuid, array['volunteer']) or app.has_permission('worship.attendance.manage', %1$L::uuid)))::text$s$, v_ch)),
      ('worship.view', format($s$select ((private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view', %1$L::uuid)))::text$s$, v_ch)),
      ('people.update', format($s$select (private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary']))::text$s$, v_ch)),
      ('people.view_restricted', format($s$select (private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary']))::text$s$, v_ch)),
      ('people.journey.manage', format($s$select (private.has_active_profile_in_church(%L::uuid, array['master','pastor','secretary']))::text$s$, v_ch)),
      ('people.create', format($s$select ((private.has_active_profile_in_church(%L::uuid, array['volunteer']) or app.has_permission('people.create', %1$L::uuid)))::text$s$, v_ch)),
      ('general_meetings.create', format($s$select (private.has_active_profile_in_church(%L::uuid, array['master','pastor']))::text$s$, v_ch)),
      ('access.request.approve', format($s$select (app.has_permission('access.request.approve', %L::uuid))::text$s$, v_ch)),
      ('access.view', format($s$select (app.has_permission('access.view', %L::uuid))::text$s$, v_ch));
  create temp table t_antes (au text, n text, r text) on commit drop;

  -- ANTES: sondas reais, regra antiga e o menu do app de hoje (PERM_PADRAO_C + funções somadas: todos têm o Voluntário base)
  insert into t_antes select u2.au, s2.n, case when s2.n like 'trn%' then pg_temp.g_sub(u2.au, s2.q) else pg_temp.g_como(u2.au, s2.q) end from t_us u2 cross join t_sonda s2;
  insert into t_antes select u2.au, 'regra:' || r2.p, pg_temp.g_sub(u2.au, r2.q) from t_us u2 cross join t_regra r2;
  insert into t_antes
    select u2.au, 'menu:' || k.k,
           (case k.k
              when 'visitantes' then u2.perfis similar to '%(master|pastor|secretary|supervisor|volunteer)%'
              when 'eventos' then u2.perfis similar to '%(master|pastor|secretary)%'
              when 'recados' then u2.perfis similar to '%(master|pastor|secretary)%'
              when 'consulta' then u2.perfis similar to '%(master|pastor|secretary)%'
              when 'agendaPastoral' then u2.perfis similar to '%(master|pastor|secretary)%'
              else u2.perfis similar to '%(master|pastor)%' end)::text
      from t_us u2 cross join unnest(array['visitantes','eventos','recados','consulta','agendaPastoral','cursos','usuarios','config']) k(k);
  execute 'select md5(pg_get_functiondef(''app.save_worship_service(uuid,uuid,jsonb,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_save_church_event(uuid,uuid,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.save_worship_attendance(uuid,jsonb,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_worship_service(uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.list_worship_services(uuid,date,date,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person_consents(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.revoke_person_consent(uuid,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_pode_editar_pessoa(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_journey_stages(uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_journey_stages_save(uuid,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person_photo(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.list_people(uuid,text,text,uuid,text,text,integer,integer,text,integer,integer)''::regprocedure) || ''|'' || pg_get_functiondef(''app.set_person_cpf(uuid,uuid,text,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.update_person(uuid,uuid,timestamp with time zone,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_privacy_request_create(uuid,uuid,text,text)''::regprocedure) || ''|'' || pg_get_functiondef(''private.v39_trn_manage(uuid,text)''::regprocedure)
             || ''|'' || (select count(*) from app.profile_permissions) || ''|'' || (select count(*) from app.permissions)
             || ''|'' || (select string_agg(code || '':'' || ready, '','' order by code) from app.access_modules))' into v_md5_antes;

  -- aplica (mesmo corpo do ACESSO_MOD_2_aplicar.sql)
  execute $q$do $a$
declare
  v_d text; v_f text; v_n int; r record;
begin
  if to_regclass('app.level_modules') is null then raise exception 'ACESSO_MOD_2 precisa do ACESSO_MOD_1 aplicado'; end if;
  if to_regclass('private.acesso_mod2_backup') is not null or to_regclass('app.level_permission_defaults') is not null
     or exists (select 1 from app.permissions where code in ('people.journey.manage', 'pastoral.schedule')) then
    raise exception 'ACESSO_MOD_2 já foi aplicado';
  end if;

  create table private.acesso_mod2_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.acesso_mod2_backup from public, anon, authenticated;

  -- 5. permissões novas (master e pastor recebem, como as outras)
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('people.journey.manage', 'Editar as etapas da jornada', 'Mudar os nomes e a ordem das etapas da jornada das pessoas da igreja.', 'people', 'manage', 'standard'),
    ('pastoral.schedule', 'Agendar atendimentos pastorais', 'Ver a agenda pastoral e marcar atendimentos.', 'pastoral', 'create', 'personal');
  insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
  select ap.id, p.id, 'allow', false from app.access_profiles ap cross join app.permissions p
   where ap.code in ('master', 'pastor') and ap.church_id is null and p.code in ('people.journey.manage', 'pastoral.schedule');

  -- 1. funções de cada módulo do nível
  create table app.access_module_functions (
    module_code text not null references app.access_modules(code),
    permission_id uuid not null references app.permissions(id),
    menu_key text,
    sort_order integer not null,
    critical boolean not null default false,
    primary key (module_code, permission_id),
    constraint access_module_functions_perm_uk unique (permission_id));
  alter table app.access_module_functions enable row level security;
  revoke all on app.access_module_functions from public, anon, authenticated;
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select f.m, p.id, f.k, f.o, f.c from (values
      ('cultos',   'worship.view',              null,             10, false),
      ('cultos',   'worship.attendance.manage', 'visitantes',     20, false),
      ('cultos',   'worship.create',            'eventos',        30, false),
      ('cultos',   'worship.update',            'recados',        40, false),
      ('pessoas',  'people.view_restricted',    'consulta',       10, false),
      ('pessoas',  'people.update',             null,             20, false),
      ('pessoas',  'people.journey.manage',     null,             30, false),
      ('pastoral', 'pastoral.schedule',         'agendaPastoral', 10, false),
      ('training', 'general_meetings.create',   'cursos',         10, false),
      ('access',   'access.request.approve',    'usuarios',       10, true),
      ('config',   'access.view',               'config',         10, true)) f(m, code, k, o, c)
    join app.permissions p on p.code = f.code;
  get diagnostics v_n = row_count;
  if v_n <> 11 then raise exception 'ACESSO_MOD_2: esperava 11 funções, achei %', v_n; end if;

  -- 2. função × nível (padrão do sistema igual a hoje) e histórico
  create table app.level_permission_defaults (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    level_code text not null check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary')),
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    reason text,
    updated_at timestamptz not null default now(),
    updated_by_user_account_id uuid references app.user_accounts(id));
  create unique index level_permission_defaults_padrao_uk on app.level_permission_defaults (level_code, permission_id) where church_id is null;
  create unique index level_permission_defaults_igreja_uk on app.level_permission_defaults (church_id, level_code, permission_id) where church_id is not null;
  alter table app.level_permission_defaults enable row level security;
  revoke all on app.level_permission_defaults from public, anon, authenticated;

  create table app.level_permission_changes (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    level_code text not null,
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    reason text not null,
    changed_by_user_account_id uuid not null references app.user_accounts(id),
    changed_at timestamptz not null default now());
  alter table app.level_permission_changes enable row level security;
  revoke all on app.level_permission_changes from public, anon, authenticated;

  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, f.permission_id,
         case
           when p.code in ('worship.view', 'worship.attendance.manage') then true                       -- todos os níveis e a Secretaria
           when p.code in ('general_meetings.create', 'access.request.approve', 'access.view') then l.code = 'pastor'
           else l.code in ('pastor', 'secretary')                                                      -- criar culto, recados, consulta, editar, jornada, agenda
         end,
         'ACESSO_MOD_2: igual a hoje'
    from app.access_module_functions f join app.permissions p on p.id = f.permission_id
   cross join unnest(array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary']) l(code);

  -- 3. a regra única
  create function private.v39_pode(p_church_id uuid, p_permission_code text) returns boolean
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare
      v_me uuid := app.current_user_account_id(); v_cua uuid; v_pid uuid; v_mod text; v_lv text[]; v_adic text[];
      v_fora text[] := array['master', 'volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'volunteer', 'secretary', 'treasury', 'health_professional'];
    begin
      if v_me is null or p_church_id is null or p_permission_code is null then return false; end if;
      if not exists (select 1 from app.user_accounts where id = v_me and status = 'active') then return false; end if;
      select c.id into v_cua from app.church_user_access c
       where c.church_id = p_church_id and c.user_account_id = v_me and c.status = 'active' and (c.ended_at is null or c.ended_at > now())
       order by c.started_at desc nulls last limit 1;
      if v_cua is null then return false; end if;
      -- 1) master
      if private.has_active_profile_in_church(p_church_id, array['master']) then return true; end if;
      select id into v_pid from app.permissions where code = p_permission_code and is_active;
      if v_pid is null then return false; end if;
      -- 2) Bloqueado na ficha (igreja)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id)))) then
        return false;
      end if;
      select module_code into v_mod from app.access_module_functions where permission_id = v_pid;
      if v_mod is null then
        return app.has_permission(p_permission_code, p_church_id);   -- função que ainda não está em Módulos e níveis: como hoje
      end if;
      select array_agg(ap.code) filter (where ap.role_group = 'jornada'), array_agg(ap.code) filter (where ap.code = 'secretary')
        into v_lv, v_adic
        from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
       where upa.church_user_access_id = v_cua and (upa.valid_from is null or upa.valid_from <= now())
         and (upa.valid_until is null or upa.valid_until > now());
      v_lv := coalesce(v_lv, array['volunteer_level']);
      -- 3) nível: módulo ligado no nível e função ligada para o nível
      if exists (select 1 from unnest(v_lv) l(code)
                  where coalesce((select x.enabled from app.level_modules x where x.church_id = p_church_id and x.level_code = l.code and x.module_code = v_mod),
                                 (select x.enabled from app.level_modules x where x.church_id is null and x.level_code = l.code and x.module_code = v_mod), false)
                    and coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = l.code and d.permission_id = v_pid),
                                 (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = v_pid), false)) then
        return true;
      end if;
      -- 4) módulo adicional (Secretaria)
      if exists (select 1 from unnest(coalesce(v_adic, '{}'::text[])) a(code)
                  where coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = a.code and d.permission_id = v_pid),
                                 (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = a.code and d.permission_id = v_pid), false)) then
        return true;
      end if;
      -- 5) Liberado na ficha (igreja)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id)))) then
        return true;
      end if;
      -- 6) perfis que não são nível nem módulo adicional (perfis da igreja, equipe de ministério): como hoje, até a PERFIS_FIM
      if exists (select 1 from app.user_profile_assignments upa
                   join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
                   join app.profile_permissions pp on pp.profile_id = ap.id and pp.permission_id = v_pid and pp.effect = 'allow' and pp.requires_additional_authorization = false
                  where upa.church_user_access_id = v_cua and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
                    and not (ap.church_id is null and ap.code = any (v_fora))) then
        return true;
      end if;
      if exists (select 1 from app.access_profiles x where x.church_id = p_church_id and x.kind <> 'system' and x.is_active)
         and exists (select 1 from app.user_accounts ua cross join lateral private.v39_min_profile_ids(p_church_id, ua.person_id) m
                       join app.profile_permissions pp on pp.profile_id = m.profile_id and pp.permission_id = v_pid and pp.effect = 'allow' and pp.requires_additional_authorization = false
                      where ua.id = v_me) then
        return true;
      end if;
      return false;
    end $f$;
  revoke all on function private.v39_pode(uuid, text) from public, anon, authenticated;

  -- 4. funções que passam a perguntar à regra única (troca exata de cada trecho; cada trecho tem que aparecer 1 vez)
  create temp table t_am2 (fn text, pat text, novo text) on commit drop;
  insert into t_am2 values
    ('app.save_worship_service(uuid,uuid,jsonb,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'worship.create')$p$),
    ('app.v39_save_church_event(uuid,uuid,jsonb)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary']::text[])$p$, $p$private.v39_pode(p_church_id,'worship.create')$p$),
    ('app.save_worship_attendance(uuid,jsonb,text)', $p$private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(v_w.church_id,'worship.create')$p$),
    ('app.save_worship_attendance(uuid,jsonb,text)', $p$private.has_active_profile_in_church(v_w.church_id,array['volunteer']) or app.has_permission('worship.attendance.manage',v_w.church_id)$p$, $p$private.v39_pode(v_w.church_id,'worship.attendance.manage')$p$),
    ('app.get_worship_service(uuid)', $p$private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',v_w.church_id)$p$, $p$private.v39_pode(v_w.church_id,'worship.view')$p$),
    ('app.list_worship_services(uuid,date,date,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',p_church_id)$p$, $p$private.v39_pode(p_church_id,'worship.view')$p$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'people.update')$p$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)', $p$private.has_active_profile_in_church(p_church_id,array['volunteer']) or app.has_permission('people.create',p_church_id)$p$, $p$private.v39_pode(p_church_id,'people.create')$p$),
    ('app.get_person_consents(uuid,uuid)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'people.view_restricted')$p$),
    ('app.revoke_person_consent(uuid,text)', $p$private.has_active_profile_in_church(v_c.church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(v_c.church_id,'people.update')$p$),
    ('app.v39_pode_editar_pessoa(uuid,uuid)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$),
    ('app.v39_journey_stages(uuid)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.journey.manage')$p$),
    ('app.v39_journey_stages_save(uuid,jsonb)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.journey.manage')$p$),
    ('app.get_person(uuid,uuid)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.get_person_photo(uuid,uuid)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.list_people(uuid,text,text,uuid,text,text,integer,integer,text,integer,integer)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.set_person_cpf(uuid,uuid,text,text)', $p$app.has_permission('people.update', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$),
    ('app.set_person_cpf(uuid,uuid,text,text)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.update_person(uuid,uuid,timestamp with time zone,jsonb)', $p$app.has_permission('people.update',p_church_id,'church',p_church_id)$p$, $p$private.v39_pode(p_church_id,'people.update')$p$),
    ('app.v39_privacy_request_create(uuid,uuid,text,text)', $p$app.has_permission('people.update', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$);
  for v_f in select distinct fn from t_am2 order by 1 loop
    v_d := pg_get_functiondef(v_f::regprocedure);
    insert into private.acesso_mod2_backup (fname, def) values (v_f, v_d);
    for r in select * from t_am2 where fn = v_f loop
      if (length(v_d) - length(replace(v_d, r.pat, ''))) / length(r.pat) <> 1 then
        raise exception 'ACESSO_MOD_2: % mudou (trecho %)', v_f, left(r.pat, 80);
      end if;
      v_d := replace(v_d, r.pat, r.novo);
    end loop;
    execute v_d;
  end loop;

  -- Treinamentos (fora do Instituto): Pastor por padrão, pela regra única. Treinamentos do Instituto seguem como hoje (INST_PERM_1).
  insert into private.acesso_mod2_backup (fname, def) values ('private.v39_trn_manage(uuid,text)', pg_get_functiondef('private.v39_trn_manage(uuid,text)'::regprocedure));
  create or replace function private.v39_trn_manage(p_church uuid, p_scope text) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select case when p_scope = 'inst' then private.has_active_profile_in_church(p_church, array['master','pastor','secretary'])
                else private.v39_pode(p_church, 'general_meetings.create') end
  $f$;

  -- 7. módulos que passam a "pronto" (liga/desliga por nível)
  update app.access_modules set ready = true where code in ('cultos', 'pessoas', 'pastoral', 'training') and not ready;
  get diagnostics v_n = row_count;
  if v_n <> 4 then raise exception 'ACESSO_MOD_2: esperava 4 módulos para ligar, achei %', v_n; end if;

  -- 6. menu pelo banco
  create function app.v39_my_menu(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ch jsonb := '{}'::jsonb; r record;
    begin
      if app.current_user_account_id() is null or app.v39_cua_ativo(p_church_id, app.current_user_account_id()) is null then
        return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', '{}'::jsonb);
      end if;
      for r in select f.menu_key, p.code from app.access_module_functions f join app.permissions p on p.id = f.permission_id where f.menu_key is not null loop
        v_ch := v_ch || jsonb_build_object(r.menu_key, private.v39_pode(p_church_id, r.code));
      end loop;
      -- recados grava junto com o culto: precisa também de "Criar e liberar cultos e eventos"
      v_ch := v_ch || jsonb_build_object('recados', coalesce((v_ch->>'recados')::boolean, false) and coalesce((v_ch->>'eventos')::boolean, false));
      return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', v_ch);
    end $f$;
  revoke all on function app.v39_my_menu(uuid) from public, anon;
  grant execute on function app.v39_my_menu(uuid) to authenticated;

  -- 7. tela Módulos e níveis
  create function app.v39_level_functions_get(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return jsonb_build_object(
        'podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'funcoes', coalesce((select jsonb_agg(jsonb_build_object(
              'modulo', f.module_code, 'code', p.code, 'nome', p.name, 'descricao', p.description, 'chave', f.menu_key,
              'critica', f.critical, 'ordem', f.sort_order,
              'niveis', (select jsonb_object_agg(l.code,
                  coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = l.code and d.permission_id = p.id),
                           (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = p.id), false))
                  from unnest(array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary']) l(code)),
              'ajustado', exists (select 1 from app.level_permission_defaults d where d.church_id = p_church_id and d.permission_id = p.id))
            order by m.sort_order, f.sort_order)
          from app.access_module_functions f join app.permissions p on p.id = f.permission_id join app.access_modules m on m.code = f.module_code), '[]'::jsonb));
    end $f$;
  revoke all on function app.v39_level_functions_get(uuid) from public, anon;
  grant execute on function app.v39_level_functions_get(uuid) to authenticated;

  create function app.v39_level_function_set(p_church_id uuid, p_level_code text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_reason text := nullif(btrim(p_reason), ''); v_pid uuid; v_f app.access_module_functions%rowtype; v_ready boolean;
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera as funcoes dos niveis');
      end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if p_level_code is null or p_level_code not in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor') then
        perform app.raise_domain_error('LEVEL_INVALID', 'Nivel invalido');
      end if;
      if p_level_code = 'pastor' then perform app.raise_domain_error('LEVEL_LOCKED', 'O Pastor tem todas as funcoes'); end if;
      select id into v_pid from app.permissions where code = p_permission_code and is_active;
      select * into v_f from app.access_module_functions where permission_id = v_pid;
      if v_pid is null or v_f.module_code is null then perform app.raise_domain_error('FUNCTION_INVALID', 'Funcao invalida'); end if;
      if v_f.critical then perform app.raise_domain_error('FUNCTION_LOCKED', 'Funcao critica: so o Pastor'); end if;
      select ready into v_ready from app.access_modules where code = v_f.module_code and is_active;
      if not coalesce(v_ready, false) then perform app.raise_domain_error('MODULE_NOT_READY', 'Este modulo entra numa proxima etapa'); end if;
      insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason, updated_at, updated_by_user_account_id)
      values (p_church_id, p_level_code, v_pid, p_allowed, v_reason, now(), v_actor)
      on conflict (church_id, level_code, permission_id) where church_id is not null
      do update set allowed = excluded.allowed, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
      insert into app.level_permission_changes (church_id, level_code, permission_id, allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_level_code, v_pid, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'nivel', p_level_code, 'funcao', p_permission_code, 'ligado', p_allowed);
    end $f$;
  revoke all on function app.v39_level_function_set(uuid, text, text, boolean, text) from public, anon;
  grant execute on function app.v39_level_function_set(uuid, text, text, boolean, text) to authenticated;
end $a$;$q$;
  v_res := v_res || 'aplicado; ';

  -- R1: sondas reais idênticas
  v_err := 0; v_n := 0;
  for u in select * from t_us loop
    for s in select * from t_sonda loop
      v_r := case when s.n like 'trn%' then pg_temp.g_sub(u.au, s.q) else pg_temp.g_como(u.au, s.q) end; v_n := v_n + 1;
      select r into v_r2 from t_antes where au = u.au and n = s.n;
      if v_r is distinct from v_r2 then v_err := v_err + 1; raise notice 'R1 % (%): antes % / depois %', s.n, u.perfis, v_r2, v_r; end if;
    end loop;
  end loop;
  if v_err > 0 then raise exception 'FALHOU R1: % sonda(s) mudaram (veja os avisos)', v_err; end if;
  v_res := v_res || format('R1 %s sondas reais iguais (%s usuários); ', v_n, (select count(*) from t_us));

  -- R2: regra antiga × regra única
  v_err := 0; v_n := 0;
  for u in select * from t_us loop
    for s in select * from t_regra loop
      v_r := pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, s.p)); v_n := v_n + 1;
      select r into v_r2 from t_antes where au = u.au and n = 'regra:' || s.p;
      if v_r is distinct from v_r2 then v_err := v_err + 1; raise notice 'R2 % (%): antes % / depois %', s.p, u.perfis, v_r2, v_r; end if;
    end loop;
  end loop;
  if v_err > 0 then raise exception 'FALHOU R2: % permissão(ões) mudaram', v_err; end if;
  v_res := v_res || format('R2 %s permissões iguais; ', v_n);

  -- R3: menu do banco × menu do app de hoje
  v_err := 0;
  for u in select * from t_us loop
    v_menu := (pg_temp.g_como(u.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)))::jsonb -> 'chaves';
    for v_k in select k from unnest(array['visitantes','eventos','recados','consulta','agendaPastoral','cursos','usuarios','config']) k loop
      select r into v_r2 from t_antes where au = u.au and n = 'menu:' || v_k;
      if (v_menu->>v_k) is distinct from v_r2 then v_err := v_err + 1; raise notice 'R3 % (%): app % / banco %', v_k, u.perfis, v_r2, v_menu->>v_k; end if;
    end loop;
  end loop;
  if v_err > 0 then raise exception 'FALHOU R3: % chave(s) do menu diferentes', v_err; end if;
  v_res := v_res || 'R3 menu do banco igual ao do app para todos; ';

  -- R4: Secretaria simulada num voluntário (só nesta transação)
  if v_vol.au is not null then
    insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
    select v_vol.cua, id, 'teste ACESSO_MOD_2' from app.access_profiles where code = 'secretary' and church_id is null;
    v_menu := (pg_temp.g_como(v_vol.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)))::jsonb -> 'chaves';
    if v_menu->>'eventos' is distinct from 'true' or v_menu->>'recados' is distinct from 'true' or v_menu->>'consulta' is distinct from 'true' or v_menu->>'agendaPastoral' is distinct from 'true'
       or v_menu->>'cursos' is distinct from 'false' or v_menu->>'usuarios' is distinct from 'false' or v_menu->>'config' is distinct from 'false' then
      raise exception 'FALHOU R4 menu da Secretaria: %', v_menu;
    end if;
    v_r := pg_temp.g_como(v_vol.au, format('select app.save_worship_service(%L::uuid, null, %L::jsonb, null)::text', v_ch, '{"status":"zzz"}'));
    if v_r not like '%WORSHIP_STATUS_INVALID%' then raise exception 'FALHOU R4 Secretaria não passa da permissão de culto: %', v_r; end if;
    v_r := pg_temp.g_como(v_vol.au, format('select app.v39_journey_stages(%L::uuid)->>%L', v_ch, 'podeEditar'));
    if v_r is distinct from 'true' then raise exception 'FALHOU R4 Secretaria sem jornada: %', v_r; end if;
    delete from app.user_profile_assignments where church_user_access_id = v_vol.cua and assignment_reason = 'teste ACESSO_MOD_2';
    v_res := v_res || 'R4 Secretaria pelo módulo adicional (cultos, recados, consulta, agenda, jornada; sem cursos/usuários/config); ';
  else
    v_res := v_res || 'R4 sem voluntário com conta (pulado); ';
  end if;

  -- R5: o master muda função e módulo por nível; vale na hora
  if v_vol.au is not null then
    v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'volunteer_level', 'worship.attendance.manage', 'teste R5'));
    if v_r like 'X:%' then raise exception 'FALHOU R5 master não desligou: %', v_r; end if;
    v_menu := (pg_temp.g_como(v_vol.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)))::jsonb -> 'chaves';
    if v_menu->>'visitantes' is distinct from 'false' then raise exception 'FALHOU R5 menu continuou com visitantes'; end if;
    if pg_temp.g_sub(v_vol.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'worship.attendance.manage')) <> 'false' then raise exception 'FALHOU R5 gravação continuou liberada'; end if;
    v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'worship.attendance.manage', 'teste R5 volta'));
    if pg_temp.g_sub(v_vol.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'worship.attendance.manage')) <> 'true' then raise exception 'FALHOU R5 não voltou'; end if;
    -- desligar o módulo Cultos no nível tira a função mesmo ligada
    v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'volunteer_level', 'cultos', 'teste R5 módulo'));
    if v_r like 'X:%' then raise exception 'FALHOU R5 módulo Cultos não desligou (pronto?): %', v_r; end if;
    if pg_temp.g_sub(v_vol.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'worship.view')) <> 'false' then raise exception 'FALHOU R5 módulo desligado e função valendo'; end if;
    v_r := pg_temp.g_como(v_vol.au, format('select app.list_worship_services(%L::uuid, null, null, null)::text', v_ch));
    if v_r not like 'X:%' then raise exception 'FALHOU R5 lista de cultos com módulo desligado'; end if;
    v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'cultos', 'teste R5 módulo volta'));
    -- ligar Treinamentos para o Líder: precisa do módulo e da função
    v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'general_meetings.create', 'teste R5 líder'));
    if v_r like 'X:%' then raise exception 'FALHOU R5 função de treinamento para o líder: %', v_r; end if;
  end if;
  -- travas
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'pastor', 'worship.create', 'teste'));
  if v_r not like 'X:LEVEL_LOCKED%' then raise exception 'FALHOU R5 pastor alterável: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'access.view', 'teste'));
  if v_r not like 'X:FUNCTION_LOCKED%' then raise exception 'FALHOU R5 crítica alterável: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'secretary', 'worship.create', 'teste'));
  if v_r not like 'X:LEVEL_INVALID%' then raise exception 'FALHOU R5 Secretaria alterável aqui (é na ADIC_1): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'worship.create', ' '));
  if v_r not like 'X:REASON_REQUIRED%' then raise exception 'FALHOU R5 sem motivo aceito: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'gcs.view', 'teste'));
  if v_r not like 'X:FUNCTION_INVALID%' then raise exception 'FALHOU R5 função de outro módulo aceita: %', v_r; end if;
  if v_pas.au is not null then
    v_r := pg_temp.g_como(v_pas.au, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'worship.create', 'teste'));
    if v_r not like 'X:PERMISSION_DENIED%' then raise exception 'FALHOU R5 pastor alterou: %', v_r; end if;
    v_r := pg_temp.g_como(v_pas.au, format('select jsonb_array_length(app.v39_level_functions_get(%L::uuid)->%L)::text', v_ch, 'funcoes'));
    if v_r is distinct from '11' then raise exception 'FALHOU R5 pastor não vê as 11 funções: %', v_r; end if;
  end if;
  if v_vol.au is not null then
    v_r := pg_temp.g_como(v_vol.au, format('select app.v39_level_functions_get(%L::uuid)::text', v_ch));
    if v_r not like 'X:PERMISSION_DENIED%' then raise exception 'FALHOU R5 voluntário vê a tela'; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select (app.v39_level_functions_get(%L::uuid)->>%L)', v_ch, 'podeAlterar'));
  if v_r is distinct from 'true' then raise exception 'FALHOU R5 master sem podeAlterar'; end if;
  v_res := v_res || 'R5 função e módulo por nível valem na hora; travas ok (pastor, críticas, Secretaria, motivo, só master); ';

  -- R6: Bloqueado e Liberado na ficha
  if v_pas.au is not null then
    insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, granted_by_user_account_id)
    select v_pas.cua, id, 'deny', 'church', v_ch, 'teste R6', (select uid from t_us where au = v_master) from app.permissions where code = 'worship.create';
    if pg_temp.g_sub(v_pas.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'worship.create')) <> 'false' then raise exception 'FALHOU R6 Bloqueado não vale para o pastor'; end if;
    delete from app.user_permission_overrides where justification = 'teste R6';
  end if;
  if v_vol.au is not null then
    insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, granted_by_user_account_id)
    select v_vol.cua, id, 'allow', 'church', v_ch, 'teste R6', (select uid from t_us where au = v_master) from app.permissions where code = 'people.view_restricted';
    v_menu := (pg_temp.g_como(v_vol.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)))::jsonb -> 'chaves';
    if v_menu->>'consulta' is distinct from 'true' then raise exception 'FALHOU R6 Liberado não abre a consulta'; end if;
    delete from app.user_permission_overrides where justification = 'teste R6';
  end if;
  v_res := v_res || 'R6 Bloqueado e Liberado valem; ';

  -- R7: aplicar 2x recusado; reverter recusa com histórico; reverter volta idêntico
  begin
    execute $q$do $a$
declare
  v_d text; v_f text; v_n int; r record;
begin
  if to_regclass('app.level_modules') is null then raise exception 'ACESSO_MOD_2 precisa do ACESSO_MOD_1 aplicado'; end if;
  if to_regclass('private.acesso_mod2_backup') is not null or to_regclass('app.level_permission_defaults') is not null
     or exists (select 1 from app.permissions where code in ('people.journey.manage', 'pastoral.schedule')) then
    raise exception 'ACESSO_MOD_2 já foi aplicado';
  end if;

  create table private.acesso_mod2_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.acesso_mod2_backup from public, anon, authenticated;

  -- 5. permissões novas (master e pastor recebem, como as outras)
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('people.journey.manage', 'Editar as etapas da jornada', 'Mudar os nomes e a ordem das etapas da jornada das pessoas da igreja.', 'people', 'manage', 'standard'),
    ('pastoral.schedule', 'Agendar atendimentos pastorais', 'Ver a agenda pastoral e marcar atendimentos.', 'pastoral', 'create', 'personal');
  insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
  select ap.id, p.id, 'allow', false from app.access_profiles ap cross join app.permissions p
   where ap.code in ('master', 'pastor') and ap.church_id is null and p.code in ('people.journey.manage', 'pastoral.schedule');

  -- 1. funções de cada módulo do nível
  create table app.access_module_functions (
    module_code text not null references app.access_modules(code),
    permission_id uuid not null references app.permissions(id),
    menu_key text,
    sort_order integer not null,
    critical boolean not null default false,
    primary key (module_code, permission_id),
    constraint access_module_functions_perm_uk unique (permission_id));
  alter table app.access_module_functions enable row level security;
  revoke all on app.access_module_functions from public, anon, authenticated;
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select f.m, p.id, f.k, f.o, f.c from (values
      ('cultos',   'worship.view',              null,             10, false),
      ('cultos',   'worship.attendance.manage', 'visitantes',     20, false),
      ('cultos',   'worship.create',            'eventos',        30, false),
      ('cultos',   'worship.update',            'recados',        40, false),
      ('pessoas',  'people.view_restricted',    'consulta',       10, false),
      ('pessoas',  'people.update',             null,             20, false),
      ('pessoas',  'people.journey.manage',     null,             30, false),
      ('pastoral', 'pastoral.schedule',         'agendaPastoral', 10, false),
      ('training', 'general_meetings.create',   'cursos',         10, false),
      ('access',   'access.request.approve',    'usuarios',       10, true),
      ('config',   'access.view',               'config',         10, true)) f(m, code, k, o, c)
    join app.permissions p on p.code = f.code;
  get diagnostics v_n = row_count;
  if v_n <> 11 then raise exception 'ACESSO_MOD_2: esperava 11 funções, achei %', v_n; end if;

  -- 2. função × nível (padrão do sistema igual a hoje) e histórico
  create table app.level_permission_defaults (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    level_code text not null check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary')),
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    reason text,
    updated_at timestamptz not null default now(),
    updated_by_user_account_id uuid references app.user_accounts(id));
  create unique index level_permission_defaults_padrao_uk on app.level_permission_defaults (level_code, permission_id) where church_id is null;
  create unique index level_permission_defaults_igreja_uk on app.level_permission_defaults (church_id, level_code, permission_id) where church_id is not null;
  alter table app.level_permission_defaults enable row level security;
  revoke all on app.level_permission_defaults from public, anon, authenticated;

  create table app.level_permission_changes (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    level_code text not null,
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    reason text not null,
    changed_by_user_account_id uuid not null references app.user_accounts(id),
    changed_at timestamptz not null default now());
  alter table app.level_permission_changes enable row level security;
  revoke all on app.level_permission_changes from public, anon, authenticated;

  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, f.permission_id,
         case
           when p.code in ('worship.view', 'worship.attendance.manage') then true                       -- todos os níveis e a Secretaria
           when p.code in ('general_meetings.create', 'access.request.approve', 'access.view') then l.code = 'pastor'
           else l.code in ('pastor', 'secretary')                                                      -- criar culto, recados, consulta, editar, jornada, agenda
         end,
         'ACESSO_MOD_2: igual a hoje'
    from app.access_module_functions f join app.permissions p on p.id = f.permission_id
   cross join unnest(array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary']) l(code);

  -- 3. a regra única
  create function private.v39_pode(p_church_id uuid, p_permission_code text) returns boolean
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare
      v_me uuid := app.current_user_account_id(); v_cua uuid; v_pid uuid; v_mod text; v_lv text[]; v_adic text[];
      v_fora text[] := array['master', 'volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'volunteer', 'secretary', 'treasury', 'health_professional'];
    begin
      if v_me is null or p_church_id is null or p_permission_code is null then return false; end if;
      if not exists (select 1 from app.user_accounts where id = v_me and status = 'active') then return false; end if;
      select c.id into v_cua from app.church_user_access c
       where c.church_id = p_church_id and c.user_account_id = v_me and c.status = 'active' and (c.ended_at is null or c.ended_at > now())
       order by c.started_at desc nulls last limit 1;
      if v_cua is null then return false; end if;
      -- 1) master
      if private.has_active_profile_in_church(p_church_id, array['master']) then return true; end if;
      select id into v_pid from app.permissions where code = p_permission_code and is_active;
      if v_pid is null then return false; end if;
      -- 2) Bloqueado na ficha (igreja)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id)))) then
        return false;
      end if;
      select module_code into v_mod from app.access_module_functions where permission_id = v_pid;
      if v_mod is null then
        return app.has_permission(p_permission_code, p_church_id);   -- função que ainda não está em Módulos e níveis: como hoje
      end if;
      select array_agg(ap.code) filter (where ap.role_group = 'jornada'), array_agg(ap.code) filter (where ap.code = 'secretary')
        into v_lv, v_adic
        from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
       where upa.church_user_access_id = v_cua and (upa.valid_from is null or upa.valid_from <= now())
         and (upa.valid_until is null or upa.valid_until > now());
      v_lv := coalesce(v_lv, array['volunteer_level']);
      -- 3) nível: módulo ligado no nível e função ligada para o nível
      if exists (select 1 from unnest(v_lv) l(code)
                  where coalesce((select x.enabled from app.level_modules x where x.church_id = p_church_id and x.level_code = l.code and x.module_code = v_mod),
                                 (select x.enabled from app.level_modules x where x.church_id is null and x.level_code = l.code and x.module_code = v_mod), false)
                    and coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = l.code and d.permission_id = v_pid),
                                 (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = v_pid), false)) then
        return true;
      end if;
      -- 4) módulo adicional (Secretaria)
      if exists (select 1 from unnest(coalesce(v_adic, '{}'::text[])) a(code)
                  where coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = a.code and d.permission_id = v_pid),
                                 (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = a.code and d.permission_id = v_pid), false)) then
        return true;
      end if;
      -- 5) Liberado na ficha (igreja)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id)))) then
        return true;
      end if;
      -- 6) perfis que não são nível nem módulo adicional (perfis da igreja, equipe de ministério): como hoje, até a PERFIS_FIM
      if exists (select 1 from app.user_profile_assignments upa
                   join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
                   join app.profile_permissions pp on pp.profile_id = ap.id and pp.permission_id = v_pid and pp.effect = 'allow' and pp.requires_additional_authorization = false
                  where upa.church_user_access_id = v_cua and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
                    and not (ap.church_id is null and ap.code = any (v_fora))) then
        return true;
      end if;
      if exists (select 1 from app.access_profiles x where x.church_id = p_church_id and x.kind <> 'system' and x.is_active)
         and exists (select 1 from app.user_accounts ua cross join lateral private.v39_min_profile_ids(p_church_id, ua.person_id) m
                       join app.profile_permissions pp on pp.profile_id = m.profile_id and pp.permission_id = v_pid and pp.effect = 'allow' and pp.requires_additional_authorization = false
                      where ua.id = v_me) then
        return true;
      end if;
      return false;
    end $f$;
  revoke all on function private.v39_pode(uuid, text) from public, anon, authenticated;

  -- 4. funções que passam a perguntar à regra única (troca exata de cada trecho; cada trecho tem que aparecer 1 vez)
  create temp table t_am2 (fn text, pat text, novo text) on commit drop;
  insert into t_am2 values
    ('app.save_worship_service(uuid,uuid,jsonb,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'worship.create')$p$),
    ('app.v39_save_church_event(uuid,uuid,jsonb)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary']::text[])$p$, $p$private.v39_pode(p_church_id,'worship.create')$p$),
    ('app.save_worship_attendance(uuid,jsonb,text)', $p$private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(v_w.church_id,'worship.create')$p$),
    ('app.save_worship_attendance(uuid,jsonb,text)', $p$private.has_active_profile_in_church(v_w.church_id,array['volunteer']) or app.has_permission('worship.attendance.manage',v_w.church_id)$p$, $p$private.v39_pode(v_w.church_id,'worship.attendance.manage')$p$),
    ('app.get_worship_service(uuid)', $p$private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',v_w.church_id)$p$, $p$private.v39_pode(v_w.church_id,'worship.view')$p$),
    ('app.list_worship_services(uuid,date,date,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',p_church_id)$p$, $p$private.v39_pode(p_church_id,'worship.view')$p$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'people.update')$p$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)', $p$private.has_active_profile_in_church(p_church_id,array['volunteer']) or app.has_permission('people.create',p_church_id)$p$, $p$private.v39_pode(p_church_id,'people.create')$p$),
    ('app.get_person_consents(uuid,uuid)', $p$private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id,'people.view_restricted')$p$),
    ('app.revoke_person_consent(uuid,text)', $p$private.has_active_profile_in_church(v_c.church_id,array['master','pastor','secretary'])$p$, $p$private.v39_pode(v_c.church_id,'people.update')$p$),
    ('app.v39_pode_editar_pessoa(uuid,uuid)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$),
    ('app.v39_journey_stages(uuid)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.journey.manage')$p$),
    ('app.v39_journey_stages_save(uuid,jsonb)', $p$private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])$p$, $p$private.v39_pode(p_church_id, 'people.journey.manage')$p$),
    ('app.get_person(uuid,uuid)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.get_person_photo(uuid,uuid)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.list_people(uuid,text,text,uuid,text,text,integer,integer,text,integer,integer)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.set_person_cpf(uuid,uuid,text,text)', $p$app.has_permission('people.update', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$),
    ('app.set_person_cpf(uuid,uuid,text,text)', $p$app.has_permission('people.view_restricted', p_church_id, 'church', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.view_restricted')$p$),
    ('app.update_person(uuid,uuid,timestamp with time zone,jsonb)', $p$app.has_permission('people.update',p_church_id,'church',p_church_id)$p$, $p$private.v39_pode(p_church_id,'people.update')$p$),
    ('app.v39_privacy_request_create(uuid,uuid,text,text)', $p$app.has_permission('people.update', p_church_id)$p$, $p$private.v39_pode(p_church_id, 'people.update')$p$);
  for v_f in select distinct fn from t_am2 order by 1 loop
    v_d := pg_get_functiondef(v_f::regprocedure);
    insert into private.acesso_mod2_backup (fname, def) values (v_f, v_d);
    for r in select * from t_am2 where fn = v_f loop
      if (length(v_d) - length(replace(v_d, r.pat, ''))) / length(r.pat) <> 1 then
        raise exception 'ACESSO_MOD_2: % mudou (trecho %)', v_f, left(r.pat, 80);
      end if;
      v_d := replace(v_d, r.pat, r.novo);
    end loop;
    execute v_d;
  end loop;

  -- Treinamentos (fora do Instituto): Pastor por padrão, pela regra única. Treinamentos do Instituto seguem como hoje (INST_PERM_1).
  insert into private.acesso_mod2_backup (fname, def) values ('private.v39_trn_manage(uuid,text)', pg_get_functiondef('private.v39_trn_manage(uuid,text)'::regprocedure));
  create or replace function private.v39_trn_manage(p_church uuid, p_scope text) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select case when p_scope = 'inst' then private.has_active_profile_in_church(p_church, array['master','pastor','secretary'])
                else private.v39_pode(p_church, 'general_meetings.create') end
  $f$;

  -- 7. módulos que passam a "pronto" (liga/desliga por nível)
  update app.access_modules set ready = true where code in ('cultos', 'pessoas', 'pastoral', 'training') and not ready;
  get diagnostics v_n = row_count;
  if v_n <> 4 then raise exception 'ACESSO_MOD_2: esperava 4 módulos para ligar, achei %', v_n; end if;

  -- 6. menu pelo banco
  create function app.v39_my_menu(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ch jsonb := '{}'::jsonb; r record;
    begin
      if app.current_user_account_id() is null or app.v39_cua_ativo(p_church_id, app.current_user_account_id()) is null then
        return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', '{}'::jsonb);
      end if;
      for r in select f.menu_key, p.code from app.access_module_functions f join app.permissions p on p.id = f.permission_id where f.menu_key is not null loop
        v_ch := v_ch || jsonb_build_object(r.menu_key, private.v39_pode(p_church_id, r.code));
      end loop;
      -- recados grava junto com o culto: precisa também de "Criar e liberar cultos e eventos"
      v_ch := v_ch || jsonb_build_object('recados', coalesce((v_ch->>'recados')::boolean, false) and coalesce((v_ch->>'eventos')::boolean, false));
      return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', v_ch);
    end $f$;
  revoke all on function app.v39_my_menu(uuid) from public, anon;
  grant execute on function app.v39_my_menu(uuid) to authenticated;

  -- 7. tela Módulos e níveis
  create function app.v39_level_functions_get(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return jsonb_build_object(
        'podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'funcoes', coalesce((select jsonb_agg(jsonb_build_object(
              'modulo', f.module_code, 'code', p.code, 'nome', p.name, 'descricao', p.description, 'chave', f.menu_key,
              'critica', f.critical, 'ordem', f.sort_order,
              'niveis', (select jsonb_object_agg(l.code,
                  coalesce((select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = l.code and d.permission_id = p.id),
                           (select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = p.id), false))
                  from unnest(array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary']) l(code)),
              'ajustado', exists (select 1 from app.level_permission_defaults d where d.church_id = p_church_id and d.permission_id = p.id))
            order by m.sort_order, f.sort_order)
          from app.access_module_functions f join app.permissions p on p.id = f.permission_id join app.access_modules m on m.code = f.module_code), '[]'::jsonb));
    end $f$;
  revoke all on function app.v39_level_functions_get(uuid) from public, anon;
  grant execute on function app.v39_level_functions_get(uuid) to authenticated;

  create function app.v39_level_function_set(p_church_id uuid, p_level_code text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_reason text := nullif(btrim(p_reason), ''); v_pid uuid; v_f app.access_module_functions%rowtype; v_ready boolean;
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera as funcoes dos niveis');
      end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if p_level_code is null or p_level_code not in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor') then
        perform app.raise_domain_error('LEVEL_INVALID', 'Nivel invalido');
      end if;
      if p_level_code = 'pastor' then perform app.raise_domain_error('LEVEL_LOCKED', 'O Pastor tem todas as funcoes'); end if;
      select id into v_pid from app.permissions where code = p_permission_code and is_active;
      select * into v_f from app.access_module_functions where permission_id = v_pid;
      if v_pid is null or v_f.module_code is null then perform app.raise_domain_error('FUNCTION_INVALID', 'Funcao invalida'); end if;
      if v_f.critical then perform app.raise_domain_error('FUNCTION_LOCKED', 'Funcao critica: so o Pastor'); end if;
      select ready into v_ready from app.access_modules where code = v_f.module_code and is_active;
      if not coalesce(v_ready, false) then perform app.raise_domain_error('MODULE_NOT_READY', 'Este modulo entra numa proxima etapa'); end if;
      insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason, updated_at, updated_by_user_account_id)
      values (p_church_id, p_level_code, v_pid, p_allowed, v_reason, now(), v_actor)
      on conflict (church_id, level_code, permission_id) where church_id is not null
      do update set allowed = excluded.allowed, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
      insert into app.level_permission_changes (church_id, level_code, permission_id, allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_level_code, v_pid, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'nivel', p_level_code, 'funcao', p_permission_code, 'ligado', p_allowed);
    end $f$;
  revoke all on function app.v39_level_function_set(uuid, text, text, boolean, text) from public, anon;
  grant execute on function app.v39_level_function_set(uuid, text, text, boolean, text) to authenticated;
end $a$;$q$;
    raise exception 'FALHOU R7 aplicar duas vezes passou';
  exception when others then
    if sqlerrm like 'FALHOU%' then raise; end if;
  end;
  if exists (select 1 from app.level_permission_changes) then
    begin
      execute $q$do $r$
declare r record; v_n int;
begin
  if to_regclass('private.acesso_mod2_backup') is null then raise exception 'ACESSO_MOD_2 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_changes) or exists (select 1 from app.level_permission_defaults where church_id is not null) then
    raise exception 'ACESSO_MOD_2_reverter: o master já mudou funções por nível (app.level_permission_changes). Reverter apagaria esse histórico.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where p.code in ('people.journey.manage', 'pastoral.schedule')) then
    raise exception 'ACESSO_MOD_2_reverter: há exceção na ficha com as permissões novas (etapas da jornada ou agenda pastoral).';
  end if;
  select count(*) into v_n from private.acesso_mod2_backup;
  if v_n <> 18 then raise exception 'ACESSO_MOD_2_reverter: cópia incompleta (% de 18)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra única, que elas usam)
  for r in select * from private.acesso_mod2_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_level_function_set(uuid, text, text, boolean, text);
  drop function app.v39_level_functions_get(uuid);
  drop function app.v39_my_menu(uuid);
  drop function private.v39_pode(uuid, text);

  -- 3. módulos voltam a "próxima etapa"
  update app.access_modules set ready = false where code in ('cultos', 'pessoas', 'pastoral', 'training');

  -- 4. tabelas novas (só têm o padrão do sistema, conferido acima)
  drop table app.level_permission_changes;
  drop table app.level_permission_defaults;
  drop table app.access_module_functions;

  -- 5. permissões novas (sem uso, conferido acima)
  delete from app.profile_permissions where permission_id in (select id from app.permissions where code in ('people.journey.manage', 'pastoral.schedule'));
  delete from app.permissions where code in ('people.journey.manage', 'pastoral.schedule');

  drop table private.acesso_mod2_backup;
end $r$;$q$;
      raise exception 'FALHOU R7 reverter não recusou com histórico do master';
    exception when others then
      if sqlerrm like 'FALHOU%' then raise; end if;
    end;
  end if;
  delete from app.level_permission_changes;
  delete from app.level_permission_defaults where church_id is not null;
  delete from app.level_module_changes where reason like 'teste R5%';
  delete from app.level_modules where church_id = v_ch and module_code = 'cultos' and level_code = 'volunteer_level'
     and not exists (select 1 from app.level_module_changes c where c.church_id = v_ch and c.module_code = 'cultos' and c.level_code = 'volunteer_level');
  execute $q$do $r$
declare r record; v_n int;
begin
  if to_regclass('private.acesso_mod2_backup') is null then raise exception 'ACESSO_MOD_2 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_changes) or exists (select 1 from app.level_permission_defaults where church_id is not null) then
    raise exception 'ACESSO_MOD_2_reverter: o master já mudou funções por nível (app.level_permission_changes). Reverter apagaria esse histórico.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where p.code in ('people.journey.manage', 'pastoral.schedule')) then
    raise exception 'ACESSO_MOD_2_reverter: há exceção na ficha com as permissões novas (etapas da jornada ou agenda pastoral).';
  end if;
  select count(*) into v_n from private.acesso_mod2_backup;
  if v_n <> 18 then raise exception 'ACESSO_MOD_2_reverter: cópia incompleta (% de 18)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra única, que elas usam)
  for r in select * from private.acesso_mod2_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_level_function_set(uuid, text, text, boolean, text);
  drop function app.v39_level_functions_get(uuid);
  drop function app.v39_my_menu(uuid);
  drop function private.v39_pode(uuid, text);

  -- 3. módulos voltam a "próxima etapa"
  update app.access_modules set ready = false where code in ('cultos', 'pessoas', 'pastoral', 'training');

  -- 4. tabelas novas (só têm o padrão do sistema, conferido acima)
  drop table app.level_permission_changes;
  drop table app.level_permission_defaults;
  drop table app.access_module_functions;

  -- 5. permissões novas (sem uso, conferido acima)
  delete from app.profile_permissions where permission_id in (select id from app.permissions where code in ('people.journey.manage', 'pastoral.schedule'));
  delete from app.permissions where code in ('people.journey.manage', 'pastoral.schedule');

  drop table private.acesso_mod2_backup;
end $r$;$q$;
  execute 'select md5(pg_get_functiondef(''app.save_worship_service(uuid,uuid,jsonb,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_save_church_event(uuid,uuid,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.save_worship_attendance(uuid,jsonb,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_worship_service(uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.list_worship_services(uuid,date,date,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person_consents(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.revoke_person_consent(uuid,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_pode_editar_pessoa(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_journey_stages(uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_journey_stages_save(uuid,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.get_person_photo(uuid,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''app.list_people(uuid,text,text,uuid,text,text,integer,integer,text,integer,integer)''::regprocedure) || ''|'' || pg_get_functiondef(''app.set_person_cpf(uuid,uuid,text,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.update_person(uuid,uuid,timestamp with time zone,jsonb)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_privacy_request_create(uuid,uuid,text,text)''::regprocedure) || ''|'' || pg_get_functiondef(''private.v39_trn_manage(uuid,text)''::regprocedure)
             || ''|'' || (select count(*) from app.profile_permissions) || ''|'' || (select count(*) from app.permissions)
             || ''|'' || (select string_agg(code || '':'' || ready, '','' order by code) from app.access_modules))' into v_md5_depois;
  if v_md5_depois <> v_md5_antes then raise exception 'FALHOU R7 reverter não volta idêntico'; end if;
  v_res := v_res || 'R7 aplicar 2x recusado, reverter recusa com histórico e volta idêntico';

  raise exception 'TESTE ACESSO_MOD_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
