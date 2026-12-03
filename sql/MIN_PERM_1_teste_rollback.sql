-- MIN_PERM_1_teste_rollback: aplica o MIN_PERM_1, prova que ninguém ganha nem perde acesso, testa exceções e padrão,
-- roda o reverter e desfaz tudo no fim (raise exception). Gerado a partir de MIN_PERM_1_aplicar.sql e MIN_PERM_1_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE MIN_PERM_1 CONCLUIDO (nada foi gravado): M0 ... M7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_vol constant text[] := array['ministries.view','kids.checkin','kids.register','kids.child_profile','kids.consent'];
  v_lid constant text[] := array['ministries.schedules.manage','ministries.events.manage','ministries.members.manage','ministries.functions.manage','kids.graduate','kids.families.manage'];
  v_funcs constant text[] := array['v39_min_members','v39_min_events','v39_kids_rooms','v39_kids_event_rooms','v39_kids_schedule_summary','v39_kids_board','v39_kids_checkin','v39_kids_checkin_cancel','v39_kids_checkin_find','v39_kids_checkin_move','v39_kids_checkout','v39_kids_child_register','v39_kids_families','v39_kids_people_search','v39_kids_family_save','v39_kids_member_save','v39_kids_child_profile','v39_kids_child_profile_save','v39_kids_consent_set','v39_kids_room_save','v39_kids_event_room_save','v39_kids_event_room_staff_set','v39_kids_schedule_whatsapp_sent','v39_min_event_save','v39_min_member_set','v39_min_people_search','v39_min_function_save','v39_kids_child_graduate','v39_kids_transfer_decide'];
  v_md5_antes text; v_md5_depois text; v_r text; v_res text := ''; v_n int; v_tot int;
  u record; m record; c text; x record;
begin
  -- só o usuário (jwt) muda: as funções private.* são chamadas como dono, igual às RPCs que as usam
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  -- usuário + papel authenticated (como o app chama as RPCs)
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;

  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.person_id pid from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  create temp table t_min on commit drop as select id, name, kind from app.ministries where church_id = v_ch;
  create temp table t_antes (au text, min uuid, nivel text, ok boolean) on commit drop;
  create temp table t_rpc (au text, min uuid, rpc text, ok boolean) on commit drop;
  select md5(string_agg(pg_get_functiondef(p.oid), '|' order by p.proname)) into v_md5_antes
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where (n.nspname = 'app' and p.proname = any (v_funcs)) or (n.nspname = 'private' and p.proname = 'v39_min_need');

  -- M0: antes — portão com nível fixo e RPCs reais, para cada usuário × ministério
  for u in select * from t_us loop
    for m in select * from t_min loop
      foreach c in array array['volunteer','leader'] loop
        v_r := pg_temp.g_sub(u.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, m.id, c));
        insert into t_antes values (u.au, m.id, c, v_r not like 'X:%');
      end loop;
      v_r := pg_temp.g_como(u.au, format('select app.v39_min_members(%L::uuid, %L::uuid)::text', v_ch, m.id));
      insert into t_rpc values (u.au, m.id, 'v39_min_members', v_r not like 'X:%');
      if m.kind = 'kids' then
        v_r := pg_temp.g_como(u.au, format('select app.v39_kids_rooms(%L::uuid, %L::uuid)::text', v_ch, m.id));
        insert into t_rpc values (u.au, m.id, 'v39_kids_rooms', v_r not like 'X:%');
      end if;
    end loop;
  end loop;
  select count(*) filter (where ok), count(*) into v_n, v_tot from t_antes;
  v_res := v_res || format('M0 antes %s/%s passam; ', v_n, v_tot);

  -- aplica (mesmo corpo do MIN_PERM_1_aplicar.sql)
  execute $q$do $a$
declare
  -- v_mapa: função → {volunteer: permissão, leader: permissão}
  v_mapa jsonb := '{
    "v39_min_members": {"volunteer":"ministries.view"},
    "v39_min_events": {"volunteer":"ministries.view"},
    "v39_kids_rooms": {"volunteer":"ministries.view"},
    "v39_kids_event_rooms": {"volunteer":"ministries.view"},
    "v39_kids_schedule_summary": {"volunteer":"ministries.view"},
    "v39_kids_board": {"volunteer":"kids.checkin"},
    "v39_kids_checkin": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_cancel": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_find": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_move": {"volunteer":"kids.checkin"},
    "v39_kids_checkout": {"volunteer":"kids.checkin"},
    "v39_kids_child_register": {"volunteer":"kids.register"},
    "v39_kids_families": {"volunteer":"kids.register"},
    "v39_kids_people_search": {"volunteer":"kids.register"},
    "v39_kids_family_save": {"volunteer":"kids.register","leader":"kids.families.manage"},
    "v39_kids_member_save": {"volunteer":"kids.register","leader":"kids.families.manage"},
    "v39_kids_child_profile": {"volunteer":"kids.child_profile"},
    "v39_kids_child_profile_save": {"volunteer":"kids.child_profile"},
    "v39_kids_consent_set": {"volunteer":"kids.consent"},
    "v39_kids_room_save": {"leader":"ministries.schedules.manage"},
    "v39_kids_event_room_save": {"leader":"ministries.schedules.manage"},
    "v39_kids_event_room_staff_set": {"leader":"ministries.schedules.manage"},
    "v39_kids_schedule_whatsapp_sent": {"leader":"ministries.schedules.manage"},
    "v39_min_event_save": {"leader":"ministries.events.manage"},
    "v39_min_member_set": {"leader":"ministries.members.manage"},
    "v39_min_people_search": {"leader":"ministries.members.manage"},
    "v39_min_function_save": {"leader":"ministries.functions.manage"},
    "v39_kids_child_graduate": {"leader":"kids.graduate"},
    "v39_kids_transfer_decide": {"leader":"kids.graduate"}
  }'::jsonb;
  v_f text; v_oid oid; v_d text; v_novo text; v_k text;
begin
  if to_regclass('app.min_role_defaults') is not null then raise exception 'MIN_PERM_1 já foi aplicado (app.min_role_defaults existe)'; end if;
  if exists (select 1 from app.permissions where code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')) then
    raise exception 'MIN_PERM_1: alguma permissão nova já existe';
  end if;

  create table private.min_perm1_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.min_perm1_backup from public, anon, authenticated;

  -- 1. permissões novas
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('kids.checkin',            'Kids: check-in e check-out', 'Fazer check-in e check-out e trocar a criança de sala.', 'kids', 'manage', 'personal'),
    ('kids.register',           'Kids: cadastrar criança e família', 'Cadastrar criança, família e responsáveis.', 'kids', 'create', 'personal'),
    ('kids.child_profile',      'Kids: ficha da criança', 'Ver e editar a ficha da criança (saúde e autorizações).', 'kids', 'update', 'health'),
    ('kids.consent',            'Kids: consentimento do responsável', 'Registrar o consentimento do responsável (foto, dados).', 'kids', 'update', 'personal'),
    ('kids.graduate',           'Kids: próxima turma e trocas de escala', 'Passar a criança para a próxima turma e decidir pedidos de troca de escala.', 'kids', 'approve', 'personal'),
    ('kids.families.manage',    'Kids: inativar família', 'Inativar ou reativar a família e tirar uma pessoa da família.', 'kids', 'manage', 'personal'),
    ('ministries.events.manage','Criar e editar eventos do ministério', 'Criar e editar os eventos do ministério.', 'ministries', 'manage', 'standard');

  insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
  select ap.id, p.id, 'allow', false from app.access_profiles ap cross join app.permissions p
   where ap.code in ('master', 'pastor') and ap.church_id is null
     and p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and not exists (select 1 from app.profile_permissions x where x.profile_id = ap.id and x.permission_id = p.id);

  -- 2. padrão Líder × Voluntário
  create table app.min_role_defaults (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    role text not null check (role in ('lider', 'voluntario')),
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    updated_at timestamptz not null default now(),
    updated_by_user_account_id uuid references app.user_accounts(id),
    reason text);
  create unique index min_role_defaults_uq on app.min_role_defaults (coalesce(church_id, '00000000-0000-0000-0000-000000000000'::uuid), role, permission_id);
  create table app.min_role_defaults_history (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    role text not null,
    permission_id uuid not null references app.permissions(id),
    previous_allowed boolean, new_allowed boolean not null,
    reason text not null,
    changed_by_user_account_id uuid references app.user_accounts(id),
    changed_at timestamptz not null default now());
  alter table app.min_role_defaults enable row level security;
  alter table app.min_role_defaults_history enable row level security;
  revoke all on app.min_role_defaults, app.min_role_defaults_history from public, anon, authenticated;

  insert into app.min_role_defaults (church_id, role, permission_id, allowed, reason)
  select null, r.role, p.id,
         r.role = 'lider' or p.code in ('ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent'),
         'MIN_PERM_1: padrão de hoje'
    from app.permissions p cross join (values ('lider'), ('voluntario')) r(role)
   where p.code in ('ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent',
                    'ministries.schedules.manage','ministries.events.manage','ministries.members.manage','ministries.functions.manage',
                    'kids.graduate','kids.families.manage');
  if (select count(*) from app.min_role_defaults) <> 24 then raise exception 'MIN_PERM_1: padrão incompleto'; end if;

  -- 3. regra única
  create function private.v39_min_padrao(p_church_id uuid, p_role text, p_permission_id uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select coalesce(
      (select d.allowed from app.min_role_defaults d where d.church_id = p_church_id and d.role = p_role and d.permission_id = p_permission_id),
      (select d.allowed from app.min_role_defaults d where d.church_id is null and d.role = p_role and d.permission_id = p_permission_id),
      false)
  $f$;

  create function private.v39_min_pode(p_church_id uuid, p_ministry_id uuid, p_permission_code text) returns boolean
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_pid uuid; v_mod text; v_cua uuid; v_papel text;
    begin
      if p_church_id is null or p_permission_code is null or app.current_user_account_id() is null then return false; end if;
      if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;
      select p.id, p.module_code into v_pid, v_mod from app.permissions p
       where p.code = p_permission_code and p.module_code in ('ministries', 'kids') and p.is_active;
      if v_pid is null then return false; end if;
      -- master e pastor (ministries.manage): tudo, como o papel 'admin' de hoje
      if app.has_permission('ministries.manage', p_church_id) then return true; end if;
      if p_permission_code = 'ministries.manage' then return false; end if;   -- crítica
      if p_ministry_id is null then return false; end if;   -- fora do master/pastor, só dentro de um ministério
      if not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id) then return false; end if;
      v_cua := app.current_church_user_access_id(p_church_id);
      if v_cua is null then return false; end if;
      -- Bloqueado: na igreja toda ou só neste ministério
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id))
                         or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))) then
        return false;
      end if;
      v_papel := case private.v39_min_role(p_church_id, p_ministry_id) when 'leader' then 'lider' when 'volunteer' then 'voluntario' end;
      if v_papel is null then return false; end if;   -- só vale na equipe da pessoa
      if not private.v39_modulo_do_nivel(p_church_id, v_cua, case when v_mod = 'kids' then 'kids' else 'ministries' end) then return false; end if;
      -- Liberado só para esta pessoa (neste ministério ou na igreja toda)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id))
                         or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))) then
        return true;
      end if;
      return private.v39_min_padrao(p_church_id, v_papel, v_pid);
    end $f$;
  revoke all on function private.v39_min_padrao(uuid, text, uuid), private.v39_min_pode(uuid, uuid, text) from public, anon, authenticated;

  -- 4. v39_min_need aceita a permissão
  insert into private.min_perm1_backup (fname, def) values ('private.v39_min_need', pg_get_functiondef('private.v39_min_need(uuid,uuid,text)'::regprocedure));
  create or replace function private.v39_min_need(p_church_id uuid, p_ministry_id uuid, p_level text) returns text
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_role text := private.v39_min_role(p_church_id, p_ministry_id);
    begin
      if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
        perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
      end if;
      if p_ministry_id is not null and not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      if position('.' in coalesce(p_level, '')) > 0 then
        -- MIN_PERM_1: permissão da tabela Ministérios + Kids (padrão Líder × Voluntário + exceções da ficha)
        if not private.v39_min_pode(p_church_id, p_ministry_id, p_level) then
          perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste ministerio');
        end if;
        return v_role;
      end if;
      if v_role is null
         or (p_level = 'admin' and v_role <> 'admin')
         or (p_level = 'leader' and v_role not in ('admin','leader')) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste ministerio');
      end if;
      return v_role;
    end $f$;

  -- 5. as 29 funções passam a pedir a permissão
  for v_f in select jsonb_object_keys(v_mapa) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app' and p.proname = v_f;
    v_d := pg_get_functiondef(v_oid);
    insert into private.min_perm1_backup (fname, def) values ('app.' || v_f, v_d);
    v_novo := v_d;
    for v_k in select jsonb_object_keys(v_mapa->v_f) loop
      v_novo := regexp_replace(v_novo, '(v39_(min|kids)_need\([^;]*?)''' || v_k || '''', '\1''' || (v_mapa->v_f->>v_k) || '''', 'g');
      v_novo := regexp_replace(v_novo, '(v39_(min|kids)_need\([^;]*?)''' || v_k || '''', '\1''' || (v_mapa->v_f->>v_k) || '''', 'g');   -- 2ª chamada no mesmo comando (case)
    end loop;
    if v_novo = v_d then raise exception 'MIN_PERM_1: % sem troca', v_f; end if;
    if v_novo ~ 'v39_(min|kids)_need\([^;]*?''(volunteer|leader)''' then raise exception 'MIN_PERM_1: % ainda tem nível fixo', v_f; end if;
    execute v_novo;
  end loop;
  if (select count(*) from private.min_perm1_backup) <> 30 then raise exception 'MIN_PERM_1: esperava 30 funções'; end if;

  -- 6. RPCs da tela
  create function app.v39_min_role_defaults_get(p_church_id uuid) returns jsonb
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ordem constant text[] := array['ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent',
                                             'ministries.schedules.manage','ministries.events.manage','ministries.members.manage','ministries.functions.manage',
                                             'kids.graduate','kids.families.manage'];
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return jsonb_build_object('podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'funcoes', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description, 'modulo', p.module_code,
                 'lider', private.v39_min_padrao(p_church_id, 'lider', p.id), 'voluntario', private.v39_min_padrao(p_church_id, 'voluntario', p.id),
                 'ajustado', exists (select 1 from app.min_role_defaults d where d.church_id = p_church_id and d.permission_id = p.id))
                 order by array_position(v_ordem, p.code))
               from app.permissions p where p.code = any (v_ordem) and p.is_active), '[]'::jsonb),
        'critica', jsonb_build_object('code', 'ministries.manage', 'nome', 'Criar, editar ou inativar o ministério', 'quem', 'só master e pastor'));
    end $f$;

  create function app.v39_min_role_defaults_set(p_church_id uuid, p_role text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_prev boolean; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
      end if;
      if p_role is null or p_role not in ('lider', 'voluntario') or p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      select p.id into v_pid from app.permissions p where p.code = p_permission_code and p.is_active
         and exists (select 1 from app.min_role_defaults d where d.church_id is null and d.permission_id = p.id);
      if v_pid is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Funcao do ministerio invalida'); end if;
      v_prev := private.v39_min_padrao(p_church_id, p_role, v_pid);
      update app.min_role_defaults set allowed = p_allowed, updated_at = now(), updated_by_user_account_id = v_actor, reason = v_reason
       where church_id = p_church_id and role = p_role and permission_id = v_pid;
      if not found then
        insert into app.min_role_defaults (church_id, role, permission_id, allowed, updated_by_user_account_id, reason)
        values (p_church_id, p_role, v_pid, p_allowed, v_actor, v_reason);
      end if;
      insert into app.min_role_defaults_history (church_id, role, permission_id, previous_allowed, new_allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_role, v_pid, v_prev, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'papel', p_role, 'permissao', p_permission_code, 'liberado', p_allowed);
    end $f$;

  create function app.v39_min_member_access_get(p_church_id uuid, p_ministry_id uuid) returns jsonb
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve os acessos da equipe');
      end if;
      if not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      return jsonb_build_object(
        'funcoes', app.v39_min_role_defaults_get(p_church_id)->'funcoes',
        'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'papel', x.papel, 'temAcesso', x.cua is not null, 'excecoes', x.exc) order by x.nome)
          from (select distinct on (t.pid) t.pid, coalesce(pe.preferred_name, pe.full_name) nome, t.papel, cua.id cua,
                       coalesce((select jsonb_object_agg(p2.code, o.effect) from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                                  where o.church_user_access_id = cua.id and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id
                                    and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())), '{}'::jsonb) exc
                  from (select m.leader_person_id pid, 'lider' papel, 0 o from app.ministries m where m.id = p_ministry_id and m.leader_person_id is not null
                        union all select m.assistant_person_id, 'lider', 0 from app.ministries m where m.id = p_ministry_id and m.assistant_person_id is not null
                        union all select mm.person_id, case when mm.membership_type in ('leader','assistant','coordinator') then 'lider' else 'voluntario' end, 1
                          from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.church_id = p_church_id and mm.status = 'active') t
                  join app.people pe on pe.id = t.pid
                  left join app.user_accounts ua on ua.person_id = t.pid and ua.status = 'active'
                  left join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
                                                       and (cua.ended_at is null or cua.ended_at > now())
                 order by t.pid, t.o, cua.id nulls last) x), '[]'::jsonb));
    end $f$;

  create function app.v39_min_member_access_set(p_church_id uuid, p_ministry_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_cua uuid; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master libera acessos');
      end if;
      if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      select p.id into v_pid from app.permissions p where p.code = p_permission_code and p.is_active
         and exists (select 1 from app.min_role_defaults d where d.church_id is null and d.permission_id = p.id);
      if v_pid is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Funcao do ministerio invalida'); end if;
      if not exists (select 1 from app.ministries m where m.id = p_ministry_id and p_person_id in (m.leader_person_id, m.assistant_person_id))
         and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person_id and mm.status = 'active') then
        perform app.raise_domain_error('PERSON_NOT_IN_MINISTRY', 'A pessoa nao esta na equipe deste ministerio');
      end if;
      if exists (select 1 from app.user_accounts where id = v_actor and person_id = p_person_id) then
        perform app.raise_domain_error('SELF_CHANGE_DENIED', 'Nao e possivel alterar o proprio acesso');
      end if;
      select cua.id into v_cua from app.user_accounts ua
        join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       where ua.person_id = p_person_id and ua.status = 'active' order by cua.created_at desc limit 1;
      if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'A pessoa ainda nao tem acesso ao app'); end if;
      update app.user_permission_overrides o
         set revoked_at = now(), revoked_by_user_account_id = v_actor, revocation_reason = v_reason
       where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id and o.revoked_at is null;
      if p_mode <> 'padrao' then
        insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, granted_by_user_account_id)
        values (v_cua, v_pid, case p_mode when 'liberar' then 'allow' else 'deny' end, 'specific_record', p_ministry_id, v_reason, now(), v_actor);
      end if;
      return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
    end $f$;

  revoke all on function app.v39_min_role_defaults_get(uuid), app.v39_min_role_defaults_set(uuid, text, text, boolean, text),
                         app.v39_min_member_access_get(uuid, uuid), app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text) from public, anon;
  grant execute on function app.v39_min_role_defaults_get(uuid), app.v39_min_role_defaults_set(uuid, text, text, boolean, text),
                            app.v39_min_member_access_get(uuid, uuid), app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text) to authenticated;
end $a$$q$;

  -- M1: matriz — cada permissão da tabela dá o mesmo resultado que o nível de antes
  v_n := 0;
  for x in select a.au, a.min, a.nivel, a.ok from t_antes a loop
    foreach c in array (case when x.nivel = 'volunteer' then v_vol else v_lid end) loop
      v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, c));
      if (v_r not like 'X:%') <> x.ok then raise exception 'FALHOU M1 % no ministério % com %: antes %, depois %', x.au, x.min, c, x.ok, v_r; end if;
      v_n := v_n + 1;
    end loop;
    -- o nível antigo continua valendo
    v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, x.nivel));
    if (v_r not like 'X:%') <> x.ok then raise exception 'FALHOU M1 nível antigo % %', x.au, x.nivel; end if;
  end loop;
  v_res := v_res || format('M1 matriz igual (%s checagens); ', v_n);

  -- M2: RPCs reais iguais
  for x in select * from t_rpc loop
    v_r := pg_temp.g_como(x.au, format('select app.%s(%L::uuid, %L::uuid)::text', x.rpc, v_ch, x.min));
    if (v_r not like 'X:%') <> x.ok then raise exception 'FALHOU M2 % % %: antes %, depois %', x.rpc, x.au, x.min, x.ok, left(v_r, 60); end if;
  end loop;
  select count(*) into v_n from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'app' and p.proname = any (v_funcs) and pg_get_functiondef(p.oid) ~ 'v39_(min|kids)_need\([^;]*?''(ministries|kids)\.';
  if v_n <> 29 then raise exception 'FALHOU M2 só % das 29 funções pedem a permissão', v_n; end if;
  v_res := v_res || 'M2 RPCs iguais, 29 funções pela permissão; ';

  -- M3: exceção por pessoa (um voluntário de alguma equipe)
  select a.au, a.min, us.pid into x from t_antes a join t_antes l on l.au = a.au and l.min = a.min and l.nivel = 'leader' join t_us us on us.au = a.au
   where a.nivel = 'volunteer' and a.ok and not l.ok and a.au <> v_master limit 1;
  if x.au is null then raise exception 'FALHOU M3: nenhum voluntário de equipe para testar'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_member_access_set(%L::uuid, %L::uuid, %L::uuid, %L, %L, %L)::text', v_ch, x.min, x.pid, 'ministries.view', 'bloquear', 'teste MIN_PERM_1'));
  if v_r like 'X:%' then raise exception 'FALHOU M3 master bloqueia: %', v_r; end if;
  v_r := pg_temp.g_como(x.au, format('select app.v39_min_members(%L::uuid, %L::uuid)::text', v_ch, x.min));
  if v_r not like 'X:%PERMISSION_DENIED%' and v_r not like 'X:%Sem permissao%' then raise exception 'FALHOU M3 bloqueado ainda vê a equipe: %', left(v_r, 60); end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_member_access_set(%L::uuid, %L::uuid, %L::uuid, %L, %L, %L)::text', v_ch, x.min, x.pid, 'ministries.events.manage', 'liberar', 'teste MIN_PERM_1'));
  if v_r like 'X:%' then raise exception 'FALHOU M3 master libera: %', v_r; end if;
  v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, 'ministries.events.manage'));
  if v_r like 'X:%' then raise exception 'FALHOU M3 liberado não pode: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_member_access_get(%L::uuid, %L::uuid)::text', v_ch, x.min));
  if v_r like 'X:%' or v_r not like '%"ministries.events.manage": "allow"%' then raise exception 'FALHOU M3 ficha não mostra a exceção: %', left(v_r, 80); end if;
  foreach c in array array['ministries.view','ministries.events.manage'] loop
    v_r := pg_temp.g_como(v_master, format('select app.v39_min_member_access_set(%L::uuid, %L::uuid, %L::uuid, %L, %L, %L)::text', v_ch, x.min, x.pid, c, 'padrao', 'teste MIN_PERM_1 volta'));
    if v_r like 'X:%' then raise exception 'FALHOU M3 volta ao padrão: %', v_r; end if;
  end loop;
  v_r := pg_temp.g_como(x.au, format('select app.v39_min_members(%L::uuid, %L::uuid)::text', v_ch, x.min));
  if v_r like 'X:%' then raise exception 'FALHOU M3 padrão não voltou: %', left(v_r, 60); end if;
  v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, 'ministries.events.manage'));
  if v_r not like 'X:%' then raise exception 'FALHOU M3 liberação não saiu'; end if;
  v_res := v_res || 'M3 bloquear/liberar/padrão só da pessoa; ';

  -- M4: padrão da igreja (master) e recusas de quem não é master
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_role_defaults_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'voluntario', 'ministries.view', 'teste MIN_PERM_1'));
  if v_r like 'X:%' then raise exception 'FALHOU M4 master muda padrão: %', v_r; end if;
  v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, 'ministries.view'));
  if v_r not like 'X:%' then raise exception 'FALHOU M4 padrão desligado não vale'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_role_defaults_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'voluntario', 'ministries.view', 'teste MIN_PERM_1 volta'));
  v_r := pg_temp.g_sub(x.au, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, x.min, 'ministries.view'));
  if v_r like 'X:%' then raise exception 'FALHOU M4 padrão religado não vale: %', v_r; end if;
  v_r := pg_temp.g_como(x.au, format('select app.v39_min_role_defaults_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'voluntario', 'kids.graduate', 'teste'));
  if v_r not like 'X:%PERMISSION_DENIED%' and v_r not like 'X:%Somente%' then raise exception 'FALHOU M4 não-master mudou padrão: %', v_r; end if;
  v_r := pg_temp.g_como(x.au, format('select app.v39_min_member_access_set(%L::uuid, %L::uuid, %L::uuid, %L, %L, %L)::text', v_ch, x.min, x.pid, 'kids.graduate', 'liberar', 'teste'));
  if v_r not like 'X:%' then raise exception 'FALHOU M4 não-master liberou exceção'; end if;
  v_r := pg_temp.g_como(x.au, format('select app.v39_min_role_defaults_get(%L::uuid)::text', v_ch));
  if v_r not like 'X:%' then raise exception 'FALHOU M4 não-master leu o padrão'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_min_member_access_set(%L::uuid, %L::uuid, %L::uuid, %L, %L, %L)::text', v_ch, x.min, x.pid, 'ministries.manage', 'liberar', 'teste'));
  if v_r not like 'X:%' then raise exception 'FALHOU M4 crítica liberada por pessoa'; end if;
  v_res := v_res || 'M4 padrão só master, crítica travada; ';

  -- M5: master e pastor seguem com tudo; quem não é da equipe continua fora
  for m in select * from t_min loop
    v_r := pg_temp.g_sub(v_master, format('select private.v39_min_need(%L::uuid, %L::uuid, %L)', v_ch, m.id, 'kids.families.manage'));
    if v_r like 'X:%' then raise exception 'FALHOU M5 master perdeu acesso: %', v_r; end if;
  end loop;
  v_res := v_res || 'M5 master ok; ';

  -- M6: aplicar de novo é recusado
  begin
    execute $q$do $a$
declare
  -- v_mapa: função → {volunteer: permissão, leader: permissão}
  v_mapa jsonb := '{
    "v39_min_members": {"volunteer":"ministries.view"},
    "v39_min_events": {"volunteer":"ministries.view"},
    "v39_kids_rooms": {"volunteer":"ministries.view"},
    "v39_kids_event_rooms": {"volunteer":"ministries.view"},
    "v39_kids_schedule_summary": {"volunteer":"ministries.view"},
    "v39_kids_board": {"volunteer":"kids.checkin"},
    "v39_kids_checkin": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_cancel": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_find": {"volunteer":"kids.checkin"},
    "v39_kids_checkin_move": {"volunteer":"kids.checkin"},
    "v39_kids_checkout": {"volunteer":"kids.checkin"},
    "v39_kids_child_register": {"volunteer":"kids.register"},
    "v39_kids_families": {"volunteer":"kids.register"},
    "v39_kids_people_search": {"volunteer":"kids.register"},
    "v39_kids_family_save": {"volunteer":"kids.register","leader":"kids.families.manage"},
    "v39_kids_member_save": {"volunteer":"kids.register","leader":"kids.families.manage"},
    "v39_kids_child_profile": {"volunteer":"kids.child_profile"},
    "v39_kids_child_profile_save": {"volunteer":"kids.child_profile"},
    "v39_kids_consent_set": {"volunteer":"kids.consent"},
    "v39_kids_room_save": {"leader":"ministries.schedules.manage"},
    "v39_kids_event_room_save": {"leader":"ministries.schedules.manage"},
    "v39_kids_event_room_staff_set": {"leader":"ministries.schedules.manage"},
    "v39_kids_schedule_whatsapp_sent": {"leader":"ministries.schedules.manage"},
    "v39_min_event_save": {"leader":"ministries.events.manage"},
    "v39_min_member_set": {"leader":"ministries.members.manage"},
    "v39_min_people_search": {"leader":"ministries.members.manage"},
    "v39_min_function_save": {"leader":"ministries.functions.manage"},
    "v39_kids_child_graduate": {"leader":"kids.graduate"},
    "v39_kids_transfer_decide": {"leader":"kids.graduate"}
  }'::jsonb;
  v_f text; v_oid oid; v_d text; v_novo text; v_k text;
begin
  if to_regclass('app.min_role_defaults') is not null then raise exception 'MIN_PERM_1 já foi aplicado (app.min_role_defaults existe)'; end if;
  if exists (select 1 from app.permissions where code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')) then
    raise exception 'MIN_PERM_1: alguma permissão nova já existe';
  end if;

  create table private.min_perm1_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.min_perm1_backup from public, anon, authenticated;

  -- 1. permissões novas
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('kids.checkin',            'Kids: check-in e check-out', 'Fazer check-in e check-out e trocar a criança de sala.', 'kids', 'manage', 'personal'),
    ('kids.register',           'Kids: cadastrar criança e família', 'Cadastrar criança, família e responsáveis.', 'kids', 'create', 'personal'),
    ('kids.child_profile',      'Kids: ficha da criança', 'Ver e editar a ficha da criança (saúde e autorizações).', 'kids', 'update', 'health'),
    ('kids.consent',            'Kids: consentimento do responsável', 'Registrar o consentimento do responsável (foto, dados).', 'kids', 'update', 'personal'),
    ('kids.graduate',           'Kids: próxima turma e trocas de escala', 'Passar a criança para a próxima turma e decidir pedidos de troca de escala.', 'kids', 'approve', 'personal'),
    ('kids.families.manage',    'Kids: inativar família', 'Inativar ou reativar a família e tirar uma pessoa da família.', 'kids', 'manage', 'personal'),
    ('ministries.events.manage','Criar e editar eventos do ministério', 'Criar e editar os eventos do ministério.', 'ministries', 'manage', 'standard');

  insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
  select ap.id, p.id, 'allow', false from app.access_profiles ap cross join app.permissions p
   where ap.code in ('master', 'pastor') and ap.church_id is null
     and p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and not exists (select 1 from app.profile_permissions x where x.profile_id = ap.id and x.permission_id = p.id);

  -- 2. padrão Líder × Voluntário
  create table app.min_role_defaults (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    role text not null check (role in ('lider', 'voluntario')),
    permission_id uuid not null references app.permissions(id),
    allowed boolean not null,
    updated_at timestamptz not null default now(),
    updated_by_user_account_id uuid references app.user_accounts(id),
    reason text);
  create unique index min_role_defaults_uq on app.min_role_defaults (coalesce(church_id, '00000000-0000-0000-0000-000000000000'::uuid), role, permission_id);
  create table app.min_role_defaults_history (
    id uuid primary key default gen_random_uuid(),
    church_id uuid references app.churches(id),
    role text not null,
    permission_id uuid not null references app.permissions(id),
    previous_allowed boolean, new_allowed boolean not null,
    reason text not null,
    changed_by_user_account_id uuid references app.user_accounts(id),
    changed_at timestamptz not null default now());
  alter table app.min_role_defaults enable row level security;
  alter table app.min_role_defaults_history enable row level security;
  revoke all on app.min_role_defaults, app.min_role_defaults_history from public, anon, authenticated;

  insert into app.min_role_defaults (church_id, role, permission_id, allowed, reason)
  select null, r.role, p.id,
         r.role = 'lider' or p.code in ('ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent'),
         'MIN_PERM_1: padrão de hoje'
    from app.permissions p cross join (values ('lider'), ('voluntario')) r(role)
   where p.code in ('ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent',
                    'ministries.schedules.manage','ministries.events.manage','ministries.members.manage','ministries.functions.manage',
                    'kids.graduate','kids.families.manage');
  if (select count(*) from app.min_role_defaults) <> 24 then raise exception 'MIN_PERM_1: padrão incompleto'; end if;

  -- 3. regra única
  create function private.v39_min_padrao(p_church_id uuid, p_role text, p_permission_id uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select coalesce(
      (select d.allowed from app.min_role_defaults d where d.church_id = p_church_id and d.role = p_role and d.permission_id = p_permission_id),
      (select d.allowed from app.min_role_defaults d where d.church_id is null and d.role = p_role and d.permission_id = p_permission_id),
      false)
  $f$;

  create function private.v39_min_pode(p_church_id uuid, p_ministry_id uuid, p_permission_code text) returns boolean
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_pid uuid; v_mod text; v_cua uuid; v_papel text;
    begin
      if p_church_id is null or p_permission_code is null or app.current_user_account_id() is null then return false; end if;
      if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;
      select p.id, p.module_code into v_pid, v_mod from app.permissions p
       where p.code = p_permission_code and p.module_code in ('ministries', 'kids') and p.is_active;
      if v_pid is null then return false; end if;
      -- master e pastor (ministries.manage): tudo, como o papel 'admin' de hoje
      if app.has_permission('ministries.manage', p_church_id) then return true; end if;
      if p_permission_code = 'ministries.manage' then return false; end if;   -- crítica
      if p_ministry_id is null then return false; end if;   -- fora do master/pastor, só dentro de um ministério
      if not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id) then return false; end if;
      v_cua := app.current_church_user_access_id(p_church_id);
      if v_cua is null then return false; end if;
      -- Bloqueado: na igreja toda ou só neste ministério
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id))
                         or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))) then
        return false;
      end if;
      v_papel := case private.v39_min_role(p_church_id, p_ministry_id) when 'leader' then 'lider' when 'volunteer' then 'voluntario' end;
      if v_papel is null then return false; end if;   -- só vale na equipe da pessoa
      if not private.v39_modulo_do_nivel(p_church_id, v_cua, case when v_mod = 'kids' then 'kids' else 'ministries' end) then return false; end if;
      -- Liberado só para esta pessoa (neste ministério ou na igreja toda)
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = p_church_id))
                         or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))) then
        return true;
      end if;
      return private.v39_min_padrao(p_church_id, v_papel, v_pid);
    end $f$;
  revoke all on function private.v39_min_padrao(uuid, text, uuid), private.v39_min_pode(uuid, uuid, text) from public, anon, authenticated;

  -- 4. v39_min_need aceita a permissão
  insert into private.min_perm1_backup (fname, def) values ('private.v39_min_need', pg_get_functiondef('private.v39_min_need(uuid,uuid,text)'::regprocedure));
  create or replace function private.v39_min_need(p_church_id uuid, p_ministry_id uuid, p_level text) returns text
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_role text := private.v39_min_role(p_church_id, p_ministry_id);
    begin
      if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
        perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
      end if;
      if p_ministry_id is not null and not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      if position('.' in coalesce(p_level, '')) > 0 then
        -- MIN_PERM_1: permissão da tabela Ministérios + Kids (padrão Líder × Voluntário + exceções da ficha)
        if not private.v39_min_pode(p_church_id, p_ministry_id, p_level) then
          perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste ministerio');
        end if;
        return v_role;
      end if;
      if v_role is null
         or (p_level = 'admin' and v_role <> 'admin')
         or (p_level = 'leader' and v_role not in ('admin','leader')) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste ministerio');
      end if;
      return v_role;
    end $f$;

  -- 5. as 29 funções passam a pedir a permissão
  for v_f in select jsonb_object_keys(v_mapa) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app' and p.proname = v_f;
    v_d := pg_get_functiondef(v_oid);
    insert into private.min_perm1_backup (fname, def) values ('app.' || v_f, v_d);
    v_novo := v_d;
    for v_k in select jsonb_object_keys(v_mapa->v_f) loop
      v_novo := regexp_replace(v_novo, '(v39_(min|kids)_need\([^;]*?)''' || v_k || '''', '\1''' || (v_mapa->v_f->>v_k) || '''', 'g');
      v_novo := regexp_replace(v_novo, '(v39_(min|kids)_need\([^;]*?)''' || v_k || '''', '\1''' || (v_mapa->v_f->>v_k) || '''', 'g');   -- 2ª chamada no mesmo comando (case)
    end loop;
    if v_novo = v_d then raise exception 'MIN_PERM_1: % sem troca', v_f; end if;
    if v_novo ~ 'v39_(min|kids)_need\([^;]*?''(volunteer|leader)''' then raise exception 'MIN_PERM_1: % ainda tem nível fixo', v_f; end if;
    execute v_novo;
  end loop;
  if (select count(*) from private.min_perm1_backup) <> 30 then raise exception 'MIN_PERM_1: esperava 30 funções'; end if;

  -- 6. RPCs da tela
  create function app.v39_min_role_defaults_get(p_church_id uuid) returns jsonb
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ordem constant text[] := array['ministries.view','ministries.schedules.respond','kids.checkin','kids.register','kids.child_profile','kids.consent',
                                             'ministries.schedules.manage','ministries.events.manage','ministries.members.manage','ministries.functions.manage',
                                             'kids.graduate','kids.families.manage'];
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return jsonb_build_object('podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'funcoes', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description, 'modulo', p.module_code,
                 'lider', private.v39_min_padrao(p_church_id, 'lider', p.id), 'voluntario', private.v39_min_padrao(p_church_id, 'voluntario', p.id),
                 'ajustado', exists (select 1 from app.min_role_defaults d where d.church_id = p_church_id and d.permission_id = p.id))
                 order by array_position(v_ordem, p.code))
               from app.permissions p where p.code = any (v_ordem) and p.is_active), '[]'::jsonb),
        'critica', jsonb_build_object('code', 'ministries.manage', 'nome', 'Criar, editar ou inativar o ministério', 'quem', 'só master e pastor'));
    end $f$;

  create function app.v39_min_role_defaults_set(p_church_id uuid, p_role text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_prev boolean; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
      end if;
      if p_role is null or p_role not in ('lider', 'voluntario') or p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      select p.id into v_pid from app.permissions p where p.code = p_permission_code and p.is_active
         and exists (select 1 from app.min_role_defaults d where d.church_id is null and d.permission_id = p.id);
      if v_pid is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Funcao do ministerio invalida'); end if;
      v_prev := private.v39_min_padrao(p_church_id, p_role, v_pid);
      update app.min_role_defaults set allowed = p_allowed, updated_at = now(), updated_by_user_account_id = v_actor, reason = v_reason
       where church_id = p_church_id and role = p_role and permission_id = v_pid;
      if not found then
        insert into app.min_role_defaults (church_id, role, permission_id, allowed, updated_by_user_account_id, reason)
        values (p_church_id, p_role, v_pid, p_allowed, v_actor, v_reason);
      end if;
      insert into app.min_role_defaults_history (church_id, role, permission_id, previous_allowed, new_allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_role, v_pid, v_prev, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'papel', p_role, 'permissao', p_permission_code, 'liberado', p_allowed);
    end $f$;

  create function app.v39_min_member_access_get(p_church_id uuid, p_ministry_id uuid) returns jsonb
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve os acessos da equipe');
      end if;
      if not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      return jsonb_build_object(
        'funcoes', app.v39_min_role_defaults_get(p_church_id)->'funcoes',
        'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'papel', x.papel, 'temAcesso', x.cua is not null, 'excecoes', x.exc) order by x.nome)
          from (select distinct on (t.pid) t.pid, coalesce(pe.preferred_name, pe.full_name) nome, t.papel, cua.id cua,
                       coalesce((select jsonb_object_agg(p2.code, o.effect) from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                                  where o.church_user_access_id = cua.id and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id
                                    and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())), '{}'::jsonb) exc
                  from (select m.leader_person_id pid, 'lider' papel, 0 o from app.ministries m where m.id = p_ministry_id and m.leader_person_id is not null
                        union all select m.assistant_person_id, 'lider', 0 from app.ministries m where m.id = p_ministry_id and m.assistant_person_id is not null
                        union all select mm.person_id, case when mm.membership_type in ('leader','assistant','coordinator') then 'lider' else 'voluntario' end, 1
                          from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.church_id = p_church_id and mm.status = 'active') t
                  join app.people pe on pe.id = t.pid
                  left join app.user_accounts ua on ua.person_id = t.pid and ua.status = 'active'
                  left join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
                                                       and (cua.ended_at is null or cua.ended_at > now())
                 order by t.pid, t.o, cua.id nulls last) x), '[]'::jsonb));
    end $f$;

  create function app.v39_min_member_access_set(p_church_id uuid, p_ministry_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_cua uuid; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master libera acessos');
      end if;
      if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
        perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
      end if;
      select p.id into v_pid from app.permissions p where p.code = p_permission_code and p.is_active
         and exists (select 1 from app.min_role_defaults d where d.church_id is null and d.permission_id = p.id);
      if v_pid is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Funcao do ministerio invalida'); end if;
      if not exists (select 1 from app.ministries m where m.id = p_ministry_id and p_person_id in (m.leader_person_id, m.assistant_person_id))
         and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person_id and mm.status = 'active') then
        perform app.raise_domain_error('PERSON_NOT_IN_MINISTRY', 'A pessoa nao esta na equipe deste ministerio');
      end if;
      if exists (select 1 from app.user_accounts where id = v_actor and person_id = p_person_id) then
        perform app.raise_domain_error('SELF_CHANGE_DENIED', 'Nao e possivel alterar o proprio acesso');
      end if;
      select cua.id into v_cua from app.user_accounts ua
        join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       where ua.person_id = p_person_id and ua.status = 'active' order by cua.created_at desc limit 1;
      if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'A pessoa ainda nao tem acesso ao app'); end if;
      update app.user_permission_overrides o
         set revoked_at = now(), revoked_by_user_account_id = v_actor, revocation_reason = v_reason
       where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id and o.revoked_at is null;
      if p_mode <> 'padrao' then
        insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, granted_by_user_account_id)
        values (v_cua, v_pid, case p_mode when 'liberar' then 'allow' else 'deny' end, 'specific_record', p_ministry_id, v_reason, now(), v_actor);
      end if;
      return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
    end $f$;

  revoke all on function app.v39_min_role_defaults_get(uuid), app.v39_min_role_defaults_set(uuid, text, text, boolean, text),
                         app.v39_min_member_access_get(uuid, uuid), app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text) from public, anon;
  grant execute on function app.v39_min_role_defaults_get(uuid), app.v39_min_role_defaults_set(uuid, text, text, boolean, text),
                            app.v39_min_member_access_get(uuid, uuid), app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text) to authenticated;
end $a$$q$;
    raise exception 'FALHOU M6 aplicou duas vezes';
  exception when others then
    if sqlerrm not like '%já foi aplicado%' then raise exception 'FALHOU M6: %', sqlerrm; end if;
  end;
  v_res := v_res || 'M6 não aplica duas vezes; ';

  -- M7: reverter (o histórico do M4 é deste teste; o reverter real para se houver histórico)
  delete from app.min_role_defaults_history;
  execute $q$do $r$
declare b record;
begin
  if to_regclass('private.min_perm1_backup') is null then raise exception 'MIN_PERM_1 não está aplicado (private.min_perm1_backup não existe)'; end if;
  if exists (select 1 from app.min_role_defaults_history) then
    raise exception 'MIN_PERM_1_reverter: o padrão Líder × Voluntário já foi alterado pelo master (há histórico). Reverter apagaria esse registro.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where (p.module_code = 'kids' or p.code like 'ministries.%') and o.scope_type = 'specific_record' and o.revoked_at is null) then
    raise exception 'MIN_PERM_1_reverter: há exceção por pessoa num ministério. Volte essas pessoas para "Padrão" antes.';
  end if;

  for b in select fname, def from private.min_perm1_backup loop
    execute b.def;
  end loop;

  drop function app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text);
  drop function app.v39_min_member_access_get(uuid, uuid);
  drop function app.v39_min_role_defaults_set(uuid, text, text, boolean, text);
  drop function app.v39_min_role_defaults_get(uuid);
  drop function private.v39_min_pode(uuid, uuid, text);
  drop function private.v39_min_padrao(uuid, text, uuid);
  drop table app.min_role_defaults_history;
  drop table app.min_role_defaults;

  delete from app.profile_permissions pp using app.permissions p
   where p.id = pp.permission_id
     and p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage');
  -- permissão referenciada em outro lugar (exceção revogada, log) fica inativa; sem referência, sai
  update app.permissions set is_active = false, updated_at = now()
   where code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and exists (select 1 from app.user_permission_overrides o where o.permission_id = app.permissions.id);
  delete from app.permissions p
   where p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and not exists (select 1 from app.user_permission_overrides o where o.permission_id = p.id);

  drop table private.min_perm1_backup;
end $r$$q$;
  select md5(string_agg(pg_get_functiondef(p.oid), '|' order by p.proname)) into v_md5_depois
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where (n.nspname = 'app' and p.proname = any (v_funcs)) or (n.nspname = 'private' and p.proname = 'v39_min_need');
  if v_md5_depois is distinct from v_md5_antes then raise exception 'FALHOU M7 funções não voltaram idênticas'; end if;
  if to_regclass('app.min_role_defaults') is not null or to_regprocedure('private.v39_min_pode(uuid,uuid,text)') is not null then raise exception 'FALHOU M7 sobrou objeto'; end if;
  if exists (select 1 from app.permissions where is_active and code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')) then
    raise exception 'FALHOU M7 permissão nova ativa';
  end if;
  for x in select * from t_rpc loop
    v_r := pg_temp.g_como(x.au, format('select app.%s(%L::uuid, %L::uuid)::text', x.rpc, v_ch, x.min));
    if (v_r not like 'X:%') <> x.ok then raise exception 'FALHOU M7 % depois do reverter', x.rpc; end if;
  end loop;
  v_res := v_res || 'M7 reverter volta idêntico';

  raise exception 'TESTE MIN_PERM_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
