-- =====================================================================
-- PERFIS_1 · Perfis (visões) por ministério e por função · APLICAR
-- 28/11/2026 · pedido do Diogo (chat): "criar perfil por ministério ou função (também inseridos no painel de configuração
--   da igreja) e no painel de configurações de acessos e perfil, configuro quais acessos cada função/ministério deve ter."
-- Decisões do Diogo (chat, 28/11): a pessoa informa no cadastro se serve em algum ministério/função; a visão vem da EQUIPE
--   do ministério (também quando o líder adiciona a pessoa); na aprovação ela entra direto na equipe (ativa);
--   o perfil duplicado "secretariat" é inativado.
-- VALIDACAO: ver cabecalho de PERFIS_1_ministerio_funcao_teste_rollback.sql
--
-- O que faz
--  1. app.access_profiles ganha church_id, kind (system/ministry/function), ministry_id e ministry_function_id.
--     Os 12 perfis atuais ficam kind = 'system' (sem igreja): nada muda neles.
--  2. Perfil de ministério vale para quem está ATIVO na equipe do ministério (e para o líder/auxiliar do ministério);
--     perfil de função vale para quem tem a função APROVADA na equipe. Não há atribuição manual: a equipe é a fonte.
--     app.has_permission e private.v39_fin_has passam a somar as permissões desses perfis (negar continua vencendo).
--     Perfil novo nasce SEM permissão; só o master marca. Módulos de administração (access, security, auth, audit)
--     não podem ser dados a perfil de ministério/função.
--  3. Tabela nova app.access_profile_signup (por igreja): o que aparece no cadastro, nome, explicação, ordem e se pede GC.
--     Semente = as 10 opções de hoje (mesmos nomes, ordem e GC). Ninguém vê diferença até o master mexer.
--  4. Pedido de acesso guarda o ministério/função informado (access_requests.requested_extra_profile_id).
--     A aprovação (app.v39_access_approve) coloca a pessoa na equipe, na função, e registra no histórico do ministério.
--  5. RPCs novas (Master): v39_profiles_admin, v39_profile_ministry_save, v39_profile_set_active, v39_profile_signup_set.
--     Edge (service_role): edge_signup_profiles, edge_create_access_request_with_consent_v2.
--  6. Alteradas (mesma assinatura, mesmo retorno + campos novos): has_permission, private.v39_fin_has, v39_my_module_access,
--     v39_user_module_access, v39_profile_permissions, v39_set_profile_permissions (agora grava auditoria),
--     v39_list_access_profiles (só perfis do sistema, como hoje), list_access_requests, edge_create_access_request
--     (função escondida do cadastro vira Discípulo; GC só para função que pede GC).
--  7. Inativa o perfil "secretariat" (duplicado, sem permissões e sem usuários). Não apaga.
-- As definições anteriores das funções alteradas ficam guardadas em private.v39_perfis1_backup (usadas pelo REVERTER).
-- Reverter: PERFIS_1_ministerio_funcao_reverter.sql
-- =====================================================================
begin;

-- PERFIS1-BODY-BEGIN
do $g$
begin
  if to_regclass('app.ministry_member_functions') is null or to_regprocedure('private.v39_min_hist(uuid,text,uuid,text,text,text,text,jsonb)') is null then
    raise exception 'PERFIS_1 ABORTADO: modulo de Ministerios (MIN/KIDS_1) nao aplicado. Nada foi alterado.';
  end if;
  if to_regprocedure('app.v39_profiles_admin(uuid)') is not null then
    raise exception 'PERFIS_1 ABORTADO: ja aplicado (app.v39_profiles_admin existe). Nada foi alterado.';
  end if;
end $g$;

-- 0. cópia das definições atuais (o REVERTER usa). Se já existir, mantém a primeira.
create table if not exists private.v39_perfis1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
revoke all on private.v39_perfis1_backup from public;
insert into private.v39_perfis1_backup (fn, def)
select p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where (n.nspname = 'app' and p.proname in ('has_permission','v39_my_module_access','v39_user_module_access','v39_profile_permissions',
                                            'v39_set_profile_permissions','v39_list_access_profiles','list_access_requests','edge_create_access_request'))
    or (n.nspname = 'private' and p.proname = 'v39_fin_has')
on conflict (fn) do nothing;

-- 1. estrutura
alter table app.access_profiles
  add column if not exists church_id uuid references app.churches(id) on update restrict on delete restrict,
  add column if not exists kind text not null default 'system',
  add column if not exists ministry_id uuid references app.ministries(id) on update restrict on delete restrict,
  add column if not exists ministry_function_id uuid references app.ministry_functions(id) on update restrict on delete restrict;
alter table app.access_profiles drop constraint if exists access_profiles_kind_check;
alter table app.access_profiles add constraint access_profiles_kind_check check (
  (kind = 'system'   and church_id is null and ministry_id is null and ministry_function_id is null) or
  (kind = 'ministry' and church_id is not null and ministry_id is not null and ministry_function_id is null) or
  (kind = 'function' and church_id is not null and ministry_id is not null and ministry_function_id is not null));
create unique index if not exists access_profiles_ministry_uq on app.access_profiles (ministry_id) where kind = 'ministry';
create unique index if not exists access_profiles_function_uq on app.access_profiles (ministry_function_id) where kind = 'function';
create index if not exists access_profiles_church_idx on app.access_profiles (church_id) where church_id is not null;

alter table app.access_requests
  add column if not exists requested_extra_profile_id uuid references app.access_profiles(id) on update restrict on delete restrict;

create table if not exists app.access_profile_signup (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  profile_id uuid not null references app.access_profiles(id) on update restrict on delete restrict,
  show_in_signup boolean not null default false,
  label text check (label is null or length(btrim(label)) between 1 and 80),
  help_text text check (help_text is null or length(help_text) <= 200),
  sort_order integer not null default 100 check (sort_order between 0 and 999),
  asks_gc boolean not null default false,
  legacy_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  constraint access_profile_signup_unique unique (church_id, profile_id)
);
alter table app.access_profile_signup enable row level security;
revoke all on app.access_profile_signup from public, anon, authenticated;

-- semente: as 10 opções de hoje (index.html c-papel; GC desligado como no ACESSO-2), em cada igreja
insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, sort_order, asks_gc, legacy_code)
select c.id, ap.id, true, s.label, s.ord, s.gc, s.legacy
  from app.churches c
  cross join (values ('disciple','Discípulo',10,true,'discipulo'), ('leader','Líder',20,true,'lider'), ('supervisor','Supervisor',30,true,'supervisor'),
                     ('pastor','Pastor',40,true,'pastor'), ('secretary','Secretaria',50,false,'secretaria'), ('treasury','Tesouraria',60,false,'tesouraria'),
                     ('volunteer','Voluntário (cadastro de visitantes no culto)',70,true,'voluntario'),
                     ('life_home_volunteer','Voluntário Lar de Vida (visita casas)',80,false,'voluntarioLV'),
                     ('institute_volunteer','Voluntário Instituto (agenda atendimentos)',90,false,'voluntarioInst'),
                     ('health_professional','Profissional de saúde (Instituto)',100,false,'profissional')) s(code, label, ord, gc, legacy)
  join app.access_profiles ap on ap.code = s.code
on conflict (church_id, profile_id) do nothing;

-- 7. perfil duplicado (sem permissões e sem ninguém): inativa, não apaga
update app.access_profiles ap set is_active = false, updated_at = now(),
       description = left(coalesce(ap.description, '') || ' [PERFIS_1: inativado, duplicado de secretary]', 500)
 where ap.code = 'secretariat' and ap.is_active
   and not exists (select 1 from app.profile_permissions pp where pp.profile_id = ap.id)
   and not exists (select 1 from app.user_profile_assignments upa where upa.profile_id = ap.id);

-- 2. quais perfis de ministério/função valem para a pessoa nesta igreja (pela equipe)
create or replace function private.v39_min_profile_ids(p_church_id uuid, p_person_id uuid)
returns table (profile_id uuid) language sql stable security definer set search_path = pg_catalog, app as $f$
  select ap.id
    from app.access_profiles ap
    join app.ministries m on m.id = ap.ministry_id and m.church_id = p_church_id and m.status = 'active'
   where p_person_id is not null and ap.church_id = p_church_id and ap.kind = 'ministry' and ap.is_active
     and (p_person_id in (m.leader_person_id, m.assistant_person_id)
          or exists (select 1 from app.ministry_memberships mm
                      where mm.ministry_id = m.id and mm.church_id = p_church_id and mm.person_id = p_person_id and mm.status = 'active'))
  union
  select ap.id
    from app.access_profiles ap
    join app.ministry_functions f on f.id = ap.ministry_function_id and f.is_active
    join app.ministries m on m.id = ap.ministry_id and m.id = f.ministry_id and m.church_id = p_church_id and m.status = 'active'
    join app.ministry_memberships mm on mm.ministry_id = m.id and mm.church_id = p_church_id and mm.person_id = p_person_id and mm.status = 'active'
    join app.ministry_member_functions mf on mf.membership_id = mm.id and mf.function_id = f.id and mf.status = 'approved'
   where p_person_id is not null and ap.church_id = p_church_id and ap.kind = 'function' and ap.is_active
$f$;

-- quantas pessoas a visão alcança (para as telas do master)
create or replace function private.v39_min_profile_people(p_profile_id uuid)
returns integer language sql stable security definer set search_path = pg_catalog, app as $f$
  select count(distinct x.person_id)::int from (
    select mm.person_id from app.access_profiles ap
      join app.ministry_memberships mm on mm.ministry_id = ap.ministry_id and mm.status = 'active'
     where ap.id = p_profile_id and ap.kind = 'ministry'
    union
    select unnest(array[m.leader_person_id, m.assistant_person_id]) from app.access_profiles ap join app.ministries m on m.id = ap.ministry_id
     where ap.id = p_profile_id and ap.kind = 'ministry'
    union
    select mm.person_id from app.access_profiles ap
      join app.ministry_member_functions mf on mf.function_id = ap.ministry_function_id and mf.status = 'approved'
      join app.ministry_memberships mm on mm.id = mf.membership_id and mm.status = 'active'
     where ap.id = p_profile_id and ap.kind = 'function') x
  where x.person_id is not null
$f$;

-- Master com conta e acesso ativos nesta igreja (as RPCs novas usam esta checagem)
create or replace function private.v39_perfis_need_master(p_church_id uuid)
returns uuid language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not exists (select 1 from app.user_profile_assignments upa
                   join app.church_user_access cua on cua.id = upa.church_user_access_id
                   join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.user_account_id = v_me and cua.church_id = p_church_id and cua.status = 'active'
                    and ap.code = 'master' and ap.is_active
                    and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  return v_me;
end $f$;

create or replace function private.v39_perfis_audit(p_church_id uuid, p_action text, p_profile app.access_profiles, p_reason text, p_meta jsonb)
returns void language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_audit_log(p_church_id, 'authorization', p_action, 'app', 'access_profiles', p_profile.id::text, null, 'standard', 'success',
                                p_reason, jsonb_build_object('profile', p_profile.code, 'name', p_profile.name, 'kind', p_profile.kind) || coalesce(p_meta, '{}'::jsonb));
end $f$;

-- 2b. checagem de permissão: soma as visões da equipe do ministério
create or replace function app.has_permission(p_permission_code text, p_church_id uuid, p_scope_type text default null, p_scope_id uuid default null)
returns boolean language plpgsql stable security definer set search_path = pg_catalog, app as $f$
declare
  v_access_id uuid;
  v_permission_id uuid;
  v_override_deny boolean := false;
  v_profile_deny boolean := false;
  v_override_allow boolean := false;
  v_profile_allow boolean := false;
  v_min uuid[] := '{}';   -- PERFIS_1: perfis de ministério/função que valem pela equipe
begin
  if p_permission_code is null or length(trim(p_permission_code)) = 0 or p_church_id is null then
    return false;
  end if;

  v_access_id := app.current_church_user_access_id(p_church_id);
  if v_access_id is null then
    return false;
  end if;

  select p.id into v_permission_id from app.permissions p where p.code = p_permission_code and p.is_active = true limit 1;
  if v_permission_id is null then
    return false;
  end if;

  select exists (
    select 1 from app.user_permission_overrides upo
     where upo.church_user_access_id = v_access_id and upo.permission_id = v_permission_id and upo.effect = 'deny'
       and upo.valid_from <= now() and (upo.valid_until is null or upo.valid_until > now()) and upo.revoked_at is null
       and app.authorization_scope_matches(upo.scope_type, upo.scope_id, p_scope_type, p_scope_id, p_church_id)
  ) into v_override_deny;
  if v_override_deny then
    return false;
  end if;

  if exists (select 1 from app.access_profiles x where x.church_id = p_church_id and x.kind <> 'system' and x.is_active) then
    select coalesce(array_agg(m.profile_id), '{}') into v_min
      from app.user_accounts ua cross join lateral private.v39_min_profile_ids(p_church_id, ua.person_id) m
     where ua.id = app.current_user_account_id() and ua.status = 'active';
  end if;

  select exists (
    select 1 from app.user_profile_assignments upa
      join app.access_profiles ap on ap.id = upa.profile_id
      join app.profile_permissions pp on pp.profile_id = ap.id
     where upa.church_user_access_id = v_access_id and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
       and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'deny'
  ) or exists (
    select 1 from app.profile_permissions pp
     where pp.profile_id = any (v_min) and pp.permission_id = v_permission_id and pp.effect = 'deny'
  ) into v_profile_deny;
  if v_profile_deny then
    return false;
  end if;

  select exists (
    select 1 from app.user_permission_overrides upo
     where upo.church_user_access_id = v_access_id and upo.permission_id = v_permission_id and upo.effect = 'allow'
       and upo.valid_from <= now() and (upo.valid_until is null or upo.valid_until > now()) and upo.revoked_at is null
       and app.authorization_scope_matches(upo.scope_type, upo.scope_id, p_scope_type, p_scope_id, p_church_id)
  ) into v_override_allow;
  if v_override_allow then
    return true;
  end if;

  select exists (
    select 1 from app.user_profile_assignments upa
      join app.access_profiles ap on ap.id = upa.profile_id
      join app.profile_permissions pp on pp.profile_id = ap.id
     where upa.church_user_access_id = v_access_id and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
       and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false
  ) or exists (
    select 1 from app.profile_permissions pp
     where pp.profile_id = any (v_min) and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false
  ) into v_profile_allow;

  return coalesce(v_profile_allow, false);
end;
$f$;

-- Financeiro (FIN_SEC_1): mesma regra, agora com as visões da equipe
create or replace function private.v39_fin_has(p_church_id uuid, p_code text)
returns boolean language sql stable security definer set search_path = pg_catalog, app, auth as $f$
  with ac as (
    select cua.id, ua.person_id
      from app.user_accounts ua
      join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
     where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null
       and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
  ), pm as (select id from app.permissions where code = p_code and is_active),
  mp as (select x.profile_id from ac cross join lateral private.v39_min_profile_ids(p_church_id, ac.person_id) x)
  select (exists (
           select 1 from ac
             join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             join app.profile_permissions pp on pp.profile_id = upa.profile_id and pp.effect = 'allow'
             join pm on pm.id = pp.permission_id
            where (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
          or exists (
           select 1 from mp join app.profile_permissions pp on pp.profile_id = mp.profile_id and pp.effect = 'allow'
             join pm on pm.id = pp.permission_id))
     and not exists (
           select 1 from ac
             join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             join app.profile_permissions pp on pp.profile_id = upa.profile_id and pp.effect = 'deny'
             join pm on pm.id = pp.permission_id
            where (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
     and not exists (
           select 1 from mp join app.profile_permissions pp on pp.profile_id = mp.profile_id and pp.effect = 'deny'
             join pm on pm.id = pp.permission_id)
     and not exists (
           select 1 from ac
             join app.user_permission_overrides upo on upo.church_user_access_id = ac.id and upo.effect = 'deny' and upo.revoked_at is null
             join pm on pm.id = upo.permission_id
            where upo.valid_from <= now() and (upo.valid_until is null or upo.valid_until > now())
              and app.authorization_scope_matches(upo.scope_type, upo.scope_id, 'church', p_church_id, p_church_id))
$f$;

-- 6. módulos do próprio usuário (menu): + doMinisterio
create or replace function app.v39_my_module_access(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_cua uuid := app.v39_cua_ativo(p_church_id, app.current_user_account_id()); v_min uuid[];
begin
  if v_cua is null then return '[]'::jsonb; end if;
  select coalesce(array_agg(m.profile_id), '{}') into v_min
    from app.user_accounts ua cross join lateral private.v39_min_profile_ids(p_church_id, ua.person_id) m
   where ua.id = app.current_user_account_id() and ua.status = 'active';
  return coalesce((
    select jsonb_agg(jsonb_build_object('modulo', m.module_code, 'doPerfil', m.do_perfil, 'excecao', m.excecao, 'doMinisterio', m.do_min))
    from (
      select p.module_code,
             bool_or(exists (select 1 from app.profile_permissions pp
                               join app.user_profile_assignments upa on upa.profile_id = pp.profile_id
                              where pp.permission_id = p.id and coalesce(pp.effect,'allow') <> 'deny'
                                and upa.church_user_access_id = v_cua
                                and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,
             bool_or(exists (select 1 from app.profile_permissions pp
                              where pp.permission_id = p.id and pp.effect = 'allow' and pp.profile_id = any (v_min))) do_min,
             (select o.effect from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
               where o.church_user_access_id = v_cua and p2.module_code = p.module_code and o.revoked_at is null
                 and (o.valid_until is null or o.valid_until > now())
               order by o.created_at desc limit 1) excecao
      from app.permissions p where coalesce(p.is_active, true) and p.module_code is not null
      group by p.module_code) m), '[]'::jsonb);
end; $f$;

-- módulos de um usuário (tela do master): + doMinisterio e lista de visões pela equipe
create or replace function app.v39_user_module_access(p_church_id uuid, p_user_account_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_cua uuid; v_min uuid[];
begin
  if not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED','Somente Master');
  end if;
  v_cua := app.v39_cua_ativo(p_church_id, p_user_account_id);
  if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH','Usuario sem acesso a esta igreja'); end if;
  select coalesce(array_agg(m.profile_id), '{}') into v_min
    from app.user_accounts ua cross join lateral private.v39_min_profile_ids(p_church_id, ua.person_id) m
   where ua.id = p_user_account_id and ua.status = 'active';
  return jsonb_build_object(
    'perfis', coalesce((select jsonb_agg(ap.code) from app.user_profile_assignments upa
                          join app.access_profiles ap on ap.id = upa.profile_id
                         where upa.church_user_access_id = v_cua
                           and (upa.valid_from is null or upa.valid_from <= now())
                           and (upa.valid_until is null or upa.valid_until > now())), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name) order by ap.name)
                               from app.access_profiles ap where ap.id = any (v_min)), '[]'::jsonb),
    'modulos', coalesce((
      select jsonb_agg(jsonb_build_object('modulo', m.module_code, 'permissoes', m.qtd, 'doPerfil', m.do_perfil, 'excecao', m.excecao, 'doMinisterio', m.do_min)
                       order by m.module_code)
      from (
        select p.module_code, count(*) qtd,
               bool_or(exists (select 1 from app.profile_permissions pp
                                 join app.user_profile_assignments upa on upa.profile_id = pp.profile_id
                                where pp.permission_id = p.id and coalesce(pp.effect,'allow') <> 'deny'
                                  and upa.church_user_access_id = v_cua
                                  and (upa.valid_from is null or upa.valid_from <= now())
                                  and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,
               bool_or(exists (select 1 from app.profile_permissions pp
                                where pp.permission_id = p.id and pp.effect = 'allow' and pp.profile_id = any (v_min))) do_min,
               (select o.effect from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                 where o.church_user_access_id = v_cua and p2.module_code = p.module_code and o.revoked_at is null
                   and (o.valid_from is null or o.valid_from <= now()) and (o.valid_until is null or o.valid_until > now())
                 order by o.created_at desc limit 1) excecao
        from app.permissions p
        where coalesce(p.is_active, true) and p.module_code is not null
        group by p.module_code) m), '[]'::jsonb));
end; $f$;

-- lista de perfis (aprovação e troca de perfil principal): só os do sistema, como hoje
create or replace function app.v39_list_access_profiles()
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.j->>'id', 'code', x.j->>'code',
           'name', coalesce(x.j->>'name', x.j->>'display_name', x.j->>'code'))
         order by coalesce(x.j->>'name', x.j->>'code')), '[]'::jsonb)
  from (select to_jsonb(ap) j from app.access_profiles ap) x
  where app.current_user_account_id() is not null
    and coalesce(x.j->>'is_active', 'true') <> 'false'
    and coalesce(x.j->>'kind', 'system') = 'system';
$f$;

-- permissões de um perfil (tela Perfis): perfil de igreja só na própria igreja; perfil de equipe sem módulos de administração
create or replace function app.v39_profile_permissions(p_church_id uuid, p_profile_code text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_prof app.access_profiles%rowtype; v_equipe boolean;
begin
  if not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED','Somente Master');
  end if;
  select * into v_prof from app.access_profiles where code = p_profile_code;
  if not found or (v_prof.church_id is not null and v_prof.church_id <> p_church_id) then
    perform app.raise_domain_error('PROFILE_NOT_AVAILABLE','Perfil nao encontrado');
  end if;
  v_equipe := coalesce(v_prof.kind, 'system') <> 'system';
  return jsonb_build_object(
    'perfil', jsonb_build_object('code', v_prof.code, 'name', v_prof.name, 'descricao', v_prof.description, 'tipo', coalesce(v_prof.kind, 'system'),
                                 'ativo', v_prof.is_active,
                                 'ministerio', (select name from app.ministries where id = v_prof.ministry_id),
                                 'funcao', (select name from app.ministry_functions where id = v_prof.ministry_function_id)),
    'bloqueado', v_prof.code = 'master',
    'usuarios', case when v_equipe then private.v39_min_profile_people(v_prof.id) else
                (select count(*) from app.user_profile_assignments upa
                   join app.church_user_access cua on cua.id = upa.church_user_access_id
                  where upa.profile_id = v_prof.id and cua.church_id = p_church_id
                    and (upa.valid_until is null or upa.valid_until > now())
                    and (cua.ended_at is null or cua.ended_at > now())) end,
    'permissoes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'code', p.code, 'nome', coalesce(p.name, p.code), 'descricao', coalesce(p.description, ''),
               'modulo', coalesce(p.module_code, 'outros'), 'acao', coalesce(p.action_type, ''),
               'sensibilidade', coalesce(p.sensitivity, ''),
               'liberada', exists (select 1 from app.profile_permissions pp
                                    where pp.profile_id = v_prof.id and pp.permission_id = p.id
                                      and coalesce(pp.effect,'allow') <> 'deny'))
             order by coalesce(p.module_code,'outros'), p.code)
      from app.permissions p
     where coalesce(p.is_active, true)
       and (not v_equipe or coalesce(p.module_code, '') not in ('access','security','auth','audit'))), '[]'::jsonb));
end; $f$;

create or replace function app.v39_set_profile_permissions(p_church_id uuid, p_profile_code text, p_grants jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_prof app.access_profiles%rowtype; v_reason text := nullif(btrim(p_reason),'');
  v_eff text; g jsonb; v_perm uuid; v_mod text; v_add int := 0; v_rem int := 0; v_n int; v_lib text[] := '{}'; v_tir text[] := '{}';
begin
  if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED','Somente Master');
  end if;
  if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;
  if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED','Informe o motivo'); end if;
  select * into v_prof from app.access_profiles where code = p_profile_code;
  if v_prof.id is null or (v_prof.church_id is not null and v_prof.church_id <> p_church_id) then
    perform app.raise_domain_error('PROFILE_NOT_AVAILABLE','Perfil nao encontrado');
  end if;
  if jsonb_typeof(p_grants) <> 'array' then perform app.raise_domain_error('MODE_INVALID','Lista de permissoes invalida'); end if;

  select effect into v_eff from app.profile_permissions where effect is not null and effect <> 'deny' limit 1;
  v_eff := coalesce(v_eff, 'allow');

  for g in select * from jsonb_array_elements(p_grants) loop
    select id, module_code into v_perm, v_mod from app.permissions where code = g->>'code';
    continue when v_perm is null;
    if coalesce((g->>'liberada')::boolean, false) then
      if coalesce(v_prof.kind, 'system') <> 'system' and coalesce(v_mod, '') in ('access','security','auth','audit') then
        perform app.raise_domain_error('PROFILE_PERMISSION_NOT_ALLOWED', 'Permissao de administracao nao pode ir para perfil de ministerio/funcao: ' || (g->>'code'));
      end if;
      if not exists (select 1 from app.profile_permissions where profile_id = v_prof.id and permission_id = v_perm and coalesce(effect,'allow') <> 'deny') then
        delete from app.profile_permissions where profile_id = v_prof.id and permission_id = v_perm;
        insert into app.profile_permissions (profile_id, permission_id, effect, created_by) values (v_prof.id, v_perm, v_eff, v_actor);
        v_add := v_add + 1; v_lib := v_lib || (g->>'code');
      end if;
    else
      delete from app.profile_permissions where profile_id = v_prof.id and permission_id = v_perm;
      get diagnostics v_n = row_count; v_rem := v_rem + v_n;
      if v_n > 0 then v_tir := v_tir || (g->>'code'); end if;
    end if;
  end loop;
  raise log '2Gather perfil % alterado por % (+% -%): %', p_profile_code, v_actor, v_add, v_rem, v_reason;
  if v_add + v_rem > 0 then
    perform private.v39_perfis_audit(p_church_id, 'access_profile_permissions_set', v_prof, v_reason,
                                     jsonb_build_object('liberadas', to_jsonb(v_lib), 'removidas', to_jsonb(v_tir)));
  end if;
  return jsonb_build_object('ok', true, 'liberadas', v_add, 'removidas', v_rem);
end; $f$;

-- 5. telas do master
create or replace function app.v39_profiles_admin(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_perfis_need_master(p_church_id);
  return jsonb_build_object(
    'perfis', coalesce((
      select jsonb_agg(jsonb_build_object(
               'code', ap.code, 'name', ap.name, 'descricao', ap.description, 'tipo', ap.kind, 'ativo', ap.is_active,
               'bloqueado', ap.code = 'master',
               'ministerioId', ap.ministry_id, 'ministerio', m.name, 'funcaoId', ap.ministry_function_id, 'funcao', f.name,
               'permissoes', (select count(*) from app.profile_permissions pp where pp.profile_id = ap.id and pp.effect = 'allow'),
               'pessoas', case when ap.kind = 'system' then
                            (select count(*) from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
                              where upa.profile_id = ap.id and cua.church_id = p_church_id and cua.status = 'active'
                                and (upa.valid_until is null or upa.valid_until > now()))
                          else private.v39_min_profile_people(ap.id) end,
               'cadastro', case when s.id is null then null else jsonb_build_object(
                             'mostrar', s.show_in_signup, 'rotulo', s.label, 'explicacao', s.help_text, 'ordem', s.sort_order,
                             'pedeGc', s.asks_gc, 'codigoCadastro', coalesce(s.legacy_code, ap.code)) end)
             order by (ap.kind = 'system') desc, coalesce(s.sort_order, 999), ap.name)
        from app.access_profiles ap
        left join app.ministries m on m.id = ap.ministry_id
        left join app.ministry_functions f on f.id = ap.ministry_function_id
        left join app.access_profile_signup s on s.profile_id = ap.id and s.church_id = p_church_id
       where (ap.kind = 'system' and ap.is_active) or ap.church_id = p_church_id), '[]'::jsonb),
    'ministerios', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name, 'status', m.status,
               'funcoes', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'nome', f.name) order by f.name)
                                      from app.ministry_functions f where f.ministry_id = m.id and f.is_active), '[]'::jsonb))
             order by m.name)
        from app.ministries m where m.church_id = p_church_id and m.status <> 'closed'), '[]'::jsonb));
end $f$;

-- cria (ou reativa) a visão de um ministério ou de uma função; com "codigo", só renomeia/explica
create or replace function app.v39_profile_ministry_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_perfis_need_master(p_church_id);
  v_cod text := nullif(btrim(p->>'codigo'), ''); v_min uuid := nullif(p->>'ministerioId', '')::uuid; v_fun uuid := nullif(p->>'funcaoId', '')::uuid;
  v_nome text := nullif(btrim(p->>'nome'), ''); v_desc text := nullif(btrim(p->>'descricao'), '');
  m app.ministries; f app.ministry_functions; ap app.access_profiles; v_novo boolean := false;
begin
  if v_nome is not null and length(v_nome) > 80 then perform app.raise_domain_error('NAME_TOO_LONG', 'Nome com ate 80 caracteres'); end if;
  if v_desc is not null and length(v_desc) > 300 then v_desc := left(v_desc, 300); end if;
  if v_cod is not null then
    select * into ap from app.access_profiles where code = v_cod and church_id = p_church_id and kind <> 'system' for update;
    if ap.id is null then perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Perfil nao encontrado'); end if;
    update app.access_profiles set name = coalesce(v_nome, name), description = coalesce(v_desc, description), updated_at = now(), updated_by = v_me
     where id = ap.id returning * into ap;
    update app.access_profile_signup set label = ap.name, updated_at = now(), updated_by_user_account_id = v_me
     where profile_id = ap.id and church_id = p_church_id and v_nome is not null;
    perform private.v39_perfis_audit(p_church_id, 'access_profile_updated', ap, null, null);
    return jsonb_build_object('ok', true, 'codigo', ap.code, 'novo', false);
  end if;

  select * into m from app.ministries where id = v_min and church_id = p_church_id;
  if m.id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  if m.status = 'closed' then perform app.raise_domain_error('MIN_CLOSED', 'Ministerio encerrado'); end if;
  if v_fun is not null then
    select * into f from app.ministry_functions where id = v_fun and ministry_id = m.id and is_active;
    if f.id is null then perform app.raise_domain_error('MIN_FUNCTION_INVALID', 'Funcao invalida ou inativa para este ministerio'); end if;
    select * into ap from app.access_profiles where kind = 'function' and ministry_function_id = f.id for update;
  else
    select * into ap from app.access_profiles where kind = 'ministry' and ministry_id = m.id for update;
  end if;

  if ap.id is null then
    insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, church_id, kind, ministry_id, ministry_function_id, created_by, updated_by)
    values ('m_' || substr(md5(gen_random_uuid()::text), 1, 12),
            coalesce(v_nome, case when f.id is null then m.name else m.name || ' · ' || f.name end),
            coalesce(v_desc, case when f.id is null then 'Visao de quem esta na equipe do ministerio ' || m.name
                                  else 'Visao de quem tem a funcao ' || f.name || ' no ministerio ' || m.name end),
            'assigned', false, true, p_church_id, case when f.id is null then 'ministry' else 'function' end, m.id, f.id, v_me, v_me)
    returning * into ap;
    v_novo := true;
    insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, sort_order, asks_gc, updated_by_user_account_id)
    values (p_church_id, ap.id, false, ap.name, 100, false, v_me) on conflict (church_id, profile_id) do nothing;
    perform private.v39_perfis_audit(p_church_id, 'access_profile_created', ap, null, jsonb_build_object('ministry_id', m.id, 'function_id', f.id));
  else
    update app.access_profiles set is_active = true, name = coalesce(v_nome, name), description = coalesce(v_desc, description), updated_at = now(), updated_by = v_me
     where id = ap.id returning * into ap;
    perform private.v39_perfis_audit(p_church_id, 'access_profile_reactivated', ap, null, null);
  end if;
  return jsonb_build_object('ok', true, 'codigo', ap.code, 'novo', v_novo);
end $f$;

create or replace function app.v39_profile_set_active(p_church_id uuid, p_profile_code text, p_ativo boolean, p_motivo text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_perfis_need_master(p_church_id); ap app.access_profiles; v_mot text := nullif(btrim(p_motivo), '');
begin
  select * into ap from app.access_profiles where code = p_profile_code and church_id = p_church_id and kind <> 'system' for update;
  if ap.id is null then perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Perfil nao encontrado'); end if;
  if not coalesce(p_ativo, false) and (v_mot is null or length(v_mot) < 3) then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.access_profiles set is_active = coalesce(p_ativo, false), updated_at = now(), updated_by = v_me where id = ap.id returning * into ap;
  perform private.v39_perfis_audit(p_church_id, case when ap.is_active then 'access_profile_reactivated' else 'access_profile_inactivated' end, ap, v_mot, null);
  return jsonb_build_object('ok', true, 'codigo', ap.code, 'ativo', ap.is_active);
end $f$;

create or replace function app.v39_profile_signup_set(p_church_id uuid, p_profile_code text, p jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_perfis_need_master(p_church_id); ap app.access_profiles; s app.access_profile_signup;
  v_mostrar boolean := coalesce((p->>'mostrar')::boolean, false);
  v_rot text := nullif(btrim(p->>'rotulo'), ''); v_exp text := nullif(btrim(p->>'explicacao'), '');
  v_ord integer := coalesce(nullif(p->>'ordem', '')::integer, 100); v_gc boolean := coalesce((p->>'pedeGc')::boolean, false);
begin
  select * into ap from app.access_profiles where code = p_profile_code and is_active and (church_id is null or church_id = p_church_id);
  if ap.id is null then perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Perfil nao encontrado'); end if;
  if ap.code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED', 'O perfil Master nunca aparece no cadastro'); end if;
  if ap.code = 'disciple' and not v_mostrar then perform app.raise_domain_error('SIGNUP_DEFAULT_REQUIRED', 'Discipulo e a opcao padrao e fica sempre no cadastro'); end if;
  if v_rot is not null and length(v_rot) > 80 then perform app.raise_domain_error('NAME_TOO_LONG', 'Nome no cadastro com ate 80 caracteres'); end if;
  if v_exp is not null and length(v_exp) > 200 then perform app.raise_domain_error('TEXT_TOO_LONG', 'Explicacao com ate 200 caracteres'); end if;
  if v_ord < 0 or v_ord > 999 then perform app.raise_domain_error('ORDER_INVALID', 'Ordem de 0 a 999'); end if;
  if ap.kind <> 'system' then v_gc := false; end if;   -- ministério/função é campo à parte; o GC segue a função principal
  insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, help_text, sort_order, asks_gc, updated_by_user_account_id)
  values (p_church_id, ap.id, v_mostrar, coalesce(v_rot, ap.name), v_exp, v_ord, v_gc, v_me)
  on conflict (church_id, profile_id) do update set show_in_signup = excluded.show_in_signup, label = excluded.label, help_text = excluded.help_text,
         sort_order = excluded.sort_order, asks_gc = excluded.asks_gc, updated_at = now(), updated_by_user_account_id = v_me
  returning * into s;
  perform private.v39_perfis_audit(p_church_id, 'access_profile_signup_set', ap, null,
                                   jsonb_build_object('mostrar', s.show_in_signup, 'rotulo', s.label, 'ordem', s.sort_order, 'pedeGc', s.asks_gc));
  return jsonb_build_object('ok', true, 'codigo', ap.code, 'mostrar', s.show_in_signup);
end $f$;

-- Edge auth (antes do login): lista do cadastro, sempre da igreja configurada na Edge
create or replace function app.edge_signup_profiles(p_church_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app as $f$
  select jsonb_build_object(
    'principais', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', coalesce(s.legacy_code, ap.code), 'nome', coalesce(s.label, ap.name),
                                          'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name))
        from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
       where s.church_id = p_church_id and s.show_in_signup and ap.kind = 'system' and ap.is_active and ap.code <> 'master'), '[]'::jsonb),
    'ministerios', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text)
                       order by s.sort_order, coalesce(s.label, ap.name))
        from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
        join app.ministries m on m.id = ap.ministry_id and m.status = 'active'
       where s.church_id = p_church_id and s.show_in_signup and ap.kind <> 'system' and ap.is_active and ap.church_id = p_church_id), '[]'::jsonb))
$f$;

-- pedido de acesso: CASE da v38 mantido; função escondida do cadastro vira Discípulo; GC só quando a função pede GC
create or replace function app.edge_create_access_request(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid, p_full_name text,
  p_whatsapp text default null, p_preferred_name text default null, p_requested_profile_code text default null, p_requested_gc_id uuid default null, p_notes text default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, auth, private as $f$
declare
  v_code    text;
  v_in      text := lower(btrim(coalesce(p_requested_profile_code, '')));
  v_profile uuid;
  v_pending integer;
  v_result  jsonb;
  v_person  uuid;
  v_gc      uuid := p_requested_gc_id;
  s         app.access_profile_signup;
begin
  if p_full_name is null or length(btrim(p_full_name)) < 2 then
    perform app.raise_domain_error('PERSON_NAME_REQUIRED', 'Nome obrigatorio', jsonb_build_object('field', 'full_name'));
  end if;

  if not coalesce(app.edge_username_available(p_username), false) then
    perform app.raise_domain_error('USERNAME_UNAVAILABLE', 'Usuario indisponivel', jsonb_build_object('field', 'username'));
  end if;

  -- v38: mais de 200 cadastros pendentes bloqueia novos pedidos
  select count(*) into v_pending from app.access_requests
   where church_id = p_church_id and status in ('pending', 'under_review', 'correction_requested');
  if v_pending > 200 then
    perform app.raise_domain_error('TOO_MANY_PENDING_REQUESTS', 'Muitos cadastros pendentes');
  end if;

  -- v38: perfil pedido vem da lista de papeis; "master" e valor desconhecido viram discipulo
  v_code := case v_in
              when 'lider' then 'leader'
              when 'discipulo' then 'disciple'
              when 'supervisor' then 'supervisor'
              when 'pastor' then 'pastor'
              when 'secretaria' then 'secretary'
              when 'tesouraria' then 'treasury'
              when 'voluntario' then 'volunteer'
              when 'voluntariolv' then 'life_home_volunteer'
              when 'voluntarioinst' then 'institute_volunteer'
              when 'profissional' then 'health_professional'
              else null end;
  -- PERFIS_1: perfil do sistema marcado pelo master para o cadastro, pelo código
  if v_code is null and v_in <> '' then
    select ap.code into v_code from app.access_profiles ap
      join app.access_profile_signup x on x.profile_id = ap.id and x.church_id = p_church_id and x.show_in_signup
     where ap.code = v_in and ap.kind = 'system' and ap.is_active and ap.code <> 'master';
  end if;
  v_code := coalesce(v_code, 'disciple');
  select x.* into s from app.access_profile_signup x join app.access_profiles ap on ap.id = x.profile_id
   where x.church_id = p_church_id and ap.code = v_code;
  if s.id is not null and not s.show_in_signup and v_code <> 'disciple' then
    v_code := 'disciple';   -- escondida do cadastro pelo master
    select x.* into s from app.access_profile_signup x join app.access_profiles ap on ap.id = x.profile_id
     where x.church_id = p_church_id and ap.code = 'disciple';
  end if;
  if s.id is not null and not s.asks_gc then v_gc := null; end if;   -- função que não participa de GC (ACESSO-2)
  select ap.id into v_profile from app.access_profiles ap where ap.code = v_code and ap.is_active;

  if v_gc is not null
     and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then
    perform app.raise_domain_error('GC_SCOPE_INVALID', 'GC nao pertence a igreja');
  end if;

  v_result := private.create_public_access_request(
    p_auth_user_id, p_username, p_email, p_church_id, left(btrim(p_full_name), 80),
    nullif(btrim(p_preferred_name), ''), v_profile, v_gc, left(p_notes, 300));

  if nullif(btrim(p_whatsapp), '') is not null then
    select ar.person_id into v_person from app.access_requests ar where ar.id = (v_result ->> 'request_id')::uuid;
    insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary)
    values (v_person, 'whatsapp', left(btrim(p_whatsapp), 20), regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), true);
  end if;

  return v_result;
end;
$f$;

-- ministério/função informado no cadastro (só os marcados pelo master para o cadastro desta igreja)
create or replace function private.v39_signup_extra_apply(p_request_id uuid, p_church_id uuid, p_code text)
returns boolean language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_extra uuid;
begin
  if nullif(btrim(p_code), '') is null then return false; end if;
  select ap.id into v_extra
    from app.access_profiles ap
    join app.access_profile_signup s on s.profile_id = ap.id and s.church_id = p_church_id and s.show_in_signup
    join app.ministries m on m.id = ap.ministry_id and m.status = 'active'
   where ap.code = lower(btrim(p_code)) and ap.church_id = p_church_id and ap.kind in ('ministry','function') and ap.is_active;
  if v_extra is null then return false; end if;
  update app.access_requests set requested_extra_profile_id = v_extra, updated_at = now()
   where id = p_request_id and church_id = p_church_id and status = 'pending';
  return found;
end $f$;

create or replace function app.edge_create_access_request_with_consent_v2(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid, p_full_name text,
  p_term_version text, p_whatsapp text default null, p_preferred_name text default null, p_requested_profile_code text default null,
  p_requested_gc_id uuid default null, p_notes text default null, p_fingerprint text default null, p_requested_extra_profile_code text default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v jsonb;
begin
  v := app.edge_create_access_request_with_consent(p_auth_user_id, p_username, p_email, p_church_id, p_full_name, p_term_version, p_whatsapp,
                                                  p_preferred_name, p_requested_profile_code, p_requested_gc_id, p_notes, p_fingerprint);
  return v || jsonb_build_object('ministerio', private.v39_signup_extra_apply((v ->> 'request_id')::uuid, p_church_id, p_requested_extra_profile_code));
end $f$;

-- pedidos de acesso: + ministério/função informado
create or replace function app.list_access_requests(p_church_id uuid, p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  if not app.has_permission('access.request.view', p_church_id, 'church', p_church_id) then
    raise exception 'Operacao nao autorizada';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', x.id, 'church_id', x.church_id, 'person_id', x.person_id, 'email', x.email,
             'requested_username', x.requested_username, 'requested_profile_id', x.requested_profile_id,
             'requested_gc_id', x.requested_gc_id, 'request_notes', x.request_notes, 'status', x.status,
             'requested_at', x.requested_at, 'decided_at', x.decided_at,
             'decided_by_user_account_id', x.decided_by_user_account_id, 'decision_reason', x.decision_reason,
             'created_at', x.created_at, 'updated_at', x.updated_at,
             'requested_extra_profile_id', x.requested_extra_profile_id,
             'requested_extra_profile_name', (select ap.name from app.access_profiles ap where ap.id = x.requested_extra_profile_id)) order by x.created_at desc)
    from (
      select ar.*
        from app.access_requests ar
       where ar.church_id = p_church_id and (p_status is null or ar.status = p_status)
       order by ar.created_at desc
       limit greatest(1, least(coalesce(p_limit, 50), 200))
      offset greatest(coalesce(p_offset, 0), 0)
    ) x
  ), '[]'::jsonb);
end;
$f$;

-- aprovação com ministério/função: aprova (approve_access_request, sem mudança) e coloca na equipe
create or replace function app.v39_access_approve(p_request_id uuid, p_confirmed_person_id uuid, p_cpf text, p_profile_id uuid,
  p_gc_id uuid default null, p_church_person_status text default 'member', p_reason text default null, p_extra_profile_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := app.current_user_account_id(); v_church uuid; r jsonb; ap app.access_profiles; m app.ministries; mm app.ministry_memberships; v_prev text;
begin
  select church_id into v_church from app.access_requests where id = p_request_id;
  r := app.approve_access_request(p_request_id, p_confirmed_person_id, p_cpf, p_profile_id, p_gc_id, p_church_person_status, p_reason);
  if p_extra_profile_id is null then
    return r || jsonb_build_object('equipe', null);
  end if;
  select * into ap from app.access_profiles where id = p_extra_profile_id and church_id = v_church and kind in ('ministry','function') and is_active;
  if ap.id is null then perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Ministerio/funcao indisponivel'); end if;
  select * into m from app.ministries where id = ap.ministry_id and church_id = v_church;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;

  select * into mm from app.ministry_memberships
   where ministry_id = m.id and person_id = p_confirmed_person_id and status in ('requested','active','paused') for update;
  if mm.id is null then
    insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, requested_by_user_account_id,
                                          approved_at, approved_by_user_account_id, notes, created_by_user_account_id, updated_by_user_account_id)
    values (v_church, m.id, p_confirmed_person_id, 'volunteer', 'active', v_me, now(), v_me, 'Entrou pelo pedido de acesso', v_me, v_me)
    returning * into mm;
  else
    v_prev := mm.status;
    if mm.status <> 'active' then
      update app.ministry_memberships set status = 'active', approved_at = coalesce(approved_at, now()),
             approved_by_user_account_id = coalesce(approved_by_user_account_id, v_me), paused_at = null, pause_reason = null, updated_by_user_account_id = v_me
       where id = mm.id returning * into mm;
    end if;
  end if;
  if ap.ministry_function_id is not null then
    insert into app.ministry_member_functions (membership_id, function_id, status, requested_at, approved_at, approved_by_user_account_id)
    values (mm.id, ap.ministry_function_id, 'approved', now(), now(), v_me)
    on conflict (membership_id, function_id) do update set status = 'approved', approved_at = now(), approved_by_user_account_id = v_me,
           rejected_at = null, rejection_reason = null, revoked_at = null, revocation_reason = null
     where app.ministry_member_functions.status <> 'approved';
  end if;
  update app.access_requests set requested_extra_profile_id = ap.id, updated_at = now() where id = p_request_id;
  perform private.v39_min_hist(v_church, 'membership', mm.id, case when v_prev is null then 'created' else 'updated' end, v_prev, mm.status,
                               'Pedido de acesso aprovado',
                               jsonb_build_object('ministry_id', m.id, 'person_id', p_confirmed_person_id, 'type', mm.membership_type,
                                                  'functions', case when ap.ministry_function_id is null then '[]'::jsonb else jsonb_build_array(ap.ministry_function_id) end,
                                                  'access_request_id', p_request_id, 'profile', ap.code));
  return r || jsonb_build_object('equipe', jsonb_build_object('ministerioId', m.id, 'membershipId', mm.id, 'perfil', ap.name));
end $f$;

-- permissões de execução
revoke all on function private.v39_min_profile_ids(uuid, uuid) from public;
revoke all on function private.v39_min_profile_people(uuid) from public;
revoke all on function private.v39_perfis_need_master(uuid) from public;
revoke all on function private.v39_perfis_audit(uuid, text, app.access_profiles, text, jsonb) from public;
revoke all on function private.v39_signup_extra_apply(uuid, uuid, text) from public;
revoke all on function app.v39_profiles_admin(uuid) from public, anon;
revoke all on function app.v39_profile_ministry_save(uuid, jsonb) from public, anon;
revoke all on function app.v39_profile_set_active(uuid, text, boolean, text) from public, anon;
revoke all on function app.v39_profile_signup_set(uuid, text, jsonb) from public, anon;
revoke all on function app.v39_access_approve(uuid, uuid, text, uuid, uuid, text, text, uuid) from public, anon;
grant execute on function app.v39_profiles_admin(uuid) to authenticated;
grant execute on function app.v39_profile_ministry_save(uuid, jsonb) to authenticated;
grant execute on function app.v39_profile_set_active(uuid, text, boolean, text) to authenticated;
grant execute on function app.v39_profile_signup_set(uuid, text, jsonb) to authenticated;
grant execute on function app.v39_access_approve(uuid, uuid, text, uuid, uuid, text, text, uuid) to authenticated;
revoke all on function app.edge_signup_profiles(uuid) from public, anon, authenticated;
revoke all on function app.edge_create_access_request_with_consent_v2(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, text) from public, anon, authenticated;
grant execute on function app.edge_signup_profiles(uuid) to service_role;
grant execute on function app.edge_create_access_request_with_consent_v2(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, text) to service_role;
-- as alteradas mantêm as permissões que já tinham (create or replace não mexe em grants)
-- PERFIS1-BODY-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 4 from information_schema.columns where table_schema = 'app' and table_name = 'access_profiles'
     and column_name in ('church_id','kind','ministry_id','ministry_function_id')) as colunas_perfil,
  (select count(*) = 0 from app.access_profiles where kind <> 'system') as so_perfis_do_sistema,
  (select count(*) >= 10 from app.access_profile_signup) as cadastro_semeado,
  (select not is_active from app.access_profiles where code = 'secretariat') as secretariat_inativo,
  (select count(*) = 8 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('v39_profiles_admin','v39_profile_ministry_save','v39_profile_set_active','v39_profile_signup_set','v39_access_approve',
                       'edge_signup_profiles','edge_create_access_request_with_consent_v2','has_permission')) as funcoes,
  (select count(*) >= 9 from private.v39_perfis1_backup) as backup_guardado,
  (select jsonb_array_length(app.edge_signup_profiles('51ee3c29-8b22-4492-a2ee-b3d7969f5426')->'principais') = 10) as cadastro_matao_10;
