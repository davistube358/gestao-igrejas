-- =====================================================================
-- PERFIS_2C · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   T1 equivalência: para cada acesso ativo, v39_my_functions antes x depois é igual, tirando a chave nova 'modulosPorPerfil'
--   T2 perfil Recepção com "Visualizar cultos" e "Consultar pessoas" (marcado só no teste): quem tem Recepção recebe
--      modulosPorPerfil = Recepção -> worship, people; quem não tem não recebe
--   T3 REVERTER: a chave some e o resto continua igual
-- =====================================================================
do $t$
declare r record; v_antes jsonb := '{}'; v_depois jsonb := '{}'; v_rev jsonb := '{}'; k text; d text := ''; v_res text := ''; v_kids_au uuid; v_ch uuid; x jsonb; v_rec uuid;
begin
  create function pg_temp.p2c_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.p2c_snap() returns jsonb language plpgsql as $x$
  declare r record; v jsonb := '{}';
  begin
    for r in select ua.auth_user_id au, cua.church_id ch, cua.id cua from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
              where cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null loop
      perform pg_temp.p2c_as(r.au);
      v := v || jsonb_build_object(r.cua::text, app.v39_my_functions(r.ch));
    end loop;
    perform pg_temp.p2c_as(null);
    return v;
  end $x$;
  v_antes := pg_temp.p2c_snap();

  -- APLICAR (identico ao _aplicar, sem begin/commit)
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

  -- T1
  v_depois := pg_temp.p2c_snap();
  for k in select jsonb_object_keys(v_antes) loop
    if (v_antes->k) <> ((v_depois->k) - 'modulosPorPerfil') then d := d || k || '; '; end if;
    if not (v_depois->k->>'ok')::boolean = false and jsonb_typeof(v_depois->k->'modulosPorPerfil') <> 'array' then d := d || k || ' sem chave; '; end if;
  end loop;
  if d <> '' then raise exception 'FALHOU T1: %', left(d, 3000); end if;
  v_res := v_res || 'T1 ok (' || (select count(*) from jsonb_object_keys(v_antes)) || ' acessos iguais fora a chave nova); ';

  -- T2
  select id into v_rec from app.access_profiles where code = 'reception';
  insert into app.profile_permissions (profile_id, permission_id, effect)
  select v_rec, p.id, 'allow' from app.permissions p where p.code in ('worship.view', 'people.view')
     and not exists (select 1 from app.profile_permissions pp where pp.profile_id = v_rec and pp.permission_id = p.id);
  select ua.auth_user_id, cua.church_id into v_kids_au, v_ch from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id where ua.username = 'teste.kids2';
  if v_kids_au is not null then
    perform pg_temp.p2c_as(v_kids_au); x := app.v39_my_functions(v_ch); perform pg_temp.p2c_as(null);
    if not exists (select 1 from jsonb_array_elements(x->'modulosPorPerfil') e where e->>'code' = 'reception' and e->'modulos' ? 'worship' and e->'modulos' ? 'people') then
      raise exception 'FALHOU T2: %', x->'modulosPorPerfil'; end if;
    v_res := v_res || 'T2 ok (teste.kids2: ' || (x->'modulosPorPerfil')::text || '); ';
  else v_res := v_res || 'T2 pulado (sem teste.kids2); '; end if;
  for r in select ua.auth_user_id au, cua.church_id ch from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
            where cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null
              and not exists (select 1 from app.user_profile_assignments upa where upa.church_user_access_id = cua.id and upa.profile_id = v_rec and (upa.valid_until is null or upa.valid_until > now())) loop
    perform pg_temp.p2c_as(r.au); x := app.v39_my_functions(r.ch); perform pg_temp.p2c_as(null);
    if exists (select 1 from jsonb_array_elements(coalesce(x->'modulosPorPerfil', '[]')) e where e->>'code' = 'reception') then raise exception 'FALHOU T2b: quem nao tem Recepcao recebeu'; end if;
  end loop;

  -- REVERTER (identico ao _reverter, sem begin/commit)
-- PERFIS2C-REV-BEGIN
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
-- PERFIS2C-REV-END

  -- T3
  v_rev := pg_temp.p2c_snap();
  if v_rev <> v_antes then raise exception 'FALHOU T3: reverter nao voltou'; end if;
  v_res := v_res || 'T3 ok (REVERTER ok)';
  raise exception 'TESTE PERFIS_2C CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
