-- =====================================================================
-- CAD_MIN_1 · APLICAR · cadastro por ministério (decisões do Diogo em 02/12/2026)
--   - A pessoa marca no cadastro em quais ministérios serve (e se é líder). O nível continua no cadastro.
--   - Cada ministério tem "perfis padrão" para membros e para líderes (app.ministry_default_profiles),
--     configurados na tela do ministério (master: todos; líder: só perfis de ministério, só no dele).
--   - Na liberação, os perfis padrão dos ministérios pedidos já vêm marcados e a pessoa entra na equipe
--     de cada ministério (líder entra como coordenador). Acessos extras o líder dá no dia a dia.
--   - Viver Matão: cria Música, Instituto e Secretaria (se não existirem) e os padrões combinados:
--       Voluntários = Voluntário + Recepção + Voluntário Lar de Vida + Voluntário Instituto
--       Música = Músico · Kids = Professor · Instituto = Voluntário Instituto · Secretaria = Secretaria
--       Líder de qualquer ministério: + Líder de ministério (daquele ministério)
--   - Profissional de saúde (prontuário) não entra em padrão nenhum: só manual.
--   Nada é apagado. Reverter: CAD_MIN_1_reverter.sql (as tabelas e os ministérios criados ficam).
-- =====================================================================
begin;

-- CADMIN1-BODY-BEGIN
do $g$
begin
  if to_regclass('app.ministry_default_profiles') is not null then
    raise exception 'CAD_MIN_1 ABORTADO: ja aplicado (app.ministry_default_profiles existe). Nada foi alterado.';
  end if;
end $g$;

-- 1) perfis padrão de cada ministério
create table app.ministry_default_profiles (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  ministry_id uuid not null references app.ministries(id) on update restrict on delete restrict,
  profile_id uuid not null references app.access_profiles(id) on update restrict on delete restrict,
  for_leader boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict
);
create unique index ministry_default_profiles_uq on app.ministry_default_profiles (ministry_id, profile_id, for_leader);
create index ministry_default_profiles_church on app.ministry_default_profiles (church_id, ministry_id);
alter table app.ministry_default_profiles enable row level security;   -- sem policy: só pelas funções abaixo
revoke all on app.ministry_default_profiles from anon, authenticated;
create trigger ministry_default_profiles_set_updated_at before update on app.ministry_default_profiles
  for each row execute function app.set_updated_at();

-- 2) ministérios informados no pedido de acesso
create table app.access_request_ministries (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references app.access_requests(id) on update restrict on delete restrict,
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  ministry_id uuid not null references app.ministries(id) on update restrict on delete restrict,
  as_leader boolean not null default false,
  created_at timestamptz not null default now(),
  constraint access_request_ministries_uq unique (request_id, ministry_id)
);
alter table app.access_request_ministries enable row level security;
revoke all on app.access_request_ministries from anon, authenticated;

-- 3) Viver Matão: ministérios que faltam + padrões combinados
do $s$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_ua uuid;
begin
  select ua.id into v_ua from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master'
   where ua.status = 'active' order by ua.created_at limit 1;
  if v_ua is null then raise exception 'CAD_MIN_1 ABORTADO: sem conta master ativa na Viver Matao'; end if;

  insert into app.ministries (church_id, name, status, kind, created_by_user_account_id, updated_by_user_account_id, notes)
  select v_ch, x.nome, 'active', 'general', v_ua, v_ua, 'Criado pelo CAD_MIN_1 (cadastro por ministério)'
    from (values ('Música'), ('Instituto'), ('Secretaria')) x(nome)
   where not exists (select 1 from app.ministries m where m.church_id = v_ch and lower(m.name) = lower(x.nome) and m.status in ('planned', 'active'));

  insert into app.ministry_default_profiles (church_id, ministry_id, profile_id, for_leader, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, m.id, ap.id, false, v_ua, v_ua
    from (values ('voluntários', 'volunteer'), ('voluntários', 'reception'), ('voluntários', 'life_home_volunteer'),
                 ('voluntários', 'institute_volunteer'), ('música', 'musician'), ('kids', 'teacher'),
                 ('instituto', 'institute_volunteer'), ('secretaria', 'secretary')) d(min, code)
    join app.ministries m on m.church_id = v_ch and lower(m.name) = d.min and m.status in ('planned', 'active')
    join app.access_profiles ap on ap.code = d.code and ap.church_id is null and ap.is_active
  on conflict (ministry_id, profile_id, for_leader) do nothing;

  insert into app.ministry_default_profiles (church_id, ministry_id, profile_id, for_leader, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, m.id, ap.id, true, v_ua, v_ua
    from app.ministries m join app.access_profiles ap on ap.code = 'ministry_leader' and ap.church_id is null and ap.is_active
   where m.church_id = v_ch and m.status in ('planned', 'active')
  on conflict (ministry_id, profile_id, for_leader) do nothing;
end $s$;

-- 4) perfis padrão de um ministério (membro; líder soma os de líder). Escopo igreja/GC vai sem ministério.
create function private.v39_ministry_profiles_for(p_church_id uuid, p_ministry_id uuid, p_leader boolean) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select coalesce(jsonb_agg(x.j order by x.nome), '[]'::jsonb) from (
    select distinct on (ap.id) ap.name nome,
           jsonb_build_object('code', ap.code, 'name', ap.name,
                              'ministerioId', case when ap.scope_mode in ('ministry', 'both') then p_ministry_id end) j
      from app.ministry_default_profiles d
      join app.access_profiles ap on ap.id = d.profile_id and ap.is_active
     where d.church_id = p_church_id and d.ministry_id = p_ministry_id and d.is_active and (not d.for_leader or coalesce(p_leader, false))
     order by ap.id) x
$f$;
revoke all on function private.v39_ministry_profiles_for(uuid, uuid, boolean) from public, anon, authenticated;

-- 5) cadastro: grava os ministérios informados (só ministério ativo da igreja do pedido; até 20)
create function private.v39_signup_ministries_apply(p_request_id uuid, p_church_id uuid, p_ministerios jsonb) returns integer
language plpgsql security definer set search_path to 'pg_catalog', 'app'
as $f$
declare v_item jsonb; v_min uuid; v_n integer := 0;
begin
  if p_ministerios is null or jsonb_typeof(p_ministerios) <> 'array' then return 0; end if;
  for v_item in select value from jsonb_array_elements(p_ministerios) limit 20 loop
    v_min := case when (v_item->>'ministerioId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (v_item->>'ministerioId')::uuid end;
    continue when v_min is null or not exists (select 1 from app.ministries m where m.id = v_min and m.church_id = p_church_id and m.status = 'active');
    insert into app.access_request_ministries (request_id, church_id, ministry_id, as_leader)
    values (p_request_id, p_church_id, v_min, coalesce((v_item->>'lider')::boolean, false))
    on conflict (request_id, ministry_id) do update set as_leader = app.access_request_ministries.as_leader or excluded.as_leader;
    v_n := v_n + 1;
  end loop;
  return v_n;
end $f$;
revoke all on function private.v39_signup_ministries_apply(uuid, uuid, jsonb) from public, anon, authenticated;

create function app.edge_create_access_request_with_consent_v4(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid,
  p_full_name text, p_term_version text, p_whatsapp text, p_preferred_name text, p_requested_profile_code text, p_requested_gc_id uuid,
  p_notes text, p_fingerprint text, p_perfis jsonb, p_ministerios jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v jsonb; v_req uuid;
begin
  v := app.edge_create_access_request_with_consent(p_auth_user_id, p_username, p_email, p_church_id, p_full_name, p_term_version,
         p_whatsapp, p_preferred_name, p_requested_profile_code, p_requested_gc_id, p_notes, p_fingerprint);
  v_req := (v ->> 'request_id')::uuid;
  return v || jsonb_build_object('perfis', private.v39_signup_profiles_apply(v_req, p_church_id, p_perfis),
                                 'ministerios', private.v39_signup_ministries_apply(v_req, p_church_id, p_ministerios));
end $f$;
revoke all on function app.edge_create_access_request_with_consent_v4(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function app.edge_create_access_request_with_consent_v4(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb) to service_role;

-- 6) lista do cadastro: avisa o app que o cadastro é por ministério (porMinisterio). O resto é igual ao PERFIS_2.
create or replace function app.edge_signup_profiles(p_church_id uuid) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select jsonb_build_object(
    'principais', coalesce((select jsonb_agg(jsonb_build_object('codigo', coalesce(s.legacy_code, ap.code), 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.kind = 'system' and ap.is_active and ap.code <> 'master' and ap.code <> 'volunteer_level' and ap.scope_mode in ('church', 'gc')), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id join app.ministries m on m.id = ap.ministry_id and m.status = 'active'
      where s.church_id = p_church_id and s.show_in_signup and ap.kind not in ('system', 'church') and ap.is_active and ap.church_id = p_church_id), '[]'::jsonb),
    'niveis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by ap.level_order, s.sort_order)
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'jornada' and ap.is_active), '[]'::jsonb),
    'perfis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'escopo', ap.scope_mode, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'funcao' and ap.is_active and ap.kind in ('system', 'church') and ap.code <> 'gc_area' and (ap.church_id is null or ap.church_id = p_church_id)), '[]'::jsonb),
    'listaMinisterios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name) order by m.name)
      from app.ministries m where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb),
    'porMinisterio', true)
$f$;

-- 7) liberação: ministérios pedidos, com os perfis padrão de cada um (já com o escopo certo)
create function app.v39_access_request_ministries(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
begin
  if not app.has_permission('access.request.view', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((
    select jsonb_object_agg(r.id::text, (
      select jsonb_agg(jsonb_build_object('ministerioId', m.id, 'nome', m.name, 'lider', arm.as_leader,
                                          'perfis', private.v39_ministry_profiles_for(p_church_id, m.id, arm.as_leader)) order by m.name)
        from app.access_request_ministries arm join app.ministries m on m.id = arm.ministry_id
       where arm.request_id = r.id))
      from app.access_requests r
     where r.church_id = p_church_id and r.status in ('pending', 'under_review', 'correction_requested')
       and exists (select 1 from app.access_request_ministries x where x.request_id = r.id)), '{}'::jsonb);
end $f$;
revoke all on function app.v39_access_request_ministries(uuid) from public, anon;
grant execute on function app.v39_access_request_ministries(uuid) to authenticated;

-- 8) liberar com ministérios: v2 (perfis, sem repetidos) + entra na equipe de cada ministério
create function app.v39_access_approve_v3(p_request_id uuid, p_confirmed_person_id uuid, p_cpf text, p_profile_id uuid, p_gc_id uuid,
  p_church_person_status text, p_reason text, p_perfis jsonb, p_ministerios jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_actor uuid := app.current_user_account_id(); r jsonb; v_church uuid; v_perfis jsonb; v_item jsonb; v_min uuid;
  v_tipo text; mm app.ministry_memberships; v_prev text; v_n integer := 0;
begin
  select church_id into v_church from app.access_requests where id = p_request_id;
  -- perfis sem repetição (o mesmo perfil de igreja pode vir de dois ministérios)
  select coalesce(jsonb_agg(e), '[]'::jsonb) into v_perfis from (
    select distinct on (lower(btrim(e->>'codigo')), coalesce(e->>'ministerioId', '')) e
      from jsonb_array_elements(case when jsonb_typeof(p_perfis) = 'array' then p_perfis else '[]'::jsonb end) e
     where coalesce(btrim(e->>'codigo'), '') <> '') s;
  r := app.v39_access_approve_v2(p_request_id, p_confirmed_person_id, p_cpf, p_profile_id, p_gc_id, p_church_person_status, p_reason, v_perfis);
  if p_ministerios is not null and jsonb_typeof(p_ministerios) = 'array' then
    for v_item in select value from jsonb_array_elements(p_ministerios) limit 20 loop
      v_min := case when (v_item->>'ministerioId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (v_item->>'ministerioId')::uuid end;
      continue when v_min is null or not exists (select 1 from app.ministries m where m.id = v_min and m.church_id = v_church and m.status in ('planned', 'active'));
      v_tipo := case when coalesce((v_item->>'lider')::boolean, false) then 'coordinator' else 'volunteer' end;
      select * into mm from app.ministry_memberships where ministry_id = v_min and person_id = p_confirmed_person_id and status in ('requested', 'active', 'paused') for update;
      if mm.id is null then
        insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, requested_by_user_account_id,
                                              approved_at, approved_by_user_account_id, notes, created_by_user_account_id, updated_by_user_account_id)
        values (v_church, v_min, p_confirmed_person_id, v_tipo, 'active', v_actor, now(), v_actor, 'Entrou pelo cadastro (CAD_MIN_1)', v_actor, v_actor)
        returning * into mm;
        perform private.v39_min_hist(v_church, 'membership', mm.id, 'created', null, 'active', 'Cadastro aprovado',
          jsonb_build_object('ministry_id', v_min, 'person_id', p_confirmed_person_id, 'type', v_tipo, 'origem', 'CAD_MIN_1'));
      elsif mm.status <> 'active' or (v_tipo = 'coordinator' and mm.membership_type not in ('leader', 'assistant', 'coordinator')) then
        v_prev := mm.status;
        update app.ministry_memberships set status = 'active', approved_at = coalesce(approved_at, now()),
               approved_by_user_account_id = coalesce(approved_by_user_account_id, v_actor), paused_at = null, pause_reason = null,
               membership_type = case when v_tipo = 'coordinator' and membership_type not in ('leader', 'assistant') then 'coordinator' else membership_type end,
               updated_by_user_account_id = v_actor
         where id = mm.id returning * into mm;
        perform private.v39_min_hist(v_church, 'membership', mm.id, 'updated', v_prev, mm.status, 'Cadastro aprovado',
          jsonb_build_object('ministry_id', v_min, 'person_id', p_confirmed_person_id, 'type', mm.membership_type, 'origem', 'CAD_MIN_1'));
      end if;
      mm := null;
      v_n := v_n + 1;
    end loop;
  end if;
  return r || jsonb_build_object('ministerios', v_n);
end $f$;
revoke all on function app.v39_access_approve_v3(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb) from public, anon;
grant execute on function app.v39_access_approve_v3(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb) to authenticated;

-- 9) tela do ministério: ler e gravar os perfis padrão
--    master (access.user.change_profile): qualquer perfil de função; líder do ministério: só perfis de ministério
--    (escopo ministry/both), sem "Líder de ministério". O que o líder não pode mexer fica como está.
create function app.v39_ministry_default_profiles_get(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_actor uuid := app.current_user_account_id(); v_master boolean; v_lider boolean;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id) then
    perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  v_master := app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id);
  v_lider := coalesce(private.v39_min_role(p_church_id, p_ministry_id), '') in ('leader', 'admin');
  if not v_master and not v_lider then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  return jsonb_build_object(
    'master', v_master,
    'membros', coalesce((select jsonb_agg(ap.code order by ap.name) from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
                          where d.ministry_id = p_ministry_id and d.church_id = p_church_id and d.is_active and not d.for_leader and ap.is_active), '[]'::jsonb),
    'lideres', coalesce((select jsonb_agg(ap.code order by ap.name) from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
                          where d.ministry_id = p_ministry_id and d.church_id = p_church_id and d.is_active and d.for_leader and ap.is_active), '[]'::jsonb),
    'disponiveis', coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name, 'escopo', ap.scope_mode,
                              'editavel', v_master or (ap.scope_mode in ('ministry', 'both') and ap.code <> 'ministry_leader')) order by ap.name)
                          from app.access_profiles ap where ap.is_active and ap.role_group = 'funcao' and ap.kind in ('system', 'church')
                            and (ap.church_id is null or ap.church_id = p_church_id) and ap.code <> 'gc_area'), '[]'::jsonb));
end $f$;
revoke all on function app.v39_ministry_default_profiles_get(uuid, uuid) from public, anon;
grant execute on function app.v39_ministry_default_profiles_get(uuid, uuid) to authenticated;

create function app.v39_ministry_default_profiles_set(p_church_id uuid, p_ministry_id uuid, p_membros text[], p_lideres text[]) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_actor uuid := app.current_user_account_id(); v_master boolean; v_lider boolean; v_ap app.access_profiles; v_lado boolean; v_codes text[];
  v_lig integer := 0; v_desl integer := 0; v_n integer;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id and m.status in ('planned', 'active')) then
    perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  v_master := app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id);
  v_lider := coalesce(private.v39_min_role(p_church_id, p_ministry_id), '') in ('leader', 'admin');
  if not v_master and not v_lider then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  foreach v_lado in array array[false, true] loop
    v_codes := coalesce(case when v_lado then p_lideres else p_membros end, '{}'::text[]);
    -- liga os pedidos
    for v_ap in select ap.* from app.access_profiles ap
                 where ap.code = any (v_codes) and ap.is_active and ap.role_group = 'funcao' and ap.kind in ('system', 'church')
                   and (ap.church_id is null or ap.church_id = p_church_id) and ap.code <> 'gc_area' loop
      if not v_master and not (v_ap.scope_mode in ('ministry', 'both') and v_ap.code <> 'ministry_leader') then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Este perfil vale para a igreja toda: so o master coloca como padrao');
      end if;
      insert into app.ministry_default_profiles (church_id, ministry_id, profile_id, for_leader, is_active, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, p_ministry_id, v_ap.id, v_lado, true, v_actor, v_actor)
      on conflict (ministry_id, profile_id, for_leader) do update set is_active = true, updated_by_user_account_id = v_actor
        where app.ministry_default_profiles.is_active = false;
      if found then v_lig := v_lig + 1; end if;
    end loop;
    -- desliga (sem apagar) os que saíram, só os que quem chamou pode mexer
    update app.ministry_default_profiles d set is_active = false, updated_by_user_account_id = v_actor
      from app.access_profiles ap
     where ap.id = d.profile_id and d.ministry_id = p_ministry_id and d.church_id = p_church_id and d.for_leader = v_lado and d.is_active
       and not (ap.code = any (v_codes))
       and (v_master or (ap.scope_mode in ('ministry', 'both') and ap.code <> 'ministry_leader'));
    get diagnostics v_n = row_count;
    v_desl := v_desl + v_n;
  end loop;
  return app.v39_ministry_default_profiles_get(p_church_id, p_ministry_id) || jsonb_build_object('ligados', v_lig, 'desligados', v_desl);
end $f$;
revoke all on function app.v39_ministry_default_profiles_set(uuid, uuid, text[], text[]) from public, anon;
grant execute on function app.v39_ministry_default_profiles_set(uuid, uuid, text[], text[]) to authenticated;
-- CADMIN1-BODY-END

commit;
