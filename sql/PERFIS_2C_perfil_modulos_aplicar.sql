-- =====================================================================
-- PERFIS_2C · Módulos que cada perfil libera (menu do app) · APLICAR
-- 29/11/2026 · pedido do Diogo: "a ideia é que Recepção abra, por exemplo, o cadastro de visitantes ou os cultos".
-- private.v39_functions_of (usada por v39_my_functions e v39_user_functions) passa a devolver 'modulosPorPerfil':
--   para cada perfil somado da pessoa, os módulos em que o perfil tem permissão (profile_permissions allow).
-- O app (PERFIS-3) abre no menu os módulos dos perfis NOVOS (Recepção, Músico, perfis da igreja...). Os perfis antigos
-- (Secretaria, Tesouraria, Voluntário...) continuam pela regra de antes. Não muda permissões, has_permission nem o banco de acessos:
-- só informa ao app. Perfil novo sem permissão marcada: nada muda.
-- VALIDACAO: PERFIS_2C_perfil_modulos_teste_rollback.sql · Reverter: PERFIS_2C_perfil_modulos_reverter.sql
-- =====================================================================
begin;

-- PERFIS2C-BODY-BEGIN
do $g$
begin
  if to_regprocedure('app.v39_user_profile_set(uuid,uuid,text,uuid,boolean,text)') is null then
    raise exception 'PERFIS_2C ABORTADO: PERFIS_2 nao aplicado. Nada foi alterado.';
  end if;
end $g$;

create or replace function private.v39_functions_of(p_church_id uuid, p_cua uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  with ac as (select cua.id, ua.person_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
               where cua.id = p_cua and cua.church_id = p_church_id),
  prim as (select ap.code, ap.name, ap.role_group, ap.level_order from ac join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id
            where upa.is_primary and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now())
            order by upa.valid_from desc limit 1),
  man as (select ap.id pid, ap.code, ap.name, ap.scope_mode, upa.valid_from, upa.assignment_reason, upa.ministry_id, m.name ministry_name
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
    'modulosPorPerfil', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'modulos', z.mods) order by z.code)
                                   from (select man.code, jsonb_agg(distinct p.module_code) mods from man
                                           join app.profile_permissions pp on pp.profile_id = man.pid and coalesce(pp.effect, 'allow') = 'allow'
                                           join app.permissions p on p.id = pp.permission_id and p.is_active
                                          group by man.code) z), '[]'::jsonb),
    'gcAuto', (select v from gca),
    'gcArea', (select v from gca) or exists (select 1 from man where code = 'gc_area'),
    'funcoes', coalesce((select jsonb_agg(distinct c) from (select code c from man union select code from eqp
                           union select 'gc_area' where (select v from gca)) z), '[]'::jsonb))
$f$;
-- PERFIS2C-BODY-END

commit;

-- VERIFICACAO (deve dar true)
select pg_get_functiondef('private.v39_functions_of(uuid,uuid)'::regprocedure) like '%modulosPorPerfil%' as perfis_2c;
