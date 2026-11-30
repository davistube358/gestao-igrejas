-- =====================================================================
-- PERFIS_2B · REVERTER (volta private.v39_profile_unassign ao texto do PERFIS_2: tirar o último perfil do ministério
-- encerra a participação na equipe, de qualquer pessoa). Nada é apagado.
-- =====================================================================
begin;

-- PERFIS2B-REV-BEGIN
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
revoke all on function private.v39_profile_unassign(uuid, uuid, uuid, uuid, text) from public;
-- PERFIS2B-REV-END

commit;
