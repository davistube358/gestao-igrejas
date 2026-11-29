-- =====================================================================
-- JORNADA_1 · Separar jornada de liderança e funções/ministérios · APLICAR
-- 29/11/2026 · pedido do Diogo (chat): "separar a jornada da pessoa e as funções/ministérios associados a ela".
-- VALIDACAO: ver cabecalho de JORNADA_1_jornada_funcoes_teste_rollback.sql (equivalência antes x depois por usuário).
--
-- O que faz (nada existente muda de comportamento para quem já usa):
--  1. access_profiles.role_group ('master' | 'jornada' | 'funcao') e primary_allowed (pode ser perfil principal?).
--     Jornada: disciple, leader, supervisor, pastor. Funções: os demais perfis do sistema e as visões de ministério.
--  2. Função do sistema "GC e Lar de Vida" (gc_area): SEM permissões no banco (o alcance continua pelo vínculo do GC).
--     Ela só diz ao app que a liderança do GC e do Lar de Vida fica aberta para a jornada da pessoa.
--     Vale automático para quem é líder/supervisor de GC ou supervisiona setor; também pode ser dada à mão.
--  3. Funções somadas à jornada = user_profile_assignments com is_primary = false (o banco já soma em has_permission).
--     RPCs: v39_my_functions (o próprio usuário), v39_user_functions e v39_user_function_set (tela de usuários).
--  4. Migração: quem tem jornada líder ou supervisor recebe a função gc_area à mão (ninguém perde o GC).
--  5. v39_list_access_profiles (lista do perfil principal) não mostra gc_area; devolve também o grupo.
--  6. has_active_profile_in_church passa a olhar a validade da atribuição (correção).
--  7. Supervisor faz encontro, chamada, valores e dados nos GCs que ELE supervisiona (como o líder no GC dele).
--  8. Lar de Vida: supervisor só libera casa e registra visita de pessoas dos GCs do setor dele (antes: qualquer pessoa da igreja).
--  9. Situação do GC (ativo/inativo): supervisor só nos GCs do setor dele (antes: qualquer GC da igreja).
-- Não altera has_permission, v39_fin_has, v39_my_module_access, change_user_profile nem a aprovação.
-- Reverter: JORNADA_1_jornada_funcoes_reverter.sql
-- =====================================================================
begin;

-- JORNADA1-BODY-BEGIN
do $g$
begin
  if to_regprocedure('private.v39_min_profile_ids(uuid,uuid)') is null or to_regprocedure('private.v39_audit_log(uuid,text,text,text,text,text,uuid,text,text,text,jsonb)') is null then
    raise exception 'JORNADA_1 ABORTADO: PERFIS_1/B63 nao aplicados. Nada foi alterado.';
  end if;
  if to_regprocedure('app.v39_user_function_set(uuid,uuid,text,boolean,text)') is not null then
    raise exception 'JORNADA_1 ABORTADO: ja aplicado (app.v39_user_function_set existe). Nada foi alterado.';
  end if;
end $g$;

-- 1. grupo do perfil
alter table app.access_profiles add column if not exists role_group text;
alter table app.access_profiles add column if not exists primary_allowed boolean not null default true;
update app.access_profiles set role_group = case
         when code = 'master' then 'master'
         when kind = 'system' and code in ('disciple', 'leader', 'supervisor', 'pastor') then 'jornada'
         else 'funcao' end
 where role_group is null;
alter table app.access_profiles alter column role_group set default 'funcao';
alter table app.access_profiles alter column role_group set not null;
alter table app.access_profiles drop constraint if exists access_profiles_role_group_check;
alter table app.access_profiles add constraint access_profiles_role_group_check check (role_group in ('master', 'jornada', 'funcao'));
-- visão de ministério/função nunca é perfil principal
update app.access_profiles set primary_allowed = false where kind <> 'system' and primary_allowed;

-- 2. função GC e Lar de Vida (marcador, sem permissões)
insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, kind, role_group, primary_allowed)
values ('gc_area', 'GC e Lar de Vida',
        'Função (JORNADA_1): abre a liderança do GC e do Lar de Vida para a jornada da pessoa (líder: o GC dele; supervisor: o setor). '
        || 'Automática para quem lidera ou supervisiona GC/setor. Sem permissões próprias: o alcance vem do vínculo com o GC.',
        'assigned', true, true, 'system', 'funcao', false)
on conflict (code) do nothing;

-- automática: vínculo ativo de líder/supervisor em GC da igreja, ou supervisão de setor
create or replace function private.v39_gc_area_auto(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select p_person_id is not null and (
    exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
             where m.person_id = p_person_id and m.status = 'active' and m.role_type in ('leader', 'supervisor')
               and g.church_id = p_church_id and coalesce(g.status, 'active') = 'active')
    or exists (select 1 from app.growth_group_sector_supervisors s join app.growth_group_sectors gs on gs.id = s.sector_id
                where s.person_id = p_person_id and s.ended_at is null and gs.church_id = p_church_id))
$f$;

-- funções de um acesso (manuais + automáticas)
create or replace function private.v39_functions_of(p_church_id uuid, p_cua uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ac as (select cua.id, ua.person_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
               where cua.id = p_cua and cua.church_id = p_church_id),
  prim as (select ap.code, ap.name, ap.role_group from ac join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id
            where upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())
            order by upa.valid_from desc limit 1),
  man as (select ap.code, ap.name, upa.valid_from, upa.assignment_reason from ac join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
            join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
           where not upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())),
  eqp as (select ap.code, ap.name from ac cross join lateral private.v39_min_profile_ids(p_church_id, ac.person_id) x join app.access_profiles ap on ap.id = x.profile_id),
  gca as (select coalesce((select private.v39_gc_area_auto(p_church_id, ac.person_id) from ac), false) v)
  select jsonb_build_object(
    'jornada', (select code from prim), 'jornadaNome', (select name from prim), 'jornadaGrupo', (select role_group from prim),
    'manuais', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'desde', valid_from, 'motivo', assignment_reason) order by name) from man), '[]'::jsonb),
    'equipe', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name) order by name) from eqp), '[]'::jsonb),
    'gcAuto', (select v from gca),
    'gcArea', (select v from gca) or exists (select 1 from man where code = 'gc_area'),
    'funcoes', coalesce((select jsonb_agg(distinct c) from (select code c from man union select code from eqp
                           union select 'gc_area' where (select v from gca)) z), '[]'::jsonb))
$f$;

-- 3a. o próprio usuário (o app usa para montar o menu)
create or replace function app.v39_my_functions(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_cua uuid := app.v39_cua_ativo(p_church_id, app.current_user_account_id());
begin
  if v_cua is null then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true) || private.v39_functions_of(p_church_id, v_cua);
end $f$;

-- 3b. tela de usuários: funções de uma pessoa + funções que podem ser dadas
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
    'disponiveis', coalesce((select jsonb_agg(jsonb_build_object('code', ap.code, 'name', ap.name, 'descricao', ap.description,
                                    'permissoes', (select count(*) from app.profile_permissions pp where pp.profile_id = ap.id and pp.effect = 'allow'))
                                    order by (ap.code = 'gc_area') desc, ap.name)
                               from app.access_profiles ap
                              where ap.is_active and ap.role_group = 'funcao' and ap.kind = 'system'), '[]'::jsonb));
end $f$;

-- 3c. somar ou tirar uma função (nada é apagado: tirar encerra a atribuição)
create or replace function app.v39_user_function_set(p_church_id uuid, p_user_account_id uuid, p_profile_code text, p_ligar boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_cua uuid; v_ap app.access_profiles; v_n integer;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if nullif(btrim(p_reason), '') is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if p_ligar is null then perform app.raise_domain_error('CONFIG_INVALIDA', 'Informe ligar ou desligar'); end if;
  if not app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if p_user_account_id = v_actor then perform app.raise_domain_error('SELF_ACTION_FORBIDDEN', 'Voce nao pode alterar as proprias funcoes'); end if;
  select cua.id into v_cua from app.church_user_access cua
   where cua.user_account_id = p_user_account_id and cua.church_id = p_church_id
     and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
   for update;
  if v_cua is null then perform app.raise_domain_error('USER_ACCESS_NOT_FOUND', 'Acesso nao encontrado nesta igreja'); end if;
  select * into v_ap from app.access_profiles where code = p_profile_code and is_active;
  if v_ap.id is null or v_ap.role_group <> 'funcao' or v_ap.kind <> 'system' then
    perform app.raise_domain_error('FUNCTION_NOT_AVAILABLE', 'Funcao indisponivel (jornada e master se trocam no perfil principal; visao de ministerio vem da equipe)');
  end if;
  -- mesmas travas do change_user_profile: só o master age sobre master ou pastor
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
              where upa.church_user_access_id = v_cua and ap.code in ('master', 'pastor')
                and (upa.valid_until is null or upa.valid_until > now()))
     and not private.v32_has_master_profile(v_actor, p_church_id) then
    perform app.raise_domain_error('MASTER_ONLY', 'Somente o master altera as funcoes de master ou pastor');
  end if;
  if p_ligar then
    if exists (select 1 from app.user_profile_assignments where church_user_access_id = v_cua and profile_id = v_ap.id
                and (valid_until is null or valid_until > now())) then
      perform app.raise_domain_error('FUNCTION_UNCHANGED', 'A pessoa ja tem esta funcao');
    end if;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
    values (v_cua, v_ap.id, false, now(), v_actor, btrim(p_reason));
  else
    update app.user_profile_assignments set valid_until = greatest(valid_from, now())
     where church_user_access_id = v_cua and profile_id = v_ap.id and not is_primary and (valid_until is null or valid_until > now());
    get diagnostics v_n = row_count;
    if v_n = 0 then perform app.raise_domain_error('FUNCTION_UNCHANGED', 'A pessoa nao tem esta funcao atribuida a mao'); end if;
  end if;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  values (case when p_ligar then 'profile_assigned' else 'profile_removed' end, p_church_id, v_cua, p_user_account_id, v_actor, btrim(p_reason),
          jsonb_build_object('profile', v_ap.code, 'secundario', true, 'origem', 'JORNADA_1'));
  perform private.v39_audit_log(p_church_id, 'authorization', case when p_ligar then 'user_function_added' else 'user_function_removed' end,
                                'app', 'user_profile_assignments', v_cua::text, null, 'standard', 'success', btrim(p_reason),
                                jsonb_build_object('user_account_id', p_user_account_id, 'profile', v_ap.code));
  return jsonb_build_object('ok', true) || private.v39_functions_of(p_church_id, v_cua);
end $f$;

-- 6. CORREÇÃO (já existia antes): checagem por nome de perfil não olhava a validade da atribuição.
--    Sem isto, tirar uma função ou trocar a jornada não tirava o acesso conferido pelo nome (61 funções usam).
--    Agora só conta atribuição vigente (valid_from/valid_until) de perfil ativo. Texto anterior no _reverter.
create or replace function private.has_active_profile_in_church(p_church_id uuid, p_profile_codes text[])
returns boolean language sql stable security definer set search_path = pg_catalog, app, auth as $f$
 select exists(
  select 1
  from app.user_profile_assignments upa
  join app.church_user_access cua on cua.id=upa.church_user_access_id
  join app.user_accounts ua on ua.id=cua.user_account_id
  join app.access_profiles ap on ap.id=upa.profile_id
  where ua.auth_user_id=auth.uid()
    and cua.church_id=p_church_id
    and cua.status='active'
    and lower(ap.code)=any(p_profile_codes)
    and ap.is_active
    and (upa.valid_from is null or upa.valid_from <= now())
    and (upa.valid_until is null or upa.valid_until > now())
 )
$f$;

-- 5. lista do perfil principal (aprovação e troca de perfil): igual a antes, sem gc_area, com o grupo
create or replace function app.v39_list_access_profiles()
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.j->>'id', 'code', x.j->>'code',
           'name', coalesce(x.j->>'name', x.j->>'display_name', x.j->>'code'),
           'grupo', x.j->>'role_group')
         order by coalesce(x.j->>'name', x.j->>'code')), '[]'::jsonb)
  from (select to_jsonb(ap) j from app.access_profiles ap) x
  where app.current_user_account_id() is not null
    and coalesce(x.j->>'is_active', 'true') <> 'false'
    and coalesce(x.j->>'kind', 'system') = 'system'
    and coalesce(x.j->>'primary_allowed', 'true') <> 'false';
$f$;

-- 4. migração: jornada líder/supervisor recebe a função GC (com motivo e histórico)
with alvo as (
  select cua.id cua, cua.church_id, cua.user_account_id
    from app.church_user_access cua
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary
         and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('leader', 'supervisor')
   where cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
     and not exists (select 1 from app.user_profile_assignments x join app.access_profiles g on g.id = x.profile_id and g.code = 'gc_area'
                      where x.church_user_access_id = cua.id and (x.valid_until is null or x.valid_until > now()))),
ins as (
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assignment_reason)
  select a.cua, (select id from app.access_profiles where code = 'gc_area'), false, now(),
         'JORNADA_1: migração — jornada líder/supervisor mantém a liderança do GC e do Lar de Vida'
    from alvo a returning church_user_access_id)
insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
select 'profile_assigned', a.church_id, a.cua, a.user_account_id, null,
       'JORNADA_1: migração — jornada líder/supervisor mantém a liderança do GC e do Lar de Vida',
       jsonb_build_object('profile', 'gc_area', 'secundario', true, 'origem', 'JORNADA_1')
  from alvo a join ins on ins.church_user_access_id = a.cua;

revoke all on function private.v39_gc_area_auto(uuid, uuid) from public;
revoke all on function private.v39_functions_of(uuid, uuid) from public;
revoke all on function app.v39_my_functions(uuid) from public, anon;
revoke all on function app.v39_user_functions(uuid, uuid) from public, anon;
revoke all on function app.v39_user_function_set(uuid, uuid, text, boolean, text) from public, anon;
grant execute on function app.v39_my_functions(uuid) to authenticated;
grant execute on function app.v39_user_functions(uuid, uuid) to authenticated;
grant execute on function app.v39_user_function_set(uuid, uuid, text, boolean, text) to authenticated;

-- 7. SUPERVISOR nos GCs que supervisiona (decisão do Diogo, 29/11: "acesso semelhante ao líder, mas o líder não tem o dele").
--    Antes: encontro, chamada, valores e dados do GC só para o LÍDER daquele GC (ou master/pastor).
--    Agora também o supervisor DAQUELE GC: supervisor do setor do GC (v39_supervises_gc, que já exige perfil supervisor/pastor/master)
--    ou vínculo 'supervisor' no GC com perfil supervisor vigente. Líder continua só no GC dele; nada muda para quem não é supervisor.
--    Troca exata de UM trecho em cada função (aborta se o texto não for o esperado). Texto anterior volta pelo _reverter.
create or replace function private.v39_gc_supervisor_can(p_growth_group_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, auth as $f$
  select private.v39_supervises_gc(p_growth_group_id)
      or (private.has_active_gc_membership(p_growth_group_id, array['supervisor'])
          and exists (select 1 from app.growth_groups g where g.id = p_growth_group_id
                       and private.has_active_profile_in_church(g.church_id, array['supervisor'])));
$f$;
revoke all on function private.v39_gc_supervisor_can(uuid) from public, anon, authenticated;

do $s$
declare r record; v_def text; v_n int;
begin
  for r in select * from (values
    ('app.save_gc_meeting(uuid,uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.update_growth_group(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.save_gc_attendance(uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id,array['leader'])$a$, 'v_m.growth_group_id'),
    ('app.v39_save_gc_meeting_summary(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id, array['leader','co_leader'])$a$, 'v_m.growth_group_id')
  ) t(fn, velho, gc) loop
    v_def := pg_get_functiondef(r.fn);
    v_n := (length(v_def) - length(replace(v_def, r.velho, ''))) / length(r.velho);
    if v_n <> 1 then raise exception 'JORNADA_1: % tem % ocorrencia(s) do trecho esperado (precisa ser 1). Nada aplicado.', r.fn, v_n; end if;
    execute replace(v_def, r.velho, '(' || r.velho || ' or private.v39_gc_supervisor_can(' || r.gc || '))');
  end loop;
end $s$;

-- 8. LAR DE VIDA: supervisor só no SETOR dele (decisão do Diogo, 29/11: "supervisor libera apenas visitas ou lar de vida do setor dele").
--    Antes: v39_save_life_home tratava QUALQUER supervisor como master/pastor (liberava casa e registrava visita de qualquer pessoa da igreja).
--    Agora o supervisor só age quando a pessoa está num GC que ele supervisiona (vínculo no banco, não o gcId que o app manda)
--    ou quando a jornada do Lar de Vida saiu de um GC dele. Master, pastor, líder do GC e o discípulo responsável: como antes.
create or replace function private.v39_lv_supervisor_can(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, auth as $f$
  select p_person_id is not null and (
    exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
             where m.person_id = p_person_id and g.church_id = p_church_id and m.ended_at is null and m.status <> 'ended'
               and private.v39_gc_supervisor_can(g.id))
    or exists (select 1 from app.life_home_journeys j
                where j.church_id = p_church_id and j.person_id = p_person_id and j.source_growth_group_id is not null
                  and j.status in ('waiting_assignment', 'assigned', 'in_progress', 'paused')
                  and private.v39_gc_supervisor_can(j.source_growth_group_id)));
$f$;
revoke all on function private.v39_lv_supervisor_can(uuid, uuid) from public, anon, authenticated;

do $lv$
declare v_def text; v_n int;
  v_velho text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor']);$a$;
  v_novo text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor']) or private.v39_lv_supervisor_can(p_church_id, v_pid); /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_velho, ''))) / length(v_velho);
  if v_n <> 1 then raise exception 'JORNADA_1: v39_save_life_home tem % ocorrencia(s) do trecho esperado (precisa ser 1). Nada aplicado.', v_n; end if;
  execute replace(v_def, v_velho, v_novo);
end $lv$;

-- 9. SITUAÇÃO DO GC: supervisor só no SETOR dele (decisão do Diogo, 29/11).
--    Antes: v39_set_growth_group_status deixava QUALQUER supervisor mudar a situação de qualquer GC da igreja.
--    Agora: master e pastor como antes; supervisor só nos GCs que supervisiona (v39_gc_supervisor_can).
do $st$
declare v_def text; v_n int;
  v_velho text := $a$if not private.has_active_profile_in_church(v_church, array['master','pastor','supervisor']) then$a$;
  v_novo text := $a$if not (private.has_active_profile_in_church(v_church, array['master','pastor']) or private.v39_gc_supervisor_can(p_growth_group_id)) then /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_set_growth_group_status(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_velho, ''))) / length(v_velho);
  if v_n <> 1 then raise exception 'JORNADA_1: v39_set_growth_group_status tem % ocorrencia(s) do trecho esperado (precisa ser 1). Nada aplicado.', v_n; end if;
  execute replace(v_def, v_velho, v_novo);
end $st$;
-- JORNADA1-BODY-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 3 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('v39_my_functions', 'v39_user_functions', 'v39_user_function_set')) as funcoes,
  (select count(*) = 4 from app.access_profiles where role_group = 'jornada') as jornada_4,
  exists (select 1 from app.access_profiles where code = 'gc_area' and not primary_allowed
           and not exists (select 1 from app.profile_permissions pp where pp.profile_id = access_profiles.id)) as gc_area_sem_permissoes,
  not exists (select 1 from app.church_user_access cua
                join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
                join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('leader', 'supervisor')
               where cua.status = 'active'
                 and not exists (select 1 from app.user_profile_assignments x join app.access_profiles g on g.id = x.profile_id and g.code = 'gc_area'
                                  where x.church_user_access_id = cua.id and x.valid_until is null)) as lideres_com_gc,
  (select count(*) = 4 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('save_gc_meeting', 'update_growth_group', 'save_gc_attendance', 'v39_save_gc_meeting_summary')
     and pg_get_functiondef(p.oid) like '%v39_gc_supervisor_can(%') as supervisor_nos_gcs,
  (select pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure) like '%v39_lv_supervisor_can(p_church_id, v_pid)%') as lar_de_vida_por_setor,
  (select pg_get_functiondef('app.v39_set_growth_group_status(uuid,text)'::regprocedure) like '%v39_gc_supervisor_can(p_growth_group_id)%') as situacao_gc_por_setor;
