-- =====================================================================
-- JORNADA_1 · Separar jornada de liderança e funções/ministérios · TESTE COM ROLLBACK
-- Rodar inteiro no SQL Editor. Resultado esperado (é um ERRO de propósito, nada fica gravado):
--   ERROR P0001: TESTE JORNADA_1 CONCLUIDO (nada foi gravado): T1 ok (...); T2 ok; ... T8 ok (...); T9 ok (...); T10 ok (...); T7 ok (REVERTER ok) | SIM={...}
--   T1  EQUIVALÊNCIA: para CADA usuário ativo de CADA igreja, antes x depois do aplicar:
--       todas as permissões do banco (has_permission em todos os códigos), Financeiro (v39_fin_has),
--       perfis por nome (has_active_profile_in_church) e módulos do menu (v39_my_module_access).
--       Só pode mudar: a função gc_area aparecer por nome para quem tem jornada líder/supervisor.
--   T2  lista do perfil principal (aprovação/troca de perfil): igual a antes; gc_area não aparece
--   T3  migração: todo líder/supervisor ativo tem gc_area; v39_my_functions diz gcArea; vínculo de GC dá gcAuto
--   T4  função somada: master dá Tesouraria a um líder -> líder ganha as permissões da Tesouraria;
--       troca de jornada (change_user_profile) mantém as funções; tirar encerra (não apaga) e as permissões saem
--   T5  travas: usuário comum não mexe; ninguém mexe em si; jornada/master não são função; só master age sobre pastor
--   T6  tela do master: v39_user_functions lista jornada, manuais, automáticas e disponíveis
--   T7  REVERTER: volta ao estado de antes (mesma equivalência do T1) e ao texto das 4 funções do GC
--   T8  SUPERVISOR no GC que supervisiona: antes recusado; depois cria encontro, faz chamada, grava valores e dados do GC.
--       Líder de outro GC continua recusado; supervisor fora do setor dele continua recusado; líder do GC continua podendo.
--   T10 SITUAÇÃO DO GC por setor: supervisor muda a situação só dos GCs do setor dele; master/pastor como antes.
--   T9  LAR DE VIDA por setor: supervisor só vale (v39_lv_supervisor_can) para pessoa de GC do setor dele; antes valia para a igreja toda.
--   SIM = dados por usuário (perfil principal, módulos, funções) para a simulação do menu do app
-- =====================================================================
do $t$
declare
  v_before jsonb; v_after jsonb; v_rev jsonb; v_lb jsonb; v_la jsonb; k text; d text := ''; v_res text := '';
  v_ch uuid; v_l_ua uuid; v_l_au uuid; v_m_ua uuid; v_m_au uuid; v_p_ua uuid; v_p_au uuid; v_code text; r jsonb; v_s text; v_n int;
  v_sim jsonb := '{}'; v_rm text[]; v_l_cua text;
  v_defs jsonb; v_gc uuid; v_s_au uuid; v_o_au uuid; v_gl_au uuid; v_gx uuid; v_mt uuid; v_pre text; v_t8 text := ''; v_ids uuid[]; v_lv_fora int; v_pid9 uuid; v_pid_in uuid; v_lv_ch uuid; v_s_ua uuid; v_lv_pre text; v_in text; v_gx10 uuid; v_st_pre text; v_st_fora text; v_st_dentro text;
begin
  create function pg_temp.j1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.j1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; return 'OK'; exception when others then return sqlerrm; end $x$;
  -- executa e DESFAZ (sucesso vira 'OK', erro vira a mensagem): para testar gravações sem deixar efeito
  create function pg_temp.j1_try(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; raise exception 'J1_OK_DESFEITO'; exception when others then return case when sqlerrm = 'J1_OK_DESFEITO' then 'OK' else sqlerrm end; end $x$;
  create function pg_temp.j1_set(a jsonb) returns jsonb language sql as $x$
    select coalesce(jsonb_agg(x order by x::text), '[]'::jsonb) from jsonb_array_elements(coalesce(a, '[]'::jsonb)) x $x$;
  create function pg_temp.j1_snap() returns jsonb language plpgsql as $x$
  declare r record; v jsonb := '{}'; v_perm jsonb; v_fin jsonb; v_nom jsonb; v_fun jsonb;
  begin
    for r in select ua.id ua, ua.auth_user_id au, cua.church_id ch, cua.id cua
               from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
              where cua.status = 'active' and ua.status = 'active' and (cua.ended_at is null or cua.ended_at > now()) and ua.auth_user_id is not null
    loop
      perform pg_temp.j1_as(r.au);
      select coalesce(jsonb_agg(p.code order by p.code), '[]') into v_perm from app.permissions p where p.is_active and app.has_permission(p.code, r.ch);
      select coalesce(jsonb_agg(p.code order by p.code), '[]') into v_fin from app.permissions p where p.is_active and p.module_code = 'financial' and private.v39_fin_has(r.ch, p.code);
      select coalesce(jsonb_agg(ap.code order by ap.code), '[]') into v_nom from app.access_profiles ap where private.has_active_profile_in_church(r.ch, array[ap.code]);
      v_fun := null;
      if to_regprocedure('app.v39_my_functions(uuid)') is not null then execute 'select app.v39_my_functions($1)' into v_fun using r.ch; end if;
      v := v || jsonb_build_object(r.cua::text, jsonb_build_object('perm', v_perm, 'fin', v_fin, 'nomes', v_nom,
             'mods', (select coalesce(jsonb_agg(x order by x->>'modulo'), '[]') from jsonb_array_elements(app.v39_my_module_access(r.ch)) x),
             'prim', (select ap.code from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                       where upa.church_user_access_id = r.cua and upa.is_primary and upa.valid_until is null order by upa.valid_from desc limit 1),
             'fun', v_fun));
    end loop;
    perform pg_temp.j1_as(null);
    return v;
  end $x$;
  create function pg_temp.j1_cmp(a jsonb, b jsonb, p_extra_ok text, p_skip text[], p_rm_ok text[]) returns text language plpgsql as $x$
  declare k text; d text := ''; na jsonb; nb jsonb;
  begin
    for k in select jsonb_object_keys(a) loop
      if k = any (coalesce(p_skip, '{}')) then continue; end if;
      if not b ? k then d := d || k || ': sumiu; '; continue; end if;
      if a->k->'perm' <> b->k->'perm' then d := d || k || ' perm ' || (a->k->>'prim') || ': ' || (a->k->>'perm') || ' -> ' || (b->k->>'perm') || '; '; end if;
      if a->k->'fin' <> b->k->'fin' then d := d || k || ' fin: ' || (a->k->>'fin') || ' -> ' || (b->k->>'fin') || '; '; end if;
      if a->k->'mods' <> b->k->'mods' then d := d || k || ' mods ' || (a->k->>'prim') || ': ' || (a->k->>'mods') || ' -> ' || (b->k->>'mods') || '; '; end if;
      if coalesce(a->k->>'prim', '') <> coalesce(b->k->>'prim', '') then d := d || k || ' prim: ' || (a->k->>'prim') || ' -> ' || (b->k->>'prim') || '; '; end if;
      select coalesce(jsonb_agg(x), '[]') into na from jsonb_array_elements_text(a->k->'nomes') x where x <> coalesce(p_extra_ok, '') and not (k || ':' || x) = any (coalesce(p_rm_ok, '{}'));
      select coalesce(jsonb_agg(x), '[]') into nb from jsonb_array_elements_text(b->k->'nomes') x where x <> coalesce(p_extra_ok, '') and not (k || ':' || x) = any (coalesce(p_rm_ok, '{}'));
      if na <> nb then d := d || k || ' nomes: ' || na::text || ' -> ' || nb::text || '; '; end if;
    end loop;
    return d;
  end $x$;

  v_before := pg_temp.j1_snap();
  select ua.id, ua.auth_user_id into v_m_ua, v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
   join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
   join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  perform pg_temp.j1_as(v_m_au); v_lb := app.v39_list_access_profiles(); perform pg_temp.j1_as(null);
  -- perfis que hoje contam pelo nome só por atribuição JÁ ENCERRADA (a correção do item 6 tira; o T1 lista)
  select coalesce(array_agg(distinct cua.id::text || ':' || ap.code), '{}') into v_rm
    from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status = 'active'
    join app.access_profiles ap on ap.id = upa.profile_id
   where upa.valid_until is not null and upa.valid_until <= now()
     and not exists (select 1 from app.user_profile_assignments u2 where u2.church_user_access_id = cua.id and u2.profile_id = ap.id
                      and (u2.valid_from is null or u2.valid_from <= now()) and (u2.valid_until is null or u2.valid_until > now()));

  -- texto das 4 funções do GC antes (o T7 confere que o reverter volta igual) e o supervisor ANTES do aplicar
  select jsonb_object_agg(p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid))) into v_defs
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'app' and p.prokind = 'f' and p.proname in ('save_gc_meeting', 'update_growth_group', 'save_gc_attendance', 'v39_save_gc_meeting_summary', 'v39_save_life_home', 'v39_set_growth_group_status');
  -- supervisor de setor (perfil supervisor vigente) e um GC ativo do setor dele em que ele NÃO é líder
  select g.id, ua.auth_user_id into v_gc, v_s_au
    from app.growth_groups g join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active'
    join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
    join app.user_accounts ua on ua.person_id = ss.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = g.church_id and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'supervisor'
   where g.status = 'active'
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id and m.person_id = ss.person_id
                      and m.status = 'active' and m.role_type in ('leader', 'co_leader'))
   order by g.id limit 1;
  if v_gc is null then raise exception 'FALHOU T8: nenhum supervisor de setor para testar'; end if;
  perform pg_temp.j1_as(v_s_au);
  v_pre := pg_temp.j1_err(format('app.save_gc_meeting(%L, null, %L::jsonb, null)', v_gc, '{"meeting_date":"2099-01-05","status":"planned"}'));
  perform pg_temp.j1_as(null);
  if v_pre not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T8 pre: supervisor ja podia antes (%)', v_pre; end if;

  -- Lar de Vida ANTES (T9): pessoa fora do setor do supervisor e pessoa dentro
  select church_id into v_lv_ch from app.growth_groups where id = v_gc;
  select id into v_s_ua from app.user_accounts where auth_user_id = v_s_au;
  select cp.person_id into v_pid9 from app.church_people cp
   where cp.church_id = v_lv_ch and cp.ended_at is null
     and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                      join app.growth_group_sector_supervisors ss on ss.sector_id = g.sector_id and ss.ended_at is null
                      join app.user_accounts ua on ua.person_id = ss.person_id and ua.auth_user_id = v_s_au
                     where m.person_id = cp.person_id and m.ended_at is null)
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = cp.person_id and m.ended_at is null and m.role_type in ('leader','co_leader','supervisor'))
     and not exists (select 1 from app.life_home_journeys j where j.person_id = cp.person_id)
   limit 1;
  select m.person_id into v_pid_in from app.growth_group_memberships m
   where m.growth_group_id = v_gc and m.ended_at is null and m.status <> 'ended' and m.role_type = 'participant'
     and not exists (select 1 from app.growth_group_memberships m2 where m2.person_id = m.person_id and m2.ended_at is null and m2.role_type in ('leader','co_leader','supervisor'))
     and m.person_id <> (select person_id from app.user_accounts where id = v_s_ua) limit 1;
  if v_pid9 is not null then
    perform pg_temp.j1_as(v_s_au);
    v_lv_pre := pg_temp.j1_try(format('app.v39_save_life_home(%L, %L::jsonb)', v_lv_ch, jsonb_build_object('id', v_pid9, 'lvStatus', 'andamento', 'aceitaVisita', 'Sim', 'lvDiscipuloId', v_s_ua)));
    perform pg_temp.j1_as(null);
  end if;

  -- situação do GC ANTES (T10): um GC da igreja tirado do setor (só neste teste) = fora do setor do supervisor
  select g.id into v_gx10 from app.growth_groups g where g.church_id = v_lv_ch and g.id <> v_gc and g.status = 'active'
     and not exists (select 1 from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
                      where m.growth_group_id = g.id and m.ended_at is null and ua.auth_user_id = v_s_au)
   limit 1;
  if v_gx10 is null then select g.id into v_gx10 from app.growth_groups g where g.church_id = v_lv_ch and g.id <> v_gc and g.status = 'active' limit 1; end if;
  if v_gx10 is not null then
    update app.growth_groups set sector_id = null where id = v_gx10;
    perform pg_temp.j1_as(v_s_au);
    v_st_pre := pg_temp.j1_try(format('app.v39_set_growth_group_status(%L, %L)', v_gx10, 'active'));
    perform pg_temp.j1_as(null);
  end if;

  -- APLICAR (identico ao _aplicar, sem begin/commit)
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

  -- T1 equivalência
  v_after := pg_temp.j1_snap();
  d := pg_temp.j1_cmp(v_before, v_after, 'gc_area', null, v_rm);
  if d <> '' then raise exception 'FALHOU T1 (acesso mudou): %', left(d, 6000); end if;
  select count(*) into v_n from jsonb_object_keys(v_before);
  v_res := v_res || 'T1 ok (' || v_n || ' acessos iguais; perfil por nome que so valia por atribuicao encerrada: ' || coalesce(array_to_string(v_rm, ', '), '') || '); ';

  -- T2 lista do perfil principal
  perform pg_temp.j1_as(v_m_au); v_la := app.v39_list_access_profiles(); perform pg_temp.j1_as(null);
  if (select jsonb_agg(x - 'grupo' order by x->>'code') from jsonb_array_elements(v_la) x)
     <> (select jsonb_agg(x order by x->>'code') from jsonb_array_elements(v_lb) x where x->>'code' <> 'gc_area') then
    raise exception 'FALHOU T2: lista mudou: % -> %', v_lb, v_la; end if;
  if exists (select 1 from jsonb_array_elements(v_la) x where x->>'code' = 'gc_area') then raise exception 'FALHOU T2b: gc_area na lista'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 migração
  for k in select jsonb_object_keys(v_after) loop
    if v_after->k->>'prim' in ('leader', 'supervisor') and not coalesce((v_after->k->'fun'->>'gcArea')::boolean, false) then
      raise exception 'FALHOU T3a: lider/supervisor sem gcArea: %', v_after->k; end if;
    if v_after->k->>'prim' not in ('leader', 'supervisor') and coalesce((v_after->k->'fun'->>'gcArea')::boolean, false)
       and not coalesce((v_after->k->'fun'->>'gcAuto')::boolean, false) then
      raise exception 'FALHOU T3b: gcArea sem jornada nem vinculo: %', v_after->k; end if;
  end loop;
  if exists (select 1 from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
              join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
              join app.growth_groups g on g.id = m.growth_group_id and g.church_id = cua.church_id
             where m.status = 'active' and m.role_type = 'leader' and ua.status = 'active'
               and not private.v39_gc_area_auto(cua.church_id, ua.person_id)) then
    raise exception 'FALHOU T3c: lider de GC sem gcAuto'; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 função somada à jornada
  select cua.church_id into v_ch from app.church_user_access cua where cua.user_account_id = v_m_ua and cua.status = 'active'
     and exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                  where upa.church_user_access_id = cua.id and ap.code = 'master' and upa.valid_until is null)
     and exists (select 1 from app.church_user_access c2 join app.user_profile_assignments u2 on u2.church_user_access_id = c2.id and u2.is_primary and u2.valid_until is null
                   join app.access_profiles a2 on a2.id = u2.profile_id and a2.code = 'leader' where c2.church_id = cua.church_id and c2.status = 'active')
   limit 1;
  select ua.id, ua.auth_user_id into v_l_ua, v_l_au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'leader'
   where cua.church_id = v_ch and cua.status = 'active' and ua.id <> v_m_ua limit 1;
  select pr.code into v_code from app.profile_permissions pp join app.permissions pr on pr.id = pp.permission_id and pr.is_active
    join app.access_profiles ap on ap.id = pp.profile_id and ap.code = 'treasury'
   where pp.effect = 'allow' and not pp.requires_additional_authorization order by pr.code limit 1;
  if v_l_ua is null or v_code is null then raise exception 'FALHOU T4: sem lider ou sem permissao de tesouraria para testar'; end if;
  perform pg_temp.j1_as(v_l_au);
  if app.has_permission(v_code, v_ch) then raise exception 'FALHOU T4a: lider ja tinha %', v_code; end if;
  perform pg_temp.j1_as(v_m_au);
  r := app.v39_user_function_set(v_ch, v_l_ua, 'treasury', true, 'teste JORNADA_1');
  if not (r->'funcoes' ? 'treasury') or r->>'jornada' <> 'leader' then raise exception 'FALHOU T4b: %', r; end if;
  perform pg_temp.j1_as(v_l_au);
  if not app.has_permission(v_code, v_ch) or not private.v39_fin_has(v_ch, v_code) then raise exception 'FALHOU T4c: tesouraria nao valeu (%)', v_code; end if;
  perform pg_temp.j1_as(v_m_au);
  r := app.change_user_profile(v_l_ua, v_ch, 'supervisor', 'teste JORNADA_1: troca de jornada');
  r := app.v39_user_functions(v_ch, v_l_ua);
  if r->>'jornada' <> 'supervisor' or not (r->'funcoes' ? 'treasury') or not (r->'funcoes' ? 'gc_area') then
    raise exception 'FALHOU T4d: troca de jornada perdeu funcao: %', r; end if;
  r := app.v39_user_function_set(v_ch, v_l_ua, 'treasury', false, 'teste JORNADA_1: tirar');
  if r->'funcoes' ? 'treasury' then raise exception 'FALHOU T4e: %', r; end if;
  if not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'treasury'
                  join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.user_account_id = v_l_ua and cua.church_id = v_ch
                 where upa.valid_until is not null) then raise exception 'FALHOU T4f: atribuicao apagada em vez de encerrada'; end if;
  perform pg_temp.j1_as(v_l_au);
  if app.has_permission(v_code, v_ch) then raise exception 'FALHOU T4g: permissao continuou depois de tirar'; end if;
  if private.has_active_profile_in_church(v_ch, array['treasury']) or private.has_active_profile_in_church(v_ch, array['leader']) or not private.has_active_profile_in_church(v_ch, array['supervisor']) then
    raise exception 'FALHOU T4i: checagem por nome continuou depois de tirar'; end if;
  perform pg_temp.j1_as(v_m_au);
  v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, false, %L)', v_ch, v_l_ua, 'treasury', 'de novo'));
  if v_s not like '%FUNCTION_UNCHANGED%' then raise exception 'FALHOU T4h: %', v_s; end if;
  v_res := v_res || 'T4 ok (' || v_code || '); ';

  -- T5 travas
  perform pg_temp.j1_as(v_l_au);
  v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, true, %L)', v_ch, v_m_ua, 'treasury', 'x'));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T5a (lider mexeu): %', v_s; end if;
  v_s := pg_temp.j1_err(format('app.v39_user_functions(%L, %L)', v_ch, v_m_ua));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T5b (lider leu): %', v_s; end if;
  perform pg_temp.j1_as(v_m_au);
  v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, true, %L)', v_ch, v_m_ua, 'treasury', 'x'));
  if v_s not like '%SELF_ACTION_FORBIDDEN%' then raise exception 'FALHOU T5c (em si): %', v_s; end if;
  foreach v_code in array array['leader', 'master', 'pastor', 'inexistente'] loop
    v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, true, %L)', v_ch, v_l_ua, v_code, 'x'));
    if v_s not like '%FUNCTION_NOT_AVAILABLE%' then raise exception 'FALHOU T5d (% como funcao): %', v_code, v_s; end if;
  end loop;
  v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, true, %L)', v_ch, v_l_ua, 'gc_area', ''));
  if v_s not like '%REASON_REQUIRED%' then raise exception 'FALHOU T5e (sem motivo): %', v_s; end if;
  select ua.id, ua.auth_user_id into v_p_ua, v_p_au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'pastor'
   where cua.church_id = v_ch and cua.status = 'active' order by ua.id limit 1;
  if v_p_ua is not null then
    perform pg_temp.j1_as(v_p_au);
    v_s := pg_temp.j1_err(format('app.v39_user_function_set(%L, %L, %L, true, %L)', v_ch, v_m_ua, 'treasury', 'x'));
    if v_s = 'OK' then raise exception 'FALHOU T5f: pastor mexeu nas funcoes do master'; end if;
  end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 tela do master
  perform pg_temp.j1_as(v_m_au);
  r := app.v39_user_functions(v_ch, v_l_ua);
  if not (r ? 'disponiveis') or not exists (select 1 from jsonb_array_elements(r->'disponiveis') x where x->>'code' = 'gc_area')
     or exists (select 1 from jsonb_array_elements(r->'disponiveis') x where x->>'code' in ('master', 'leader', 'pastor', 'supervisor', 'disciple')) then
    raise exception 'FALHOU T6: %', r; end if;
  r := app.change_user_profile(v_l_ua, v_ch, 'leader', 'teste JORNADA_1: volta a jornada');   -- deixa como estava para o T7
  perform pg_temp.j1_as(null);
  select cua.id::text into v_l_cua from app.church_user_access cua where cua.user_account_id = v_l_ua and cua.church_id = v_ch;
  v_res := v_res || 'T6 ok; ';

  -- T8 supervisor nos GCs que supervisiona
  perform pg_temp.j1_as(v_s_au);
  r := app.save_gc_meeting(v_gc, null, '{"meeting_date":"2099-01-05","status":"planned"}'::jsonb, null);
  v_mt := (r->>'id')::uuid;
  if v_mt is null then raise exception 'FALHOU T8a: encontro nao criado: %', r; end if;
  r := app.save_gc_attendance(v_mt, '[]'::jsonb, null);
  r := app.v39_save_gc_meeting_summary(v_mt, '{"dizimo":"1,50","oferta":"2"}'::jsonb);
  if (r->>'tithe_amount')::numeric <> 1.5 then raise exception 'FALHOU T8b: valores: %', r; end if;
  r := app.update_growth_group(v_gc, '{}'::jsonb);
  v_t8 := 'supervisor: encontro, chamada, valores e dados ok';
  -- supervisor num GC que ele NÃO supervisiona nem participa
  select g.id into v_gx from app.growth_groups g
   where g.church_id = (select church_id from app.growth_groups where id = v_gc) and g.status = 'active' and g.id <> v_gc
     and not exists (select 1 from app.growth_group_sector_supervisors ss join app.user_accounts ua on ua.person_id = ss.person_id
                      where ss.sector_id = g.sector_id and ss.ended_at is null and ua.auth_user_id = v_s_au)
     and not exists (select 1 from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
                      where m.growth_group_id = g.id and m.status = 'active' and ua.auth_user_id = v_s_au)
   limit 1;
  if v_gx is not null then
    v_s := pg_temp.j1_err(format('app.save_gc_meeting(%L, null, %L::jsonb, null)', v_gx, '{"meeting_date":"2099-01-06","status":"planned"}'));
    if v_s = 'OK' then raise exception 'FALHOU T8c: supervisor gravou em GC fora do setor dele'; end if;
    v_t8 := v_t8 || '; fora do setor: recusado';
  end if;
  -- líder de OUTRO GC (sem vínculo neste e sem master/pastor) não grava neste
  select ua.auth_user_id into v_o_au from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
    join app.growth_groups g on g.id = m.growth_group_id and g.church_id = (select church_id from app.growth_groups where id = v_gc)
   where m.status = 'active' and m.role_type = 'leader' and m.growth_group_id <> v_gc and ua.auth_user_id <> v_s_au
     and not exists (select 1 from app.growth_group_memberships m2 where m2.growth_group_id = v_gc and m2.person_id = m.person_id and m2.status = 'active')
   limit 1;
  if v_o_au is not null then
    perform pg_temp.j1_as(v_o_au);
    if private.has_active_profile_in_church((select church_id from app.growth_groups where id = v_gc), array['master', 'pastor']) then v_o_au := null; end if;
  end if;
  if v_o_au is not null then
    v_s := pg_temp.j1_err(format('app.save_gc_attendance(%L, %L::jsonb, null)', v_mt, '[]'));
    if v_s = 'OK' then raise exception 'FALHOU T8d: lider de outro GC fez chamada'; end if;
    v_s := pg_temp.j1_err(format('app.v39_save_gc_meeting_summary(%L, %L::jsonb)', v_mt, '{}'));
    if v_s = 'OK' then raise exception 'FALHOU T8e: lider de outro GC gravou valores'; end if;
    v_t8 := v_t8 || '; lider de outro GC: recusado';
  end if;
  -- participante (não líder) do GC continua recusado
  select ua.auth_user_id into v_o_au from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
   where m.growth_group_id = v_gc and m.status = 'active' and m.role_type = 'participant' and ua.auth_user_id <> v_s_au
     and not exists (select 1 from app.growth_group_memberships m3 where m3.growth_group_id = v_gc and m3.person_id = m.person_id
                      and m3.status = 'active' and m3.role_type in ('leader', 'co_leader', 'supervisor'))
     and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                      where upa.church_user_access_id = cua.id and ap.code in ('master', 'pastor', 'supervisor') and upa.valid_until is null)
   limit 1;
  if v_o_au is not null then
    perform pg_temp.j1_as(v_o_au);
    v_s := pg_temp.j1_err(format('app.save_gc_attendance(%L, %L::jsonb, null)', v_mt, '[]'));
    if v_s = 'OK' then raise exception 'FALHOU T8f: participante fez chamada'; end if;
    v_t8 := v_t8 || '; participante: recusado';
  end if;
  -- supervisor do setor SEM perfil supervisor vigente (ex.: virou líder) perde o acesso
  with x as (update app.user_profile_assignments upa set valid_until = greatest(upa.valid_from, now())
    from app.church_user_access cua, app.user_accounts ua, app.access_profiles ap
   where cua.id = upa.church_user_access_id and ua.id = cua.user_account_id and ua.auth_user_id = v_s_au and ap.id = upa.profile_id
     and ap.code = 'supervisor' and cua.church_id = (select church_id from app.growth_groups where id = v_gc) and upa.valid_until is null
   returning upa.id) select array_agg(id) into v_ids from x;
  perform pg_temp.j1_as(v_s_au);
  v_s := pg_temp.j1_err(format('app.save_gc_attendance(%L, %L::jsonb, null)', v_mt, '[]'));
  if v_s = 'OK' then raise exception 'FALHOU T8g: supervisor sem perfil supervisor continuou podendo'; end if;
  perform pg_temp.j1_as(null);
  update app.user_profile_assignments set valid_until = null where id = any (v_ids);   -- volta como estava (o T7 compara)
  v_t8 := v_t8 || '; sem perfil supervisor: recusado';
  -- líder do próprio GC continua podendo
  select ua.auth_user_id into v_gl_au from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
   where m.growth_group_id = v_gc and m.status = 'active' and m.role_type = 'leader' limit 1;
  if v_gl_au is not null then
    perform pg_temp.j1_as(v_gl_au);
    r := app.save_gc_attendance(v_mt, '[]'::jsonb, null);
    v_t8 := v_t8 || '; lider do GC: ok';
  end if;
  perform pg_temp.j1_as(null);
  v_res := v_res || 'T8 ok (' || v_t8 || '); ';

  -- T9 Lar de Vida: supervisor só para pessoas dos GCs do setor dele (antes: igreja toda)
  perform pg_temp.j1_as(v_s_au);
  select count(*) filter (where private.v39_lv_supervisor_can(g.church_id, m.person_id)), count(*) filter (where not private.v39_lv_supervisor_can(g.church_id, m.person_id))
    into v_n, v_lv_fora from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
   where g.church_id = v_lv_ch and m.ended_at is null and m.status <> 'ended';
  if exists (select 1 from app.growth_group_memberships m where m.growth_group_id = v_gc and m.ended_at is null and m.status <> 'ended'
              and not private.v39_lv_supervisor_can(v_lv_ch, m.person_id)) then raise exception 'FALHOU T9a: pessoa do GC do setor ficou de fora'; end if;
  if v_pid9 is not null then
    if private.v39_lv_supervisor_can(v_lv_ch, v_pid9) then raise exception 'FALHOU T9b: pessoa fora do setor contou'; end if;
    v_s := pg_temp.j1_try(format('app.v39_save_life_home(%L, %L::jsonb)', v_lv_ch, jsonb_build_object('id', v_pid9, 'lvStatus', 'andamento', 'aceitaVisita', 'Sim', 'lvDiscipuloId', v_s_ua)));
    if v_s = 'OK' then raise exception 'FALHOU T9c: supervisor liberou Lar de Vida fora do setor'; end if;
  end if;
  if v_pid_in is not null then
    v_in := pg_temp.j1_try(format('app.v39_save_life_home(%L, %L::jsonb)', v_lv_ch, jsonb_build_object('id', v_pid_in, 'gcId', v_gc, 'lvStatus', 'andamento', 'aceitaVisita', 'Sim', 'lvDiscipuloId', v_s_ua)));
    if v_in <> 'OK' then raise exception 'FALHOU T9d: supervisor nao liberou no proprio setor: %', v_in; end if;
  end if;
  perform pg_temp.j1_as(null);
  v_res := v_res || 'T9 ok (vinculos no setor: ' || v_n || '; fora: ' || v_lv_fora || '; ANTES fora do setor: ' || coalesce(v_lv_pre, 'sem pessoa')
        || '; DEPOIS fora do setor: ' || coalesce(left(v_s, 40), 'sem pessoa') || '; dentro do setor: ' || coalesce(v_in, 'sem pessoa') || '); ';

  -- T10 situação do GC: supervisor só no setor dele
  perform pg_temp.j1_as(v_s_au);
  v_st_dentro := pg_temp.j1_try(format('app.v39_set_growth_group_status(%L, %L)', v_gc, 'active'));
  if v_st_dentro <> 'OK' then raise exception 'FALHOU T10a: supervisor nao mudou a situacao do GC do setor: %', v_st_dentro; end if;
  if v_gx10 is not null then
    v_st_fora := pg_temp.j1_try(format('app.v39_set_growth_group_status(%L, %L)', v_gx10, 'active'));
    if v_st_fora = 'OK' then raise exception 'FALHOU T10b: supervisor mudou a situacao de GC fora do setor'; end if;
  end if;
  perform pg_temp.j1_as(v_m_au);
  if private.has_active_profile_in_church(v_lv_ch, array['master', 'pastor']) and v_gx10 is not null then
    v_s := pg_temp.j1_try(format('app.v39_set_growth_group_status(%L, %L)', v_gx10, 'active'));
    if v_s <> 'OK' then raise exception 'FALHOU T10c: master perdeu a situacao do GC: %', v_s; end if;
  end if;
  perform pg_temp.j1_as(null);
  v_res := v_res || 'T10 ok (fora do setor ANTES: ' || coalesce(v_st_pre, 'sem GC') || '; DEPOIS: ' || coalesce(left(v_st_fora, 40), 'sem GC') || '; no setor: ' || v_st_dentro || '); ';

  -- dados para a simulação do menu (estado depois do aplicar)
  for k in select jsonb_object_keys(v_after) loop
    v_sim := v_sim || jsonb_build_object(left(k, 8), jsonb_build_object('prim', v_after->k->'prim', 'antes', v_before->k->'mods', 'depois', v_after->k->'mods',
                                                        'fun', (v_after->k->'fun') - 'manuais' - 'equipe'));
  end loop;

  -- REVERTER (identico ao _reverter, sem begin/commit)
-- JORNADA1-REV-BEGIN
update app.user_profile_assignments set valid_until = greatest(valid_from, now())
 where profile_id = (select id from app.access_profiles where code = 'gc_area') and (valid_until is null or valid_until > now());
update app.access_profiles set is_active = false, updated_at = now() where code = 'gc_area';

drop function if exists app.v39_user_function_set(uuid, uuid, text, boolean, text);
drop function if exists app.v39_user_functions(uuid, uuid);
drop function if exists app.v39_my_functions(uuid);
drop function if exists private.v39_functions_of(uuid, uuid);
drop function if exists private.v39_gc_area_auto(uuid, uuid);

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
-- checagem por nome: volta ao texto de antes do JORNADA_1 (sem olhar validade)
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
 )
$f$;
-- supervisor nos GCs (item 7): volta o texto de antes em cada função
do $s$
declare r record; v_def text; v_novo text;
begin
  for r in select * from (values
    ('app.save_gc_meeting(uuid,uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.update_growth_group(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.save_gc_attendance(uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id,array['leader'])$a$, 'v_m.growth_group_id'),
    ('app.v39_save_gc_meeting_summary(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id, array['leader','co_leader'])$a$, 'v_m.growth_group_id')
  ) t(fn, velho, gc) loop
    v_def := pg_get_functiondef(r.fn);
    v_novo := '(' || r.velho || ' or private.v39_gc_supervisor_can(' || r.gc || '))';
    if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, r.velho); end if;
  end loop;
end $s$;
-- Lar de Vida (item 8): volta o texto de antes
do $lv$
declare v_def text;
  v_velho text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor']);$a$;
  v_novo text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor']) or private.v39_lv_supervisor_can(p_church_id, v_pid); /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, v_velho); end if;
end $lv$;
-- situação do GC (item 9): volta o texto de antes
do $st$
declare v_def text;
  v_velho text := $a$if not private.has_active_profile_in_church(v_church, array['master','pastor','supervisor']) then$a$;
  v_novo text := $a$if not (private.has_active_profile_in_church(v_church, array['master','pastor']) or private.v39_gc_supervisor_can(p_growth_group_id)) then /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_set_growth_group_status(uuid,text)'::regprocedure);
  if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, v_velho); end if;
end $st$;
drop function if exists private.v39_lv_supervisor_can(uuid, uuid);
drop function if exists private.v39_gc_supervisor_can(uuid);
-- JORNADA1-REV-END

  -- T7 reverter
  v_rev := pg_temp.j1_snap();
  d := pg_temp.j1_cmp(v_before, v_rev, 'gc_area', array[v_l_cua], null);   -- o lider usado no T4 fica de fora (atribuicoes de teste)
  if d <> '' then raise exception 'FALHOU T7 (reverter nao voltou): %', left(d, 6000); end if;
  if to_regprocedure('app.v39_user_function_set(uuid,uuid,text,boolean,text)') is not null then raise exception 'FALHOU T7b: funcao ficou'; end if;
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'gc_area'
              where upa.valid_until is null or upa.valid_until > now()) then raise exception 'FALHOU T7c: gc_area continua valendo'; end if;
  if (select jsonb_object_agg(p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)))
        from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'app' and p.prokind = 'f' and p.proname in ('save_gc_meeting', 'update_growth_group', 'save_gc_attendance', 'v39_save_gc_meeting_summary', 'v39_save_life_home', 'v39_set_growth_group_status')) <> v_defs
     or to_regprocedure('private.v39_gc_supervisor_can(uuid)') is not null or to_regprocedure('private.v39_lv_supervisor_can(uuid,uuid)') is not null then raise exception 'FALHOU T7d: funcoes do GC nao voltaram ao texto de antes'; end if;
  perform pg_temp.j1_as(v_s_au);
  v_s := pg_temp.j1_err(format('app.save_gc_meeting(%L, null, %L::jsonb, null)', v_gc, '{"meeting_date":"2099-01-07","status":"planned"}'));
  perform pg_temp.j1_as(null);
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T7e: supervisor continuou podendo depois do reverter (%)', v_s; end if;
  if v_pid9 is not null then
    perform pg_temp.j1_as(v_s_au);
    v_s := pg_temp.j1_try(format('app.v39_save_life_home(%L, %L::jsonb)', v_lv_ch, jsonb_build_object('id', v_pid9, 'lvStatus', 'andamento', 'aceitaVisita', 'Sim', 'lvDiscipuloId', v_s_ua)));
    perform pg_temp.j1_as(null);
    if v_s is distinct from v_lv_pre then raise exception 'FALHOU T7f: Lar de Vida nao voltou ao comportamento de antes (% x %)', v_lv_pre, v_s; end if;
  end if;
  if v_gx10 is not null then
    perform pg_temp.j1_as(v_s_au);
    v_s := pg_temp.j1_try(format('app.v39_set_growth_group_status(%L, %L)', v_gx10, 'active'));
    perform pg_temp.j1_as(null);
    if v_s is distinct from v_st_pre then raise exception 'FALHOU T7g: situacao do GC nao voltou ao comportamento de antes (% x %)', v_st_pre, v_s; end if;
  end if;
  v_res := v_res || 'T7 ok (REVERTER ok)';

  raise exception 'TESTE JORNADA_1 CONCLUIDO (nada foi gravado): % | SIM=%', v_res, v_sim;
end
$t$;
