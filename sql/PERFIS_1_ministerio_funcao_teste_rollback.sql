-- =====================================================================
-- PERFIS_1 · Perfis (visões) por ministério e por função · TESTE COM ROLLBACK
-- Rodar inteiro no SQL Editor. Resultado esperado (é um ERRO de propósito, nada fica gravado):
--   ERROR P0001: TESTE PERFIS_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok; T5 ok; T6 ok; T7 ok; T8 ok; T9 ok; T10 ok (REVERTER ok)
--   Rodado pelo conector em 28/11/2026: PASS T1–T10 (banco conferido depois: nada gravado).
--   T1  só o master cria a visão; nasce sem permissão, fora do cadastro e fora da lista de perfil principal
--   T2  master marca permissões; módulo de administração recusado; outra igreja não vê nem altera; auditoria gravada
--   T3  visão vem da equipe: sem a função não vale; com a função (posta pelo líder) vale; menu marca doMinisterio
--   T4  visão do ministério vale para a equipe e o líder, também no Financeiro (v39_fin_has); negar vence
--   T5  saiu da equipe ou perfil inativado: perde a visão; inativar exige motivo
--   T6  cadastro: Master nunca, Discípulo sempre; só master configura; Pastor escondido vira Discípulo; GC só quando pede
--   T7  ministério/função do pedido: só o marcado para o cadastro desta igreja
--   T8  aprovação: sem permissão recusa; aprovado entra na equipe e na função, já com a visão; histórico do ministério
--   T9  permissões dos perfis do sistema não mudaram
--   T10 REVERTER: funções voltam, visão some
-- =====================================================================
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_ch2 uuid := gen_random_uuid();
  v_au_m uuid := gen_random_uuid(); v_au_l uuid := gen_random_uuid(); v_au_v uuid := gen_random_uuid(); v_au_n uuid := gen_random_uuid();
  v_p_m uuid; v_p_l uuid; v_p_v uuid; v_ua_m uuid; v_ua_l uuid; v_ua_v uuid; v_cua uuid; v_prof uuid;
  v_kids uuid; v_fprof uuid; v_gc uuid; v_req uuid; v_cod_min text; v_cod_fun text;
  v_n_pastor integer := (select count(*) from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code = 'pastor');
  v_n_tes integer := (select count(*) from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code = 'treasury');
  r jsonb; v_s text; v_res text := '';
begin
  -- APLICAR (identico ao _aplicar, sem begin/commit)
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

  create function pg_temp.p1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p::text, true) $x$;
  create function pg_temp.p1_q(p_sql text) returns jsonb language plpgsql as $x$
    declare v jsonb; begin execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return v; end $x$;
  create function pg_temp.p1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'set local role authenticated'; execute 'select (' || p_sql || ')'; execute 'reset role'; return 'OK';
    exception when others then return sqlerrm; end $x$;

  -- igrejas, pessoas e contas (Master nas duas igrejas; Líder e Voluntário discípulos na igreja A)
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste PERFIS_1 A', 'teste-perfis1a-' || left(v_ch::text, 8)),
                                                   (v_ch2, 'Igreja Teste PERFIS_1 B', 'teste-perfis1b-' || left(v_ch2::text, 8));
  insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, sort_order, asks_gc, legacy_code)
  select c.id, s.profile_id, s.show_in_signup, s.label, s.sort_order, s.asks_gc, s.legacy_code
    from (values (v_ch), (v_ch2)) c(id)
    cross join (select distinct on (profile_id) * from app.access_profile_signup where church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426') s;
  insert into auth.users (id, email) values (v_au_m, 'p1m@teste.invalid'), (v_au_l, 'p1l@teste.invalid'), (v_au_v, 'p1v@teste.invalid'), (v_au_n, 'p1n@teste.invalid');
  insert into app.people (full_name) values ('P1 Master') returning id into v_p_m;
  insert into app.people (full_name) values ('P1 Lider') returning id into v_p_l;
  insert into app.people (full_name) values ('P1 Voluntario') returning id into v_p_v;
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_p_m, 'active'), (v_ch, v_p_l, 'active'), (v_ch, v_p_v, 'active'), (v_ch2, v_p_m, 'active');
  select id into v_prof from app.access_profiles where code = 'master';
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au_m, v_p_m, 'active', now(), 'p1master') returning id into v_ua_m;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua_m, 'active', now() - interval '1 day', now() - interval '1 day', v_ua_m) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch2, v_ua_m, 'active', now() - interval '1 day', now() - interval '1 day', v_ua_m) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
  select id into v_prof from app.access_profiles where code = 'disciple';
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au_l, v_p_l, 'active', now(), 'p1lider') returning id into v_ua_l;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua_l, 'active', now() - interval '1 day', now() - interval '1 day', v_ua_m) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au_v, v_p_v, 'active', now(), 'p1volunt') returning id into v_ua_v;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua_v, 'active', now() - interval '1 day', now() - interval '1 day', v_ua_m) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');

  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_min_save(%L, %L::jsonb)', v_ch, jsonb_build_object('nome', 'Kids', 'tipo', 'kids', 'liderId', v_p_l)));
  v_kids := (r->>'id')::uuid;
  r := pg_temp.p1_q(format('app.v39_min_function_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'nome', 'Professor')));
  v_fprof := (r->>'id')::uuid;
  if v_kids is null or v_fprof is null then raise exception 'FALHOU preparo: %', r; end if;

  -- T1 só o master cria a visão; perfil nasce sem permissão e não aparece no cadastro
  perform pg_temp.p1_as(v_au_l);
  v_s := pg_temp.p1_err(format('app.v39_profile_ministry_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids)));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T1a (lider criou perfil): %', v_s; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_profile_ministry_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids)));
  v_cod_min := r->>'codigo';
  r := pg_temp.p1_q(format('app.v39_profile_ministry_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'funcaoId', v_fprof, 'nome', 'Professor do Kids')));
  v_cod_fun := r->>'codigo';
  if v_cod_min is null or v_cod_fun is null or v_cod_min = v_cod_fun then raise exception 'FALHOU T1b: % %', v_cod_min, v_cod_fun; end if;
  r := pg_temp.p1_q(format('app.v39_profile_ministry_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids)));
  if r->>'codigo' <> v_cod_min or (r->>'novo')::boolean then raise exception 'FALHOU T1c (duplicou a visao do ministerio): %', r; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code in (v_cod_min, v_cod_fun)) then
    raise exception 'FALHOU T1d: perfil novo nasceu com permissao'; end if;
  r := pg_temp.p1_q(format('app.v39_profiles_admin(%L)', v_ch));
  if (select count(*) from jsonb_array_elements(r->'perfis') x where x->>'tipo' <> 'system') <> 2
     or jsonb_array_length(r->'ministerios') <> 1 then raise exception 'FALHOU T1e (admin): %', r; end if;
  if jsonb_array_length(app.edge_signup_profiles(v_ch)->'ministerios') <> 0 then raise exception 'FALHOU T1f: apareceu no cadastro sem o master marcar'; end if;
  r := pg_temp.p1_q('app.v39_list_access_profiles()');
  if exists (select 1 from jsonb_array_elements(r) x where x->>'code' in (v_cod_min, v_cod_fun)) then raise exception 'FALHOU T1g: perfil de equipe na lista de perfil principal'; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2 master marca permissões; módulo de administração recusado; outra igreja não enxerga
  r := pg_temp.p1_q(format('app.v39_set_profile_permissions(%L, %L, %L::jsonb, %L)', v_ch, v_cod_fun, '[{"code":"events.view","liberada":true}]', 'teste T2'));
  if (r->>'liberadas')::int <> 1 then raise exception 'FALHOU T2a: %', r; end if;
  v_s := pg_temp.p1_err(format('app.v39_set_profile_permissions(%L, %L, %L::jsonb, %L)', v_ch, v_cod_fun, '[{"code":"access.manage","liberada":true}]', 'teste T2'));
  if v_s not like '%PROFILE_PERMISSION_NOT_ALLOWED%' then raise exception 'FALHOU T2b (deu permissao de administracao): %', v_s; end if;
  r := pg_temp.p1_q(format('app.v39_profile_permissions(%L, %L)', v_ch, v_cod_fun));
  if exists (select 1 from jsonb_array_elements(r->'permissoes') x where x->>'modulo' in ('access','security','auth','audit')) then raise exception 'FALHOU T2c: lista com modulo de administracao'; end if;
  v_s := pg_temp.p1_err(format('app.v39_profile_permissions(%L, %L)', v_ch2, v_cod_fun));
  if v_s not like '%PROFILE_NOT_AVAILABLE%' then raise exception 'FALHOU T2d (perfil visto em outra igreja): %', v_s; end if;
  v_s := pg_temp.p1_err(format('app.v39_set_profile_permissions(%L, %L, %L::jsonb, %L)', v_ch2, v_cod_fun, '[{"code":"events.view","liberada":true}]', 'teste T2'));
  if v_s not like '%PROFILE_NOT_AVAILABLE%' then raise exception 'FALHOU T2e (alterado por outra igreja): %', v_s; end if;
  if not exists (select 1 from audit.events where church_id = v_ch and action = 'access_profile_permissions_set') then raise exception 'FALHOU T2f: sem auditoria'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 a visão vem da equipe: sem função não vale; líder coloca na função e vale (has_permission e menu)
  perform pg_temp.p1_as(v_au_v);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'false'::jsonb then raise exception 'FALHOU T3a: ja tinha a permissao'; end if;
  perform pg_temp.p1_as(v_au_l);
  r := pg_temp.p1_q(format('app.v39_min_member_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'pessoaId', v_p_v)));
  perform pg_temp.p1_as(v_au_v);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'false'::jsonb then raise exception 'FALHOU T3b: valeu sem a funcao'; end if;
  perform pg_temp.p1_as(v_au_l);
  r := pg_temp.p1_q(format('app.v39_min_member_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'pessoaId', v_p_v, 'funcoes', jsonb_build_array(v_fprof))));
  perform pg_temp.p1_as(v_au_v);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'true'::jsonb then raise exception 'FALHOU T3c: a funcao nao deu a visao'; end if;
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch2)) <> 'false'::jsonb then raise exception 'FALHOU T3d: valeu em outra igreja'; end if;
  r := pg_temp.p1_q(format('app.v39_my_module_access(%L)', v_ch));
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'modulo' = 'events' and (x->>'doMinisterio')::boolean) then raise exception 'FALHOU T3e (menu): %', r; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_user_module_access(%L, %L)', v_ch, v_ua_v));
  if jsonb_array_length(r->'ministerios') <> 2 then raise exception 'FALHOU T3f (visao do ministerio + da funcao): %', r; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 visão do ministério (toda a equipe) no Financeiro; negar no perfil vence
  r := pg_temp.p1_q(format('app.v39_set_profile_permissions(%L, %L, %L::jsonb, %L)', v_ch, v_cod_min, '[{"code":"financial.reports.view","liberada":true}]', 'teste T4'));
  perform pg_temp.p1_as(v_au_v);
  if not private.v39_fin_has(v_ch, 'financial.reports.view') then raise exception 'FALHOU T4a: fin_has sem a visao do ministerio'; end if;
  perform pg_temp.p1_as(v_au_l);   -- líder do ministério também tem a visão do ministério
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'financial.reports.view', v_ch)) <> 'true'::jsonb then raise exception 'FALHOU T4b: lider sem a visao'; end if;
  insert into app.profile_permissions (profile_id, permission_id, effect)
  select ap.id, p.id, 'deny' from app.access_profiles ap, app.permissions p where ap.code = v_cod_fun and p.code = 'financial.reports.view';
  perform pg_temp.p1_as(v_au_v);
  if private.v39_fin_has(v_ch, 'financial.reports.view') or pg_temp.p1_q(format('app.has_permission(%L, %L)', 'financial.reports.view', v_ch)) <> 'false'::jsonb then
    raise exception 'FALHOU T4c: negar nao venceu'; end if;
  delete from app.profile_permissions where effect = 'deny' and profile_id = (select id from app.access_profiles where code = v_cod_fun);
  v_res := v_res || 'T4 ok; ';

  -- T5 sai da equipe: perde a visão. Perfil inativado: perde a visão
  perform pg_temp.p1_as(v_au_l);
  r := pg_temp.p1_q(format('app.v39_min_member_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'pessoaId', v_p_v, 'status', 'ended', 'motivo', 'teste T5')));
  perform pg_temp.p1_as(v_au_v);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'false'::jsonb or private.v39_fin_has(v_ch, 'financial.reports.view') then
    raise exception 'FALHOU T5a: continuou com a visao fora da equipe'; end if;
  perform pg_temp.p1_as(v_au_m);
  v_s := pg_temp.p1_err(format('app.v39_profile_set_active(%L, %L, false, %L)', v_ch, v_cod_min, ''));
  if v_s not like '%REASON_REQUIRED%' then raise exception 'FALHOU T5b: %', v_s; end if;
  r := pg_temp.p1_q(format('app.v39_profile_set_active(%L, %L, false, %L)', v_ch, v_cod_min, 'teste T5'));
  perform pg_temp.p1_as(v_au_l);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'financial.reports.view', v_ch)) <> 'false'::jsonb then raise exception 'FALHOU T5c: perfil inativo valeu'; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_profile_set_active(%L, %L, true, null)', v_ch, v_cod_min));
  v_res := v_res || 'T5 ok; ';

  -- T6 cadastro: master marca o que aparece; Master nunca; Discípulo não sai; Pastor escondido vira Discípulo; GC só quando pede
  v_s := pg_temp.p1_err(format('app.v39_profile_signup_set(%L, %L, %L::jsonb)', v_ch, 'master', '{"mostrar":true}'));
  if v_s not like '%PROFILE_LOCKED%' then raise exception 'FALHOU T6a: %', v_s; end if;
  v_s := pg_temp.p1_err(format('app.v39_profile_signup_set(%L, %L, %L::jsonb)', v_ch, 'disciple', '{"mostrar":false}'));
  if v_s not like '%SIGNUP_DEFAULT_REQUIRED%' then raise exception 'FALHOU T6b: %', v_s; end if;
  perform pg_temp.p1_as(v_au_l);
  v_s := pg_temp.p1_err(format('app.v39_profile_signup_set(%L, %L, %L::jsonb)', v_ch, v_cod_fun, '{"mostrar":true}'));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T6c: %', v_s; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_profile_signup_set(%L, %L, %L::jsonb)', v_ch, v_cod_fun, '{"mostrar":true,"rotulo":"Professor do Kids","explicacao":"Ajuda nas salas","ordem":5}'));
  r := pg_temp.p1_q(format('app.v39_profile_signup_set(%L, %L, %L::jsonb)', v_ch, 'pastor', '{"mostrar":false,"rotulo":"Pastor","ordem":40,"pedeGc":true}'));
  r := app.edge_signup_profiles(v_ch);
  if jsonb_array_length(r->'principais') <> 9 or jsonb_array_length(r->'ministerios') <> 1 or r->'ministerios'->0->>'codigo' <> v_cod_fun
     or exists (select 1 from jsonb_array_elements(r->'principais') x where x->>'codigo' in ('pastor','master')) then raise exception 'FALHOU T6d (lista): %', r; end if;
  if r->'principais'->0->>'codigo' <> 'discipulo' or (r->'principais'->0->>'pedeGc')::boolean is not true then raise exception 'FALHOU T6e (ordem/GC): %', r; end if;
  insert into app.growth_groups (church_id, name) values (v_ch, 'GC Teste P1') returning id into v_gc;
  r := app.edge_create_access_request(v_au_n, 'p1novo', 'p1n@teste.invalid', v_ch, 'P1 Novo', null, null, 'pastor', v_gc, null);
  v_req := (r->>'request_id')::uuid;
  if (select ap.code from app.access_requests ar join app.access_profiles ap on ap.id = ar.requested_profile_id where ar.id = v_req) <> 'disciple'
     or (select requested_gc_id from app.access_requests where id = v_req) is distinct from v_gc then raise exception 'FALHOU T6f: pastor escondido nao virou discipulo'; end if;
  update app.access_requests set status = 'cancelled' where id = v_req;
  r := app.edge_create_access_request(v_au_n, 'p1novo2', 'p1n@teste.invalid', v_ch, 'P1 Novo', null, null, 'tesouraria', v_gc, null);
  if (select requested_gc_id from app.access_requests where id = (r->>'request_id')::uuid) is not null then raise exception 'FALHOU T6g: GC gravado para funcao sem GC'; end if;
  update app.access_requests set status = 'cancelled' where id = (r->>'request_id')::uuid;
  v_res := v_res || 'T6 ok; ';

  -- T7 pedido com ministério/função: só aceita o que está no cadastro desta igreja
  r := app.edge_create_access_request(v_au_n, 'p1novo3', 'p1n@teste.invalid', v_ch, 'P1 Novo', null, null, 'discipulo', null, null);
  v_req := (r->>'request_id')::uuid;
  if private.v39_signup_extra_apply(v_req, v_ch, v_cod_min) then raise exception 'FALHOU T7a: aceitou ministerio fora do cadastro'; end if;
  if private.v39_signup_extra_apply(v_req, v_ch2, v_cod_fun) then raise exception 'FALHOU T7b: aceitou outra igreja'; end if;
  if not private.v39_signup_extra_apply(v_req, v_ch, upper(v_cod_fun)) then raise exception 'FALHOU T7c: nao gravou a funcao'; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.list_access_requests(%L, null, 50, 0)', v_ch));
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_req::text and x->>'requested_extra_profile_name' = 'Professor do Kids') then raise exception 'FALHOU T7d: %', r; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8 aprovação: quem não aprova é recusado; aprovado entra na equipe, na função, e já tem a visão
  perform pg_temp.p1_as(v_au_v);
  v_s := pg_temp.p1_err(format('app.v39_access_approve(%L, %L, null, %L, null, %L, %L, %L)', v_req,
          (select person_id from app.access_requests where id = v_req), (select id from app.access_profiles where code = 'disciple'), 'member', 'teste', (select id from app.access_profiles where code = v_cod_fun)));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T8a: %', v_s; end if;
  perform pg_temp.p1_as(v_au_m);
  r := pg_temp.p1_q(format('app.v39_access_approve(%L, %L, null, %L, null, %L, %L, %L)', v_req,
          (select person_id from app.access_requests where id = v_req), (select id from app.access_profiles where code = 'disciple'), 'member', 'teste T8', (select id from app.access_profiles where code = v_cod_fun)));
  if r->>'status' <> 'approved' or r->'equipe'->>'ministerioId' <> v_kids::text then raise exception 'FALHOU T8b: %', r; end if;
  if not exists (select 1 from app.ministry_memberships mm join app.ministry_member_functions mf on mf.membership_id = mm.id
                  where mm.ministry_id = v_kids and mm.person_id = (select person_id from app.access_requests where id = v_req)
                    and mm.status = 'active' and mf.function_id = v_fprof and mf.status = 'approved') then raise exception 'FALHOU T8c: nao entrou na equipe/funcao'; end if;
  perform pg_temp.p1_as(v_au_n);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'true'::jsonb then raise exception 'FALHOU T8d: aprovado sem a visao'; end if;
  if not exists (select 1 from app.ministry_history where entity_id = (r->'equipe'->>'membershipId')::uuid) then raise exception 'FALHOU T8e: sem historico'; end if;
  v_res := v_res || 'T8 ok; ';

  -- T9 perfis do sistema sem mudança: pastor/tesouraria seguem com as mesmas permissões
  if (select count(*) from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code = 'pastor') <> v_n_pastor
     or (select count(*) from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code = 'treasury') <> v_n_tes then
    raise exception 'FALHOU T9: permissoes dos perfis do sistema mudaram'; end if;
  v_res := v_res || 'T9 ok; ';

  -- T10 REVERTER
  reset role;
  -- REVERTER (identico ao _reverter, sem begin/commit)
-- PERFIS1-REVERTER-BEGIN
do $r$
declare b record; v_n integer := 0;
begin
  if to_regclass('private.v39_perfis1_backup') is null then
    raise exception 'PERFIS_1 REVERTER ABORTADO: copia das funcoes (private.v39_perfis1_backup) nao existe. Nada foi alterado.';
  end if;
  for b in select fn, def from private.v39_perfis1_backup loop
    execute b.def; v_n := v_n + 1;
  end loop;
  if v_n < 9 then
    raise exception 'PERFIS_1 REVERTER ABORTADO: copia incompleta (% funcoes). Nada foi alterado.', v_n;
  end if;
end $r$;

update app.access_profiles set is_active = false, updated_at = now() where kind <> 'system' and is_active;
update app.access_profiles set is_active = true, updated_at = now(),
       description = nullif(replace(description, ' [PERFIS_1: inativado, duplicado de secretary]', ''), '')
 where code = 'secretariat' and description like '%[PERFIS_1: inativado%';

drop function if exists app.v39_access_approve(uuid, uuid, text, uuid, uuid, text, text, uuid);
drop function if exists app.edge_create_access_request_with_consent_v2(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, text);
drop function if exists app.edge_signup_profiles(uuid);
drop function if exists app.v39_profile_signup_set(uuid, text, jsonb);
drop function if exists app.v39_profile_set_active(uuid, text, boolean, text);
drop function if exists app.v39_profile_ministry_save(uuid, jsonb);
drop function if exists app.v39_profiles_admin(uuid);
drop function if exists private.v39_signup_extra_apply(uuid, uuid, text);
drop function if exists private.v39_perfis_audit(uuid, text, app.access_profiles, text, jsonb);
drop function if exists private.v39_perfis_need_master(uuid);
drop function if exists private.v39_min_profile_people(uuid);
drop function if exists private.v39_min_profile_ids(uuid, uuid);
-- PERFIS1-REVERTER-END

  perform pg_temp.p1_as(v_au_n);
  if pg_temp.p1_q(format('app.has_permission(%L, %L)', 'events.view', v_ch)) <> 'false'::jsonb then raise exception 'FALHOU T10a: visao continuou depois do REVERTER'; end if;
  if to_regprocedure('app.v39_profiles_admin(uuid)') is not null or to_regprocedure('private.v39_min_profile_ids(uuid,uuid)') is not null then
    raise exception 'FALHOU T10b: funcoes novas ficaram'; end if;
  if pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) like '%PERFIS_1%' then raise exception 'FALHOU T10c: has_permission nao voltou'; end if;
  v_res := v_res || 'T10 ok (REVERTER ok)';

  raise exception 'TESTE PERFIS_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
