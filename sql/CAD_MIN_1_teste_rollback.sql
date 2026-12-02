-- =====================================================================
-- CAD_MIN_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   T1 Viver Matão: Música, Instituto e Secretaria criados; perfis padrão combinados em cada ministério
--   T2 perfis de Voluntários: 4 para membro (Recepção com o ministério; os de igreja sem); líder soma Líder de ministério
--   T3 lista do cadastro avisa porMinisterio e traz os ministérios novos
--   T4 cadastro grava os ministérios pedidos (ignora ministério de fora; repetir não duplica)
--   T5 quem libera vê os ministérios pedidos com os perfis padrão
--   T6 liberar (v3): perfis sem repetir + equipes (Voluntários e Instituto como voluntário; Kids como coordenador)
--   T7 tela do ministério: master lê e grava os padrões; o que sai fica inativo (não apaga)
--   T8 permissão: quem é só membro não lê nem grava os padrões
--   T9 grants
--   T10 REVERTER: funções saem, lista volta sem porMinisterio, tabelas ficam
-- =====================================================================
begin;
-- APLICAR (identico ao _aplicar, sem begin/commit)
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
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_m_au uuid; v_au uuid := gen_random_uuid(); v_p uuid; v_r uuid;
  v_cpf text; v_disc uuid; v_mail text; v_user text; v_res text := ''; v_s text; v_j jsonb; v_n int;
  v_vol uuid; v_kids uuid; v_inst uuid; v_mus uuid; v_sec uuid; v_perfis jsonb; v_mins jsonb; v_cua uuid;
begin
  create function pg_temp.c1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.c1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; return 'OK'; exception when others then return sqlerrm; end $x$;
  create function pg_temp.c1_cpf() returns text language plpgsql as $x$
    declare d int[] := array[]::int[]; s int; i int; v int;
    begin
      for i in 1..9 loop d := d || (floor(random() * 10))::int; end loop;
      s := 0; for i in 1..9 loop s := s + d[i] * (11 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      s := 0; for i in 1..10 loop s := s + d[i] * (12 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      return array_to_string(d, '');
    end $x$;
  create function pg_temp.c1_min(p_ch uuid, p_nome text) returns uuid language sql as $x$
    select id from app.ministries where church_id = p_ch and lower(name) = lower(p_nome) and status in ('planned', 'active') order by created_at limit 1 $x$;
  create function pg_temp.c1_codes(p_ch uuid, p_min uuid, p_leader boolean) returns text language sql as $x$
    select string_agg(ap.code, ',' order by ap.code) from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
     where d.church_id = p_ch and d.ministry_id = p_min and d.is_active and d.for_leader = p_leader $x$;

  -- as funções de apoio rodam também como 'authenticated' (o Supabase não libera função nova para todos)
  execute 'grant execute on function pg_temp.c1_as(uuid) to authenticated';
  execute 'grant execute on function pg_temp.c1_err(text) to authenticated';
  select ua.auth_user_id into v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  select id into v_disc from app.access_profiles where code = 'disciple' and church_id is null limit 1;
  v_vol := pg_temp.c1_min(v_ch, 'Voluntários'); v_kids := pg_temp.c1_min(v_ch, 'Kids'); v_inst := pg_temp.c1_min(v_ch, 'Instituto');
  v_mus := pg_temp.c1_min(v_ch, 'Música'); v_sec := pg_temp.c1_min(v_ch, 'Secretaria');

  -- T1
  if v_inst is null or v_mus is null or v_sec is null or v_vol is null or v_kids is null then raise exception 'FALHOU T1: ministerios faltando'; end if;
  if pg_temp.c1_codes(v_ch, v_vol, false) is distinct from 'institute_volunteer,life_home_volunteer,reception,volunteer'
     or pg_temp.c1_codes(v_ch, v_mus, false) is distinct from 'musician' or pg_temp.c1_codes(v_ch, v_kids, false) is distinct from 'teacher'
     or pg_temp.c1_codes(v_ch, v_inst, false) is distinct from 'institute_volunteer' or pg_temp.c1_codes(v_ch, v_sec, false) is distinct from 'secretary'
     or pg_temp.c1_codes(v_ch, v_kids, true) is distinct from 'ministry_leader' then
    raise exception 'FALHOU T1: padroes vol=% mus=% kids=% inst=% sec=% lider=%', pg_temp.c1_codes(v_ch, v_vol, false), pg_temp.c1_codes(v_ch, v_mus, false),
      pg_temp.c1_codes(v_ch, v_kids, false), pg_temp.c1_codes(v_ch, v_inst, false), pg_temp.c1_codes(v_ch, v_sec, false), pg_temp.c1_codes(v_ch, v_kids, true);
  end if;
  v_res := v_res || 'T1 ok; ';

  -- T2
  v_j := private.v39_ministry_profiles_for(v_ch, v_vol, false);
  if jsonb_array_length(v_j) <> 4 then raise exception 'FALHOU T2: membro tem % perfis', jsonb_array_length(v_j); end if;
  if not exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'reception' and e->>'ministerioId' = v_vol::text)
     or exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'volunteer' and e->>'ministerioId' is not null) then
    raise exception 'FALHOU T2: escopo errado %', v_j; end if;
  v_j := private.v39_ministry_profiles_for(v_ch, v_vol, true);
  if jsonb_array_length(v_j) <> 5 or not exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'ministry_leader' and e->>'ministerioId' = v_vol::text) then
    raise exception 'FALHOU T2 lider: %', v_j; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3
  v_j := app.edge_signup_profiles(v_ch);
  if (v_j->>'porMinisterio') is distinct from 'true' or not exists (select 1 from jsonb_array_elements(v_j->'listaMinisterios') e where e->>'id' = v_mus::text) then
    raise exception 'FALHOU T3: %', left(v_j::text, 200); end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 (pedido de teste: só nesta transação)
  v_mail := 'teste.cadmin.' || substr(md5(v_au::text), 1, 8) || '@exemplo.invalid';
  v_user := 'teste.cm.' || substr(md5(v_au::text), 1, 6);
  loop v_cpf := pg_temp.c1_cpf(); exit when app.is_valid_cpf(v_cpf) and not exists (select 1 from app.people where cpf = v_cpf); end loop;
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
  values ('00000000-0000-0000-0000-000000000000', v_au, 'authenticated', 'authenticated', v_mail, now(), now(), now(), '{}', '{}');
  insert into app.people (full_name) values ('Teste Cadastro Ministerio') returning id into v_p;
  insert into app.access_requests (church_id, person_id, email, status, requested_username, requested_auth_user_id)
  values (v_ch, v_p, v_mail, 'pending', v_user, v_au) returning id into v_r;
  v_n := private.v39_signup_ministries_apply(v_r, v_ch, jsonb_build_array(
    jsonb_build_object('ministerioId', v_vol, 'lider', false), jsonb_build_object('ministerioId', v_kids, 'lider', true),
    jsonb_build_object('ministerioId', v_inst), jsonb_build_object('ministerioId', gen_random_uuid())));
  if v_n <> 3 then raise exception 'FALHOU T4: gravou %', v_n; end if;
  perform private.v39_signup_ministries_apply(v_r, v_ch, jsonb_build_array(jsonb_build_object('ministerioId', v_vol)));
  if (select count(*) from app.access_request_ministries where request_id = v_r) <> 3
     or not (select as_leader from app.access_request_ministries where request_id = v_r and ministry_id = v_kids) then
    raise exception 'FALHOU T4: duplicou ou perdeu o lider'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_access_request_ministries(v_ch) -> v_r::text;
  execute 'reset role';
  if jsonb_array_length(v_j) <> 3 then raise exception 'FALHOU T5: %', v_j; end if;
  if not exists (select 1 from jsonb_array_elements(v_j) e, jsonb_array_elements(e->'perfis') p where e->>'ministerioId' = v_kids::text and (e->>'lider')::boolean and p->>'code' = 'ministry_leader') then
    raise exception 'FALHOU T5: Kids sem lider %', v_j; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 (perfis como a tela manda: todos os padrões, com repetição de Voluntário Instituto)
  select coalesce(jsonb_agg(jsonb_build_object('codigo', p->>'code', 'ministerioId', p->>'ministerioId')), '[]'::jsonb) into v_perfis
    from jsonb_array_elements(v_j) e, jsonb_array_elements(e->'perfis') p;
  select jsonb_agg(jsonb_build_object('ministerioId', e->>'ministerioId', 'lider', (e->>'lider')::boolean)) into v_mins from jsonb_array_elements(v_j) e;
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v3(%L::uuid, %L::uuid, %L, %L::uuid, null, %L, %L, %L::jsonb, %L::jsonb)',
           v_r, v_p, v_cpf, v_disc, 'member', 'teste CAD_MIN_1', v_perfis, v_mins));
  execute 'reset role';
  if v_s <> 'OK' then raise exception 'FALHOU T6 liberar: %', v_s; end if;
  select created_church_user_access_id into v_cua from app.access_requests where id = v_r;
  select string_agg(ap.code || coalesce('@' || case upa.ministry_id when v_vol then 'vol' when v_kids then 'kids' when v_inst then 'inst' else 'x' end, ''), ',' order by ap.code) into v_s
    from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where upa.church_user_access_id = v_cua and not upa.is_primary and upa.valid_until is null;
  if v_s is distinct from 'institute_volunteer,life_home_volunteer,ministry_leader@kids,reception@vol,teacher@kids,volunteer' then
    raise exception 'FALHOU T6 perfis: %', v_s; end if;
  select string_agg(case ministry_id when v_vol then 'vol' when v_kids then 'kids' when v_inst then 'inst' else 'x' end || ':' || membership_type, ',' order by 1) into v_s
    from app.ministry_memberships where person_id = v_p and status = 'active';
  if v_s is distinct from 'inst:volunteer,kids:coordinator,vol:volunteer' then raise exception 'FALHOU T6 equipes: %', v_s; end if;
  v_res := v_res || 'T6 ok; ';

  -- T7
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_ministry_default_profiles_get(v_ch, v_vol);
  if jsonb_array_length(v_j->'membros') <> 4 or not (v_j->>'master')::boolean then raise exception 'FALHOU T7 get: %', left(v_j::text, 200); end if;
  v_j := app.v39_ministry_default_profiles_set(v_ch, v_vol, array['volunteer', 'reception', 'institute_volunteer', 'media'], array['ministry_leader']);
  execute 'reset role';
  if pg_temp.c1_codes(v_ch, v_vol, false) is distinct from 'institute_volunteer,media,reception,volunteer' then
    raise exception 'FALHOU T7 set: %', pg_temp.c1_codes(v_ch, v_vol, false); end if;
  if not exists (select 1 from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
                  where d.ministry_id = v_vol and ap.code = 'life_home_volunteer' and not d.is_active) then raise exception 'FALHOU T7: apagou em vez de inativar'; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8 (a pessoa liberada é só voluntária em Voluntários)
  perform pg_temp.c1_as(v_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_ministry_default_profiles_get(%L::uuid, %L::uuid)', v_ch, v_vol));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T8 get: %', v_s; end if;
  v_s := pg_temp.c1_err(format('app.v39_ministry_default_profiles_set(%L::uuid, %L::uuid, array[%L], array[]::text[])', v_ch, v_vol, 'secretary'));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T8 set: %', v_s; end if;
  execute 'reset role';
  v_res := v_res || 'T8 ok; ';

  -- T9
  if has_function_privilege('authenticated', 'app.edge_create_access_request_with_consent_v4(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_create_access_request_with_consent_v4(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb)', 'execute')
     or has_function_privilege('anon', 'app.v39_access_approve_v3(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_access_approve_v3(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_signup_ministries_apply(uuid,uuid,jsonb)', 'execute')
     or has_table_privilege('authenticated', 'app.ministry_default_profiles', 'select')
     or not has_function_privilege('authenticated', 'app.v39_ministry_default_profiles_set(uuid,uuid,text[],text[])', 'execute') then
    raise exception 'FALHOU T9 grants'; end if;
  v_res := v_res || 'T9 ok; ';

  -- T10 REVERTER (identico ao _reverter, sem begin/commit)
  execute 'drop function if exists app.v39_ministry_default_profiles_set(uuid, uuid, text[], text[])';
  execute 'drop function if exists app.v39_ministry_default_profiles_get(uuid, uuid)';
  execute 'drop function if exists app.v39_access_approve_v3(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb)';
  execute 'drop function if exists app.v39_access_request_ministries(uuid)';
  execute 'drop function if exists app.edge_create_access_request_with_consent_v4(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb)';
  execute 'drop function if exists private.v39_signup_ministries_apply(uuid, uuid, jsonb)';
  execute 'drop function if exists private.v39_ministry_profiles_for(uuid, uuid, boolean)';
  execute $rv$create or replace function app.edge_signup_profiles(p_church_id uuid) returns jsonb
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
      from app.ministries m where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb))
$f$$rv$;
  if to_regprocedure('app.v39_access_approve_v3(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb)') is not null
     or (app.edge_signup_profiles(v_ch) ? 'porMinisterio') or to_regclass('app.ministry_default_profiles') is null then
    raise exception 'FALHOU T10 reverter'; end if;
  v_res := v_res || 'T10 ok';

  raise exception 'TESTE CAD_MIN_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
commit;
