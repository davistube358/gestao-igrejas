-- =====================================================================
-- PERFIS_2 · Nível + Perfil + Escopo (ministério) · APLICAR
-- 29/11/2026 · decisões do Diogo (chat): "o perfil pode ser associado ao ministério e não criar um perfil específico para o
-- ministério… um músico acessa como músico e recebe o perfil Músico associado ao ministério"; nível Voluntário é o primeiro
-- nível da igreja; perfis pré-cadastrados; cadastro pede nível + perfis + ministério; master e líder do ministério dão perfis.
-- VALIDACAO: PERFIS_2_nivel_perfil_escopo_teste_rollback.sql (equivalência antes x depois por usuário).
--
-- O que faz:
--  1. Níveis (role_group jornada, level_order): Voluntário (novo, volunteer_level) → Discípulo → Líder → Supervisor → Pastor.
--     Perfis (role_group funcao) deixam de poder ser perfil principal (primary_allowed = false).
--  2. access_profiles.scope_mode: church (igreja toda) · ministry (precisa de ministério) · both (igreja ou ministério) · gc (pelo vínculo).
--     "GC e Lar de Vida" passa a se chamar "Líder de GC" (scope gc).
--  3. Perfis novos pré-cadastrados (sem permissões; o acesso vem da equipe do ministério): Líder de ministério, Músico, Professor
--     (escopo ministério) e Recepção, Mídia, Intercessão (igreja ou ministério).
--  4. user_profile_assignments.ministry_id (escopo). Dar um perfil com ministério coloca a pessoa na equipe do ministério
--     (Líder de ministério = coordenador); tirar o último perfil daquele ministério encerra a participação na equipe (nada é apagado).
--  5. Migração: quem tem um perfil (Profissional de saúde, Voluntário…) como principal passa a ter o nível Voluntário como principal
--     e o perfil somado. As permissões e as checagens por nome continuam iguais.
--  6. As "visões" por ministério do PERFIS_1 sem permissão são inativadas (hoje: Kids e Voluntários, vazias).
--  7. Cadastro: edge_signup_profiles devolve niveis, perfis e ministérios; edge_create_access_request_with_consent_v3 grava os perfis
--     pedidos (app.access_request_profiles). Aprovação: v39_access_approve_v2 (nível + perfis com ministério).
--     Tela Perfis do master: v39_profiles_admin devolve grupo (nível/perfil), escopo e ordem.
--     Equipe do ministério (líder): v39_ministry_team_profiles (perfis de cada pessoa naquele ministério; só leitura).
--  8. RPCs: v39_user_profile_set (master: qualquer perfil; líder do ministério: perfis do ministério dele, menos Líder de ministério),
--     v39_access_request_profiles, v39_profile_custom_save (master cria perfil da igreja). v39_user_function_set continua
--     (perfis sem ministério). v39_functions_of e v39_user_functions devolvem o ministério de cada perfil.
-- Não altera has_permission, v39_fin_has, has_active_profile_in_church nem as permissões dos perfis existentes.
-- Reverter: PERFIS_2_nivel_perfil_escopo_reverter.sql
-- =====================================================================
begin;

-- PERFIS2-BODY-BEGIN
do $g$
begin
  if to_regprocedure('app.v39_user_function_set(uuid,uuid,text,boolean,text)') is null then
    raise exception 'PERFIS_2 ABORTADO: JORNADA_1 nao aplicado. Nada foi alterado.';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'user_profile_assignments' and column_name = 'ministry_id') then
    raise exception 'PERFIS_2 ABORTADO: ja aplicado (user_profile_assignments.ministry_id existe). Nada foi alterado.';
  end if;
end $g$;

-- 1/2. colunas de nível e escopo
alter table app.access_profiles add column if not exists level_order smallint;
alter table app.access_profiles add column if not exists scope_mode text not null default 'church';
alter table app.access_profiles drop constraint if exists access_profiles_scope_mode_check;
alter table app.access_profiles add constraint access_profiles_scope_mode_check check (scope_mode in ('church', 'ministry', 'both', 'gc'));
-- perfil criado pela igreja (kind 'church'): da igreja, sem ministério no nome
alter table app.access_profiles drop constraint access_profiles_kind_check;
alter table app.access_profiles add constraint access_profiles_kind_check check (
     ((kind = 'system') and (church_id is null) and (ministry_id is null) and (ministry_function_id is null))
  or ((kind = 'ministry') and (church_id is not null) and (ministry_id is not null) and (ministry_function_id is null))
  or ((kind = 'function') and (church_id is not null) and (ministry_id is not null) and (ministry_function_id is not null))
  or ((kind = 'church') and (church_id is not null) and (ministry_id is null) and (ministry_function_id is null)));

alter table app.user_profile_assignments add column ministry_id uuid references app.ministries(id) on update restrict on delete restrict;
-- o mesmo perfil pode valer em dois ministérios a partir do mesmo instante
alter table app.user_profile_assignments drop constraint user_profile_assignments_unique;
create unique index user_profile_assignments_unique_scope on app.user_profile_assignments
  (church_user_access_id, profile_id, coalesce(ministry_id, '00000000-0000-0000-0000-000000000000'::uuid), valid_from);
create index user_profile_assignments_ministry_idx on app.user_profile_assignments (ministry_id) where ministry_id is not null;

-- nível Voluntário (primeiro nível)
insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, kind, role_group, primary_allowed, level_order, scope_mode)
values ('volunteer_level', 'Voluntário', 'Nível (PERFIS_2): primeiro nível da igreja. Sozinho não libera módulos; os acessos vêm dos perfis.',
        'assigned', true, true, 'system', 'jornada', true, 1, 'church')
on conflict (code) do nothing;
update app.access_profiles set level_order = case code when 'volunteer_level' then 1 when 'disciple' then 2 when 'leader' then 3
                                                         when 'supervisor' then 4 when 'pastor' then 5 end
 where code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor');
update app.access_profiles set primary_allowed = false where role_group = 'funcao' and primary_allowed;
update app.access_profiles set name = 'Líder de GC', scope_mode = 'gc',
       description = 'Perfil (PERFIS_2): liderança do GC e do Lar de Vida, sempre no GC da pessoa (alcance pelo vínculo). Automático para quem lidera ou supervisiona GC.',
       updated_at = now()
 where code = 'gc_area';

-- 3. perfis pré-cadastrados (sem permissões: o acesso vem da equipe do ministério)
insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, kind, role_group, primary_allowed, scope_mode) values
  ('ministry_leader', 'Líder de ministério', 'Perfil (PERFIS_2) com escopo de ministério: coordena a equipe do ministério escolhido.', 'assigned', true, true, 'system', 'funcao', false, 'ministry'),
  ('musician',        'Músico',              'Perfil (PERFIS_2) com escopo de ministério (ex.: Louvor).', 'assigned', true, true, 'system', 'funcao', false, 'ministry'),
  ('teacher',         'Professor',           'Perfil (PERFIS_2) com escopo de ministério (ex.: Kids).', 'assigned', true, true, 'system', 'funcao', false, 'ministry'),
  ('reception',       'Recepção',            'Perfil (PERFIS_2): igreja toda ou um ministério.', 'assigned', true, true, 'system', 'funcao', false, 'both'),
  ('media',           'Mídia',               'Perfil (PERFIS_2): igreja toda ou um ministério.', 'assigned', true, true, 'system', 'funcao', false, 'both'),
  ('intercession',    'Intercessão',         'Perfil (PERFIS_2): igreja toda ou um ministério.', 'assigned', true, true, 'system', 'funcao', false, 'both')
on conflict (code) do nothing;

-- 6. visões por ministério do PERFIS_1 sem nenhuma permissão: inativadas (substituídas por perfil + ministério)
update app.access_profiles ap set is_active = false, updated_at = now(),
       description = coalesce(description, '') || ' [PERFIS_2: inativada; use perfil + ministério]'
 where ap.kind in ('ministry', 'function') and ap.is_active
   and not exists (select 1 from app.profile_permissions pp where pp.profile_id = ap.id and coalesce(pp.effect, 'allow') = 'allow');
update app.access_profile_signup s set show_in_signup = false, updated_at = now()
  from app.access_profiles ap where ap.id = s.profile_id and ap.kind in ('ministry', 'function') and not ap.is_active and s.show_in_signup;

-- cadastro: nível Voluntário e perfis novos aparecem em todas as igrejas que já têm a lista do cadastro
insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, help_text, sort_order, asks_gc)
select c.church_id, ap.id, true, null, null,
       case ap.code when 'volunteer_level' then 0 else 50 end, false
  from (select distinct church_id from app.access_profile_signup) c
  cross join app.access_profiles ap
 where ap.code in ('volunteer_level', 'ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession')
on conflict (church_id, profile_id) do nothing;

-- 7. perfis pedidos no cadastro
create table app.access_request_profiles (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references app.access_requests(id) on update restrict on delete restrict,
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  profile_id uuid not null references app.access_profiles(id) on update restrict on delete restrict,
  ministry_id uuid references app.ministries(id) on update restrict on delete restrict,
  created_at timestamptz not null default now()
);
create unique index access_request_profiles_unique on app.access_request_profiles
  (request_id, profile_id, coalesce(ministry_id, '00000000-0000-0000-0000-000000000000'::uuid));
alter table app.access_request_profiles enable row level security;
revoke all on table app.access_request_profiles from public, anon, authenticated;

-- regra de escopo de um perfil (erro de domínio quando não serve)
create or replace function private.v39_profile_scope_check(p_church_id uuid, p_profile app.access_profiles, p_ministry_id uuid)
returns void language plpgsql stable security definer set search_path = pg_catalog, app as $f$
begin
  if p_profile.id is null or not p_profile.is_active or p_profile.role_group <> 'funcao' or p_profile.kind not in ('system', 'church')
     or (p_profile.church_id is not null and p_profile.church_id <> p_church_id) then
    perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Perfil indisponivel');
  end if;
  if p_profile.scope_mode = 'ministry' and p_ministry_id is null then
    perform app.raise_domain_error('MINISTRY_REQUIRED', 'Escolha o ministerio deste perfil');
  end if;
  if p_profile.scope_mode in ('church', 'gc') and p_ministry_id is not null then
    perform app.raise_domain_error('MINISTRY_NOT_ALLOWED', 'Este perfil vale para a igreja toda, sem ministerio');
  end if;
  if p_ministry_id is not null and not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id and m.status in ('planned', 'active')) then
    perform app.raise_domain_error('MIN_INACTIVE', 'Ministerio indisponivel nesta igreja');
  end if;
end $f$;

-- dar um perfil (com ou sem ministério) a um acesso; com ministério, a pessoa entra na equipe
create or replace function private.v39_profile_assign(p_cua uuid, p_profile_id uuid, p_ministry_id uuid, p_actor uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_cua app.church_user_access; v_ap app.access_profiles; v_person uuid; v_id uuid; mm app.ministry_memberships; v_tipo text; v_prev text;
begin
  select * into v_cua from app.church_user_access where id = p_cua;
  select * into v_ap from app.access_profiles where id = p_profile_id;
  perform private.v39_profile_scope_check(v_cua.church_id, v_ap, p_ministry_id);
  if exists (select 1 from app.user_profile_assignments where church_user_access_id = p_cua and profile_id = p_profile_id
              and ministry_id is not distinct from p_ministry_id and (valid_until is null or valid_until > now())) then
    perform app.raise_domain_error('FUNCTION_UNCHANGED', 'A pessoa ja tem este perfil');
  end if;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason, ministry_id)
  values (p_cua, p_profile_id, false, now(), p_actor, btrim(p_reason), p_ministry_id) returning id into v_id;
  if p_ministry_id is not null then
    select ua.person_id into v_person from app.user_accounts ua where ua.id = v_cua.user_account_id;
    v_tipo := case when v_ap.code = 'ministry_leader' then 'coordinator' else 'volunteer' end;
    select * into mm from app.ministry_memberships where ministry_id = p_ministry_id and person_id = v_person and status in ('requested', 'active', 'paused') for update;
    if mm.id is null then
      insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, requested_by_user_account_id, approved_at,
                                            approved_by_user_account_id, notes, created_by_user_account_id, updated_by_user_account_id)
      values (v_cua.church_id, p_ministry_id, v_person, v_tipo, 'active', p_actor, now(), p_actor, 'Entrou pelo perfil ' || v_ap.name, p_actor, p_actor)
      returning * into mm;
      perform private.v39_min_hist(v_cua.church_id, 'membership', mm.id, 'created', null, 'active', 'Perfil ' || v_ap.name,
                                   jsonb_build_object('ministry_id', p_ministry_id, 'person_id', v_person, 'type', v_tipo, 'profile', v_ap.code, 'origem', 'PERFIS_2'));
    else
      v_prev := mm.status;
      update app.ministry_memberships set status = 'active', approved_at = coalesce(approved_at, now()), approved_by_user_account_id = coalesce(approved_by_user_account_id, p_actor),
             paused_at = null, pause_reason = null,
             membership_type = case when v_tipo = 'coordinator' and membership_type not in ('leader', 'assistant') then 'coordinator' else membership_type end,
             updated_by_user_account_id = p_actor
       where id = mm.id returning * into mm;
      perform private.v39_min_hist(v_cua.church_id, 'membership', mm.id, 'updated', v_prev, mm.status, 'Perfil ' || v_ap.name,
                                   jsonb_build_object('ministry_id', p_ministry_id, 'person_id', v_person, 'type', mm.membership_type, 'profile', v_ap.code, 'origem', 'PERFIS_2'));
    end if;
  end if;
  return v_id;
end $f$;

-- tirar um perfil (encerra a atribuição); sem outro perfil naquele ministério, encerra a participação na equipe
create or replace function private.v39_profile_unassign(p_cua uuid, p_profile_id uuid, p_ministry_id uuid, p_actor uuid, p_reason text)
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_cua app.church_user_access; v_ap app.access_profiles; v_n integer; v_person uuid; mm app.ministry_memberships;
begin
  select * into v_cua from app.church_user_access where id = p_cua;
  select * into v_ap from app.access_profiles where id = p_profile_id;
  update app.user_profile_assignments set valid_until = greatest(valid_from, now())
   where church_user_access_id = p_cua and profile_id = p_profile_id and not is_primary
     and ministry_id is not distinct from p_ministry_id and (valid_until is null or valid_until > now());
  get diagnostics v_n = row_count;
  if v_n = 0 then perform app.raise_domain_error('FUNCTION_UNCHANGED', 'A pessoa nao tem este perfil atribuido'); end if;
  if p_ministry_id is not null then
    select ua.person_id into v_person from app.user_accounts ua where ua.id = v_cua.user_account_id;
    select * into mm from app.ministry_memberships where ministry_id = p_ministry_id and person_id = v_person and status in ('active', 'paused') for update;
    if mm.id is not null then
      if not exists (select 1 from app.user_profile_assignments where church_user_access_id = p_cua and ministry_id = p_ministry_id
                      and (valid_until is null or valid_until > now())) then
        update app.ministry_memberships set status = 'ended', ended_at = now(), end_reason = 'Perfil retirado: ' || btrim(p_reason), updated_by_user_account_id = p_actor
         where id = mm.id;
        perform private.v39_min_hist(v_cua.church_id, 'membership', mm.id, 'ended', mm.status, 'ended', 'Perfil ' || v_ap.name || ' retirado',
                                     jsonb_build_object('ministry_id', p_ministry_id, 'person_id', v_person, 'profile', v_ap.code, 'origem', 'PERFIS_2'));
      elsif v_ap.code = 'ministry_leader' and mm.membership_type = 'coordinator' then
        update app.ministry_memberships set membership_type = 'volunteer', updated_by_user_account_id = p_actor where id = mm.id;
        perform private.v39_min_hist(v_cua.church_id, 'membership', mm.id, 'updated', mm.status, mm.status, 'Liderança do ministério retirada',
                                     jsonb_build_object('ministry_id', p_ministry_id, 'person_id', v_person, 'type', 'volunteer', 'profile', v_ap.code, 'origem', 'PERFIS_2'));
      end if;
    end if;
  end if;
  return v_n;
end $f$;

-- funções/perfis de um acesso (manuais com ministério + automáticas)
create or replace function private.v39_functions_of(p_church_id uuid, p_cua uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ac as (select cua.id, ua.person_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
               where cua.id = p_cua and cua.church_id = p_church_id),
  prim as (select ap.code, ap.name, ap.role_group, ap.level_order from ac join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id
            where upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())
            order by upa.valid_from desc limit 1),
  man as (select ap.code, ap.name, ap.scope_mode, upa.valid_from, upa.assignment_reason, upa.ministry_id, m.name ministry_name
            from ac join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
            join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
            left join app.ministries m on m.id = upa.ministry_id
           where not upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())),
  eqp as (select ap.code, ap.name from ac cross join lateral private.v39_min_profile_ids(p_church_id, ac.person_id) x join app.access_profiles ap on ap.id = x.profile_id),
  gca as (select coalesce((select private.v39_gc_area_auto(p_church_id, ac.person_id) from ac), false) v)
  select jsonb_build_object(
    'jornada', (select code from prim), 'jornadaNome', (select name from prim), 'jornadaGrupo', (select role_group from prim),
    'nivelOrdem', (select level_order from prim),
    'manuais', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'escopo', scope_mode, 'desde', valid_from, 'motivo', assignment_reason,
                                                             'ministerioId', ministry_id, 'ministerioNome', ministry_name) order by name, ministry_name) from man), '[]'::jsonb),
    'equipe', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name) order by name) from eqp), '[]'::jsonb),
    'gcAuto', (select v from gca),
    'gcArea', (select v from gca) or exists (select 1 from man where code = 'gc_area'),
    'funcoes', coalesce((select jsonb_agg(distinct c) from (select code c from man union select code from eqp
                           union select 'gc_area' where (select v from gca)) z), '[]'::jsonb))
$f$;

-- tela do master: perfis de uma pessoa + perfis disponíveis + ministérios
create or replace function app.v39_user_functions(p_church_id uuid, p_user_account_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_cua uuid;
begin
  if app.current_user_account_id() is null or not app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  v_cua := app.v39_cua_ativo(p_church_id, p_user_account_id);
  if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'Usuario sem acesso a esta igreja'); end if;
  return jsonb_build_object('ok', true) || private.v39_functions_of(p_church_id, v_cua) || jsonb_build_object(
    'disponiveis', coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name, 'descricao', ap.description, 'escopo', ap.scope_mode,
                                    'permissoes', (select count(*) from app.profile_permissions pp where pp.profile_id = ap.id and pp.effect = 'allow'))
                                    order by (ap.code = 'gc_area') desc, ap.name)
                               from app.access_profiles ap
                              where ap.is_active and ap.role_group = 'funcao' and ap.kind in ('system', 'church')
                                and (ap.church_id is null or ap.church_id = p_church_id)), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name) order by m.name)
                               from app.ministries m where m.church_id = p_church_id and m.status in ('planned', 'active')), '[]'::jsonb));
end $f$;

-- dar ou tirar um perfil (com ministério quando o perfil pede). Master: qualquer perfil. Líder do ministério: perfis daquele
-- ministério (escopo ministry/both), menos Líder de ministério. Ninguém mexe em si. Motivo obrigatório; nada é apagado.
create or replace function app.v39_user_profile_set(p_church_id uuid, p_user_account_id uuid, p_profile_code text, p_ministry_id uuid, p_ligar boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_cua uuid; v_ap app.access_profiles; v_master boolean; v_lider boolean := false;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if nullif(btrim(p_reason), '') is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if p_ligar is null then perform app.raise_domain_error('CONFIG_INVALIDA', 'Informe ligar ou desligar'); end if;
  v_master := app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id);
  select * into v_ap from app.access_profiles where code = p_profile_code and is_active and (church_id is null or church_id = p_church_id);
  if not v_master then
    v_lider := p_ministry_id is not null and coalesce(private.v39_min_role(p_church_id, p_ministry_id), '') in ('leader', 'admin')
               and v_ap.id is not null and v_ap.scope_mode in ('ministry', 'both') and v_ap.code <> 'ministry_leader';
    if not v_lider then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  end if;
  if p_user_account_id = v_actor then perform app.raise_domain_error('SELF_ACTION_FORBIDDEN', 'Voce nao pode alterar os proprios perfis'); end if;
  select cua.id into v_cua from app.church_user_access cua
   where cua.user_account_id = p_user_account_id and cua.church_id = p_church_id
     and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
   for update;
  if v_cua is null then perform app.raise_domain_error('USER_ACCESS_NOT_FOUND', 'Acesso nao encontrado nesta igreja'); end if;
  if v_ap.id is null or v_ap.role_group <> 'funcao' then
    perform app.raise_domain_error('FUNCTION_NOT_AVAILABLE', 'Perfil indisponivel (o nivel se troca no perfil principal)');
  end if;
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
              where upa.church_user_access_id = v_cua and ap.code in ('master', 'pastor')
                and (upa.valid_until is null or upa.valid_until > now()))
     and not private.v32_has_master_profile(v_actor, p_church_id) then
    perform app.raise_domain_error('MASTER_ONLY', 'Somente o master altera os perfis de master ou pastor');
  end if;
  if p_ligar then perform private.v39_profile_assign(v_cua, v_ap.id, p_ministry_id, v_actor, p_reason);
  else perform private.v39_profile_unassign(v_cua, v_ap.id, p_ministry_id, v_actor, p_reason);
  end if;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  values (case when p_ligar then 'profile_assigned' else 'profile_removed' end, p_church_id, v_cua, p_user_account_id, v_actor, btrim(p_reason),
          jsonb_build_object('profile', v_ap.code, 'secundario', true, 'ministry_id', p_ministry_id, 'por', case when v_master then 'master' else 'lider_ministerio' end, 'origem', 'PERFIS_2'));
  perform private.v39_audit_log(p_church_id, 'authorization', case when p_ligar then 'user_function_added' else 'user_function_removed' end,
                                'app', 'user_profile_assignments', v_cua::text, null, 'standard', 'success', btrim(p_reason),
                                jsonb_build_object('user_account_id', p_user_account_id, 'profile', v_ap.code, 'ministry_id', p_ministry_id));
  return jsonb_build_object('ok', true) || private.v39_functions_of(p_church_id, v_cua);
end $f$;

-- JORNADA_1: continua funcionando (perfil sem ministério)
create or replace function app.v39_user_function_set(p_church_id uuid, p_user_account_id uuid, p_profile_code text, p_ligar boolean, p_reason text)
returns jsonb language sql security definer set search_path = pg_catalog, app, private as $f$
  select app.v39_user_profile_set(p_church_id, p_user_account_id, p_profile_code, null::uuid, p_ligar, p_reason);
$f$;

-- tela da equipe do ministério (líder): perfis de cada pessoa da equipe naquele ministério + perfis que quem vê pode dar.
-- Líder/auxiliar/coordenador do ministério (v39_min_role leader) ou quem gere ministérios (admin) ou o master. Só leitura.
create or replace function app.v39_ministry_team_profiles(p_church_id uuid, p_ministry_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_master boolean;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if not exists (select 1 from app.ministries m where m.id = p_ministry_id and m.church_id = p_church_id) then
    perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado');
  end if;
  v_master := app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id);
  if not v_master and coalesce(private.v39_min_role(p_church_id, p_ministry_id), '') not in ('leader', 'admin') then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return jsonb_build_object(
    'disponiveis', coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name, 'escopo', ap.scope_mode) order by ap.name)
                               from app.access_profiles ap
                              where ap.is_active and ap.role_group = 'funcao' and ap.kind in ('system', 'church')
                                and (ap.church_id is null or ap.church_id = p_church_id)
                                and ap.scope_mode in ('ministry', 'both') and (v_master or ap.code <> 'ministry_leader')), '[]'::jsonb),
    'pessoas', coalesce((select jsonb_object_agg(x.person_id, jsonb_build_object('contaId', x.ua_id, 'eu', x.ua_id = v_actor, 'perfis', x.perfis))
      from (select distinct on (e.person_id) e.person_id, ua.id ua_id,
                   coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name) order by ap.name)
                               from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                              where upa.church_user_access_id = cua.id and upa.ministry_id = p_ministry_id and not upa.is_primary
                                and (upa.valid_until is null or upa.valid_until > now())), '[]'::jsonb) perfis
              from (select mm.person_id from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.status in ('active', 'paused')
                    union select m.leader_person_id from app.ministries m where m.id = p_ministry_id and m.leader_person_id is not null
                    union select m.assistant_person_id from app.ministries m where m.id = p_ministry_id and m.assistant_person_id is not null) e
              join app.user_accounts ua on ua.person_id = e.person_id and ua.status = 'active'
              join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
                   and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
             order by e.person_id, (cua.status = 'active') desc, ua.created_at desc) x), '{}'::jsonb));
end $f$;

-- master cria/edita perfil da igreja (sem permissões no início)
create or replace function app.v39_profile_custom_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_nome text := nullif(btrim(p->>'nome'), ''); v_escopo text := coalesce(nullif(p->>'escopo', ''), 'church');
  v_code text := nullif(btrim(p->>'codigo'), ''); v_ap app.access_profiles;
begin
  if v_actor is null or not app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if v_nome is null or length(v_nome) < 2 then perform app.raise_domain_error('PROFILE_NAME_REQUIRED', 'Informe o nome do perfil'); end if;
  if v_escopo not in ('church', 'ministry', 'both') then perform app.raise_domain_error('CONFIG_INVALIDA', 'Escopo invalido'); end if;
  if v_code is null then
    if exists (select 1 from app.access_profiles where lower(name) = lower(v_nome) and is_active and (church_id is null or church_id = p_church_id)) then
      perform app.raise_domain_error('PROFILE_CONFLICT', 'Ja existe um perfil com este nome');
    end if;
    insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, kind, role_group, primary_allowed, scope_mode, church_id, created_by)
    values ('p_' || substr(md5(gen_random_uuid()::text), 1, 12), v_nome, nullif(btrim(p->>'descricao'), ''), 'assigned', false, true, 'church', 'funcao', false, v_escopo, p_church_id, v_actor)
    returning * into v_ap;
  else
    update app.access_profiles set name = v_nome, description = nullif(btrim(p->>'descricao'), ''), scope_mode = v_escopo, updated_at = now(), updated_by = v_actor
     where code = v_code and church_id = p_church_id and kind = 'church' returning * into v_ap;
    if v_ap.id is null then perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Perfil indisponivel'); end if;
  end if;
  perform private.v39_audit_log(p_church_id, 'authorization', 'profile_saved', 'app', 'access_profiles', v_ap.id::text, null, 'standard', 'success', null,
                                jsonb_build_object('code', v_ap.code, 'name', v_ap.name, 'escopo', v_ap.scope_mode));
  return jsonb_build_object('ok', true, 'codigo', v_ap.code, 'nome', v_ap.name, 'escopo', v_ap.scope_mode);
end $f$;

-- lista do perfil principal (aprovação e troca): só os níveis
create or replace function app.v39_list_access_profiles()
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.j->>'id', 'code', x.j->>'code',
           'name', coalesce(x.j->>'name', x.j->>'display_name', x.j->>'code'),
           'grupo', x.j->>'role_group', 'ordem', x.j->>'level_order')
         order by coalesce((x.j->>'level_order')::int, 99), coalesce(x.j->>'name', x.j->>'code')), '[]'::jsonb)
  from (select to_jsonb(ap) j from app.access_profiles ap) x
  where app.current_user_account_id() is not null
    and coalesce(x.j->>'is_active', 'true') <> 'false'
    and coalesce(x.j->>'kind', 'system') = 'system'
    and coalesce(x.j->>'primary_allowed', 'true') <> 'false';
$f$;

-- tela Perfis do master: devolve também grupo (nível ou perfil), escopo e ordem; conta pessoas dos perfis da igreja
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
               'grupo', ap.role_group, 'escopo', ap.scope_mode, 'nivelOrdem', ap.level_order,
               'pessoas', case when ap.kind in ('system', 'church') then
                            (select count(distinct upa.church_user_access_id) from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
                              where upa.profile_id = ap.id and cua.church_id = p_church_id and cua.status = 'active'
                                and (upa.valid_until is null or upa.valid_until > now()))
                          else private.v39_min_profile_people(ap.id) end,
               'cadastro', case when s.id is null then null else jsonb_build_object(
                             'mostrar', s.show_in_signup, 'rotulo', s.label, 'explicacao', s.help_text, 'ordem', s.sort_order,
                             'pedeGc', s.asks_gc, 'codigoCadastro', coalesce(s.legacy_code, ap.code)) end)
             order by (ap.role_group = 'jornada') desc, ap.level_order nulls last, (ap.kind = 'system') desc, coalesce(s.sort_order, 999), ap.name)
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

-- cadastro: níveis, perfis e ministérios (principais = como antes, para o app antigo)
create or replace function app.edge_signup_profiles(p_church_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app as $f$
  select jsonb_build_object(
    'principais', coalesce((select jsonb_agg(jsonb_build_object('codigo', coalesce(s.legacy_code, ap.code), 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc)
                                             order by s.sort_order, coalesce(s.label, ap.name))
                             from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
                            where s.church_id = p_church_id and s.show_in_signup and ap.kind = 'system' and ap.is_active and ap.code <> 'master'
                              and ap.code <> 'volunteer_level' and ap.scope_mode in ('church', 'gc')), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text) order by s.sort_order, coalesce(s.label, ap.name))
                              from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id join app.ministries m on m.id = ap.ministry_id and m.status = 'active'
                             where s.church_id = p_church_id and s.show_in_signup and ap.kind not in ('system', 'church') and ap.is_active and ap.church_id = p_church_id), '[]'::jsonb),
    'niveis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc)
                                         order by ap.level_order, s.sort_order)
                         from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
                        where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'jornada' and ap.is_active), '[]'::jsonb),
    'perfis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'escopo', ap.scope_mode, 'pedeGc', s.asks_gc)
                                         order by s.sort_order, coalesce(s.label, ap.name))
                         from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
                        where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'funcao' and ap.is_active
                          and ap.kind in ('system', 'church') and ap.code <> 'gc_area' and (ap.church_id is null or ap.church_id = p_church_id)), '[]'::jsonb),
    'listaMinisterios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name) order by m.name)
                                   from app.ministries m where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb))
$f$;

-- grava os perfis pedidos (valida contra a lista do cadastro da igreja); devolve quantos gravou
create or replace function private.v39_signup_profiles_apply(p_request_id uuid, p_church_id uuid, p_perfis jsonb)
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_item jsonb; v_ap app.access_profiles; v_min uuid; v_n integer := 0;
begin
  if p_perfis is null or jsonb_typeof(p_perfis) <> 'array' then return 0; end if;
  for v_item in select value from jsonb_array_elements(p_perfis) limit 20 loop
    select ap.* into v_ap from app.access_profiles ap
      join app.access_profile_signup s on s.profile_id = ap.id and s.church_id = p_church_id and s.show_in_signup
     where ap.code = lower(btrim(v_item->>'codigo')) and ap.is_active and ap.role_group = 'funcao' and ap.kind in ('system', 'church')
       and (ap.church_id is null or ap.church_id = p_church_id);
    continue when v_ap.id is null;
    v_min := case when (v_item->>'ministerioId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (v_item->>'ministerioId')::uuid end;
    if v_ap.scope_mode in ('church', 'gc') then v_min := null; end if;
    if v_min is not null and not exists (select 1 from app.ministries m where m.id = v_min and m.church_id = p_church_id and m.status = 'active') then v_min := null; end if;
    continue when v_ap.scope_mode = 'ministry' and v_min is null;
    insert into app.access_request_profiles (request_id, church_id, profile_id, ministry_id) values (p_request_id, p_church_id, v_ap.id, v_min)
    on conflict do nothing;
    if found then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end $f$;

create or replace function app.edge_create_access_request_with_consent_v3(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid, p_full_name text,
  p_term_version text, p_whatsapp text, p_preferred_name text, p_requested_profile_code text, p_requested_gc_id uuid, p_notes text, p_fingerprint text, p_perfis jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v jsonb;
begin
  v := app.edge_create_access_request_with_consent(p_auth_user_id, p_username, p_email, p_church_id, p_full_name, p_term_version, p_whatsapp, p_preferred_name,
                                                    p_requested_profile_code, p_requested_gc_id, p_notes, p_fingerprint);
  return v || jsonb_build_object('perfis', private.v39_signup_profiles_apply((v ->> 'request_id')::uuid, p_church_id, p_perfis));
end $f$;

-- perfis pedidos (tela de liberação)
create or replace function app.v39_access_request_profiles(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  if app.current_user_account_id() is null or not app.has_permission('access.request.view', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((select jsonb_object_agg(x.request_id, x.itens) from (
    select r.request_id, jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name, 'escopo', ap.scope_mode, 'ministerioId', r.ministry_id, 'ministerioNome', m.name,
                                                      'comoPrincipal', r.como_principal) order by ap.name) itens
      from (select x.request_id, x.profile_id, x.ministry_id, false como_principal from app.access_request_profiles x where x.church_id = p_church_id
            union all   -- pedido antigo (antes do PERFIS_2) com um perfil no lugar do nível: vira perfil pedido
            select q.id, q.requested_profile_id, null, true from app.access_requests q
              join app.access_profiles a2 on a2.id = q.requested_profile_id and a2.role_group = 'funcao'
             where q.church_id = p_church_id
               and not exists (select 1 from app.access_request_profiles y where y.request_id = q.id and y.profile_id = q.requested_profile_id)) r
      join app.access_requests q on q.id = r.request_id and q.church_id = p_church_id
      join app.access_profiles ap on ap.id = r.profile_id left join app.ministries m on m.id = r.ministry_id
     group by r.request_id) x), '{}'::jsonb);
end $f$;

-- aprovação com nível + perfis (com ministério)
create or replace function app.v39_access_approve_v2(p_request_id uuid, p_confirmed_person_id uuid, p_cpf text, p_profile_id uuid, p_gc_id uuid,
  p_church_person_status text, p_reason text, p_perfis jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); r jsonb; v_cua uuid; v_church uuid; v_item jsonb; v_ap app.access_profiles; v_min uuid; v_feitos jsonb := '[]'::jsonb;
begin
  select church_id into v_church from app.access_requests where id = p_request_id;
  if not exists (select 1 from app.access_profiles where id = p_profile_id and role_group in ('jornada', 'master') and is_active) then
    perform app.raise_domain_error('PROFILE_NOT_AVAILABLE', 'Escolha o nivel da pessoa');
  end if;
  r := app.approve_access_request(p_request_id, p_confirmed_person_id, p_cpf, p_profile_id, p_gc_id, p_church_person_status, p_reason);
  select created_church_user_access_id into v_cua from app.access_requests where id = p_request_id;
  if v_cua is null then
    select cua.id into v_cua from app.church_user_access cua join app.access_requests q on q.id = p_request_id and q.created_user_account_id = cua.user_account_id
     where cua.church_id = v_church order by cua.created_at desc limit 1;
  end if;
  if p_perfis is not null and jsonb_typeof(p_perfis) = 'array' then
    for v_item in select value from jsonb_array_elements(p_perfis) limit 20 loop
      select * into v_ap from app.access_profiles where code = lower(btrim(v_item->>'codigo')) and is_active and (church_id is null or church_id = v_church);
      v_min := case when (v_item->>'ministerioId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (v_item->>'ministerioId')::uuid end;
      perform private.v39_profile_assign(v_cua, v_ap.id, v_min, v_actor, 'Pedido de acesso aprovado');
      v_feitos := v_feitos || jsonb_build_object('code', v_ap.code, 'ministerioId', v_min);
    end loop;
  end if;
  return r || jsonb_build_object('perfis', v_feitos);
end $f$;

-- 5. migração: perfil como principal -> nível Voluntário + o perfil somado (permissões e checagens por nome iguais)
do $mig$
declare a record; v_nivel uuid := (select id from app.access_profiles where code = 'volunteer_level');
begin
  for a in select upa.id upa_id, upa.church_user_access_id cua, upa.profile_id, ap.code, cua.church_id, cua.user_account_id
             from app.user_profile_assignments upa
             join app.access_profiles ap on ap.id = upa.profile_id and ap.role_group = 'funcao'
             join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
            where upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())
  loop
    update app.user_profile_assignments set valid_until = greatest(valid_from, now()) where id = a.upa_id;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assignment_reason)
    values (a.cua, v_nivel, true, now(), 'PERFIS_2: migração — nível Voluntário; o perfil continua somado');
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assignment_reason)
    values (a.cua, a.profile_id, false, now(), 'PERFIS_2: migração — era o perfil principal');
    insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
    values ('profile_assigned', a.church_id, a.cua, a.user_account_id, null, 'PERFIS_2: migração — nível Voluntário; o perfil continua somado',
            jsonb_build_object('de', a.code, 'nivel', 'volunteer_level', 'perfil', a.code, 'origem', 'PERFIS_2', 'migracao', true));
  end loop;
end $mig$;

revoke all on function private.v39_profile_scope_check(uuid, app.access_profiles, uuid) from public;
revoke all on function private.v39_profile_assign(uuid, uuid, uuid, uuid, text) from public;
revoke all on function private.v39_profile_unassign(uuid, uuid, uuid, uuid, text) from public;
revoke all on function private.v39_signup_profiles_apply(uuid, uuid, jsonb) from public;
revoke all on function app.v39_user_profile_set(uuid, uuid, text, uuid, boolean, text) from public, anon;
revoke all on function app.v39_profile_custom_save(uuid, jsonb) from public, anon;
revoke all on function app.v39_access_request_profiles(uuid) from public, anon;
revoke all on function app.v39_ministry_team_profiles(uuid, uuid) from public, anon;
revoke all on function app.v39_access_approve_v2(uuid, uuid, text, uuid, uuid, text, text, jsonb) from public, anon;
revoke all on function app.edge_create_access_request_with_consent_v3(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function app.v39_user_profile_set(uuid, uuid, text, uuid, boolean, text) to authenticated;
grant execute on function app.v39_profile_custom_save(uuid, jsonb) to authenticated;
grant execute on function app.v39_access_request_profiles(uuid) to authenticated;
grant execute on function app.v39_ministry_team_profiles(uuid, uuid) to authenticated;
grant execute on function app.v39_access_approve_v2(uuid, uuid, text, uuid, uuid, text, text, jsonb) to authenticated;
grant execute on function app.edge_create_access_request_with_consent_v3(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb) to service_role;
-- PERFIS2-BODY-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 5 from app.access_profiles where role_group = 'jornada' and is_active) as niveis_5,
  (select count(*) = 6 from app.access_profiles where code in ('ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession') and is_active) as perfis_novos,
  not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
               where upa.is_primary and upa.valid_until is null and ap.role_group = 'funcao') as nenhum_perfil_como_principal,
  (select count(*) = 6 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('v39_user_profile_set', 'v39_profile_custom_save', 'v39_access_request_profiles', 'v39_access_approve_v2', 'edge_create_access_request_with_consent_v3', 'v39_ministry_team_profiles')) as rpcs;
