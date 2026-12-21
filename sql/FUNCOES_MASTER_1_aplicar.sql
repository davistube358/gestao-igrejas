-- =====================================================================
-- FUNCOES_MASTER_1 · APLICAR
-- O Master informa que também exerce outras funções (Discípulo, Lar de Vida, módulos adicionais)
-- sem perder o nível Master. Nada é apagado: desmarcar encerra a atribuição (valid_until).
-- Reverter: drop function app.v39_my_funcoes_get(uuid), app.v39_my_funcoes_set(uuid, text[]);
--           recriar private.msg_group_spec_people sem o trecho "disciple" secundário.
-- =====================================================================
begin;
-- 1) lê as funções que o próprio master informa além do nível
create or replace function app.v39_my_funcoes_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id(); v_cua uuid; v_pid uuid;
begin
  if v_me is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  v_cua := app.v39_cua_ativo(p_church_id, v_me);
  if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'Usuario sem acesso a esta igreja'); end if;
  select person_id into v_pid from app.user_accounts where id = v_me;
  return jsonb_build_object('ok', true,
    'gcs', coalesce((select jsonb_agg(g.name order by g.name) from app.growth_group_memberships m
                       join app.growth_groups g on g.id = m.growth_group_id and g.church_id = p_church_id
                      where m.person_id = v_pid and m.role_type = 'participant' and m.status = 'active' and m.ended_at is null), '[]'::jsonb),
    'funcoes', (select jsonb_agg(jsonb_build_object('code', ap.code, 'nome', ap.name, 'ativo',
                    exists (select 1 from app.user_profile_assignments a where a.church_user_access_id = v_cua and a.profile_id = ap.id
                             and (a.valid_until is null or a.valid_until > now())))
                  order by array_position(array['disciple','life_home_volunteer']::text[] || private.v39_adicionais(), ap.code))
                  from app.access_profiles ap
                 where ap.church_id is null and ap.is_active
                   and ap.code = any (array['disciple','life_home_volunteer']::text[] || private.v39_adicionais())));
end $f$;

-- 2) grava a seleção completa: soma o que foi marcado e encerra (não apaga) o que foi desmarcado; o nível Master não muda
create or replace function app.v39_my_funcoes_set(p_church_id uuid, p_codes text[])
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id(); v_cua uuid; r record; v_tem boolean; v_quer boolean;
        v_codes text[] := coalesce(p_codes, '{}'::text[]);
        v_ok text[] := array['disciple','life_home_volunteer']::text[] || private.v39_adicionais();
        v_motivo constant text := 'Funcao informada pelo proprio usuario';
begin
  if v_me is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  select c.id into v_cua from app.church_user_access c
   where c.id = app.v39_cua_ativo(p_church_id, v_me) for update;
  if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'Usuario sem acesso a esta igreja'); end if;
  if exists (select 1 from unnest(v_codes) x where x <> all (v_ok)) then
    perform app.raise_domain_error('FUNCTION_NOT_AVAILABLE', 'Funcao indisponivel');
  end if;

  for r in select ap.id, ap.code from app.access_profiles ap where ap.church_id is null and ap.is_active and ap.code = any (v_ok) loop
    v_tem := exists (select 1 from app.user_profile_assignments a where a.church_user_access_id = v_cua and a.profile_id = r.id
                      and (a.valid_until is null or a.valid_until > now()));
    v_quer := r.code = any (v_codes);
    if v_tem = v_quer then continue; end if;
    if v_quer and r.code = 'disciple' then   -- discípulo é nível: entra como função secundária (o nível continua Master)
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
      values (v_cua, r.id, false, now(), v_me, v_motivo);
    elsif v_quer then
      perform private.v39_profile_assign(v_cua, r.id, null::uuid, v_me, v_motivo);
    else
      update app.user_profile_assignments set valid_until = greatest(valid_from, now())
       where church_user_access_id = v_cua and profile_id = r.id and not is_primary and (valid_until is null or valid_until > now());
      if not found then continue; end if;
    end if;
    insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
    values (case when v_quer then 'profile_assigned' else 'profile_removed' end, p_church_id, v_cua, v_me, v_me, v_motivo,
            jsonb_build_object('profile', r.code, 'secundario', true, 'origem', 'FUNCOES_MASTER_1'));
    perform private.v39_audit_log(p_church_id, 'authorization', case when v_quer then 'user_function_added' else 'user_function_removed' end,
            'app', 'user_profile_assignments', v_cua::text, null, 'standard', 'success', v_motivo,
            jsonb_build_object('user_account_id', v_me, 'profile', r.code));
  end loop;
  return app.v39_my_funcoes_get(p_church_id);
end $f$;

revoke all on function app.v39_my_funcoes_get(uuid) from public, anon;
revoke all on function app.v39_my_funcoes_set(uuid, text[]) from public, anon;
grant execute on function app.v39_my_funcoes_get(uuid) to authenticated;
grant execute on function app.v39_my_funcoes_set(uuid, text[]) to authenticated;

-- 3) envios e grupos por nível: quem informou que também é discípulo entra no público "Discípulo"
create or replace function private.msg_group_spec_people(p_church_id uuid, p_kind text, p_levels text[], p_vis boolean, p_people uuid[])
returns setof uuid language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select cp.person_id
    from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = p_church_id and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and cp.status not in ('closed','transferred','inactive')
     and case p_kind
           when 'pessoas' then cp.person_id = any(p_people)
           when 'niveis' then (p_vis or cp.status <> 'visiting')
                and (coalesce(private.v39_nivel_usuario(p_church_id, cp.person_id), cp.level_code, '_sem') = any(p_levels)
                  or ('disciple' = any(p_levels) and exists (
                        select 1 from app.user_accounts ua
                          join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
                               and cua.status in ('active','suspended') and (cua.ended_at is null or cua.ended_at > now())
                          join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and not upa.is_primary
                               and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
                          join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'disciple'
                         where ua.person_id = cp.person_id)))
           else false end
$f$;

notify pgrst, 'reload schema';
commit;
