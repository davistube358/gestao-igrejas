-- =====================================================================
-- PERFIS_2 · REVERTER (nada é apagado)
-- Volta as RPCs ao texto do JORNADA_1 (no ar antes do PERFIS_2), desfaz a migração (perfil volta a ser o principal),
-- encerra as atribuições dos perfis novos e de escopo de ministério, inativa o nível Voluntário e os perfis novos e
-- reativa as visões do PERFIS_1 inativadas. Ficam (sem efeito): colunas level_order/scope_mode/ministry_id, a tabela
-- access_request_profiles e o índice único com ministério. Participações em equipe criadas pelos perfis ficam como estão
-- (o líder do ministério decide; o histórico registra a origem PERFIS_2).
-- =====================================================================
begin;

-- PERFIS2-REV-BEGIN
-- desfaz a migração: nível Voluntário sai, o perfil volta a ser o principal
do $rv$
declare a record; v_nivel uuid := (select id from app.access_profiles where code = 'volunteer_level'); v_prof uuid;
begin
  for a in select h.church_user_access_id cua, h.church_id, h.user_account_id, h.metadata->>'de' de
             from app.access_history h where h.metadata->>'origem' = 'PERFIS_2' and coalesce((h.metadata->>'migracao')::boolean, false)
  loop
    v_prof := (select id from app.access_profiles where code = a.de);
    if exists (select 1 from app.user_profile_assignments where church_user_access_id = a.cua and profile_id = v_nivel and is_primary and valid_until is null) then
      update app.user_profile_assignments set valid_until = greatest(valid_from, now())
       where church_user_access_id = a.cua and profile_id = v_nivel and is_primary and valid_until is null;
      -- a mesma atribuição criada na migração volta a ser a principal (sem criar outra)
      update app.user_profile_assignments set is_primary = true, assignment_reason = 'PERFIS_2 revertido: o perfil volta a ser o principal'
       where church_user_access_id = a.cua and profile_id = v_prof and not is_primary and ministry_id is null and (valid_until is null or valid_until > now())
         and assignment_reason = 'PERFIS_2: migração — era o perfil principal';
      insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
      values ('profile_assigned', a.church_id, a.cua, a.user_account_id, null, 'PERFIS_2 revertido', jsonb_build_object('perfil', a.de, 'origem', 'PERFIS_2_REVERTER'));
    end if;
  end loop;
end $rv$;
-- quem ainda tiver o nível Voluntário como principal (dado depois do PERFIS_2) vira Discípulo
update app.user_profile_assignments set valid_until = greatest(valid_from, now())
 where profile_id = (select id from app.access_profiles where code = 'volunteer_level') and (valid_until is null or valid_until > now())
   and not is_primary;
do $rv2$
declare a record;
begin
  for a in select church_user_access_id cua from app.user_profile_assignments
            where profile_id = (select id from app.access_profiles where code = 'volunteer_level') and is_primary and valid_until is null
  loop
    update app.user_profile_assignments set valid_until = greatest(valid_from, now())
     where church_user_access_id = a.cua and is_primary and valid_until is null;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assignment_reason)
    values (a.cua, (select id from app.access_profiles where code = 'disciple'), true, now(), 'PERFIS_2 revertido: nível Voluntário vira Discípulo');
  end loop;
end $rv2$;
-- perfis novos e atribuições com escopo de ministério: encerradas
update app.user_profile_assignments set valid_until = greatest(valid_from, now())
 where (ministry_id is not null or profile_id in (select id from app.access_profiles where code in ('ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession') or kind = 'church'))
   and (valid_until is null or valid_until > now());
update app.access_profiles set is_active = false, updated_at = now()
 where code in ('volunteer_level', 'ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession') or kind = 'church';
update app.access_profile_signup s set show_in_signup = false, updated_at = now()
  from app.access_profiles ap where ap.id = s.profile_id and ap.code in ('volunteer_level', 'ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession');
-- visões do PERFIS_1 inativadas pelo PERFIS_2: voltam
update app.access_profile_signup s set show_in_signup = true, updated_at = now()
  from app.access_profiles ap where ap.id = s.profile_id and ap.description like '%[PERFIS_2: inativada; use perfil + ministério]%';
update app.access_profiles set is_active = true, updated_at = now(),
       description = nullif(replace(description, ' [PERFIS_2: inativada; use perfil + ministério]', ''), '')
 where description like '%[PERFIS_2: inativada; use perfil + ministério]%';
-- nomes e lista do perfil principal como no JORNADA_1
update app.access_profiles set name = 'GC e Lar de Vida', updated_at = now(),
       description = 'Função (JORNADA_1): abre a liderança do GC e do Lar de Vida para a jornada da pessoa (líder: o GC dele; supervisor: o setor). Automática para quem lidera ou supervisiona GC/setor. Sem permissões próprias: o alcance vem do vínculo com o GC.'
 where code = 'gc_area';
update app.access_profiles set primary_allowed = true where role_group = 'funcao' and kind = 'system' and code not in ('gc_area', 'ministry_leader', 'musician', 'teacher', 'reception', 'media', 'intercession');

drop function if exists app.v39_access_approve_v2(uuid, uuid, text, uuid, uuid, text, text, jsonb);
drop function if exists app.v39_access_request_profiles(uuid);
drop function if exists app.v39_ministry_team_profiles(uuid, uuid);
drop function if exists app.edge_create_access_request_with_consent_v3(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb);
drop function if exists app.v39_profile_custom_save(uuid, jsonb);
drop function if exists private.v39_signup_profiles_apply(uuid, uuid, jsonb);

create or replace function app.edge_signup_profiles(p_church_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, app as $f$
  select jsonb_build_object( 'principais', coalesce(( select jsonb_agg(jsonb_build_object('codigo', coalesce(s.legacy_code, ap.code), 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name)) from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id where s.church_id = p_church_id and s.show_in_signup and ap.kind = 'system' and ap.is_active and ap.code <> 'master'), '[]'::jsonb), 'ministerios', coalesce(( select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text) order by s.sort_order, coalesce(s.label, ap.name)) from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id join app.ministries m on m.id = ap.ministry_id and m.status = 'active' where s.church_id = p_church_id and s.show_in_signup and ap.kind <> 'system' and ap.is_active and ap.church_id = p_church_id), '[]'::jsonb))
$f$;
-- RPCs como no JORNADA_1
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
drop function if exists app.v39_user_profile_set(uuid, uuid, text, uuid, boolean, text);
drop function if exists private.v39_profile_assign(uuid, uuid, uuid, uuid, text);
drop function if exists private.v39_profile_unassign(uuid, uuid, uuid, uuid, text);
drop function if exists private.v39_profile_scope_check(uuid, app.access_profiles, uuid);
-- PERFIS2-REV-END

commit;
