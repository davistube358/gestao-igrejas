-- ACESSO_MOD_2 (03/12/2026): funções dos módulos do nível no banco, uma regra só e o menu pelo banco.
-- Desenho aprovado pelo Diogo em 03/12 (docs/privado/ACESSO_MOD_2_desenho.md). Faz parte de "uma frente só".
--
-- O que faz:
--   1. app.access_module_functions: que funções (permissões) cada módulo do nível tem e qual chave do menu cada uma abre.
--      Cultos e eventos, Pessoas, Agenda pastoral, Treinamentos, Usuários e Configurações. Usuários e Configurações ficam
--      travados (críticas: só o Pastor).
--   2. app.level_permission_defaults: função × nível (igreja nula = padrão do sistema). Também guarda o módulo adicional
--      Secretaria (level_code = 'secretary'), que passa a valer pelas funções e não pelo nome. Preenchido igual a hoje.
--      app.level_permission_changes: histórico de cada mudança (com motivo).
--   3. private.v39_pode(igreja, permissão): a regra única, nesta ordem:
--        master → sim; Bloqueado na ficha → não; módulo ligado no nível da pessoa e função ligada para o nível → sim;
--        módulo adicional (Secretaria) com a função → sim; Liberado na ficha → sim; perfis antigos que não são nível
--        (equipe de ministério, perfis da igreja) → como hoje, até a PERFIS_FIM; senão → não.
--   4. 18 funções que decidiam pelo nome do perfil (master, pastor, secretary, volunteer) ou por app.has_permission passam a
--      perguntar a private.v39_pode. Mesmo resultado de hoje para todos os usuários (provado no teste com rollback).
--      Cópia de cada função em private.acesso_mod2_backup (para o ACESSO_MOD_2_reverter.sql).
--   5. Permissões novas: people.journey.manage (etapas da jornada) e pastoral.schedule (agenda pastoral).
--   6. app.v39_my_menu(igreja): as chaves do menu desta etapa, já resolvidas pela regra única.
--   7. Tela Módulos e níveis: app.v39_level_functions_get / app.v39_level_function_set (só o master altera, com motivo).
--      Os módulos Cultos e eventos, Pessoas, Agenda pastoral e Treinamentos passam a "pronto" (liga/desliga por nível).
--
-- Muda uma coisa de propósito: a Secretaria passa a ver telefone e endereço e a editar o cadastro no banco (get_person,
-- list_people, update_person, CPF), como o app já mostrava para ela. Hoje nenhum usuário tem a Secretaria.
-- Não muda: GC, Lar de Vida, Ministérios, Kids, Instituto, Financeiro, Avisos (próximas etapas).
-- Precisa do ACESSO_MOD_1 aplicado. Rodar ACESSO_MOD_2_teste_rollback.sql antes.

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_module_functions) = 11 as funcoes_11,
       (select count(*) from app.level_permission_defaults where church_id is null) = 66 as padrao_66,
       (select count(*) from private.acesso_mod2_backup) = 18 as backup_18,
       (select count(*) from app.access_modules where code in ('cultos', 'pessoas', 'pastoral', 'training') and ready) = 4 as modulos_prontos,
       pg_get_functiondef('app.save_worship_service(uuid,uuid,jsonb,text)'::regprocedure) like '%v39_pode%' as culto_pela_regra,
       to_regprocedure('app.v39_my_menu(uuid)') is not null as menu_criado,
       not has_function_privilege('anon', 'app.v39_my_menu(uuid)', 'execute') as anon_sem_menu;
