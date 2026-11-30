-- =====================================================================
-- PERFIS_2B · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   T1 pessoa incluída à mão na equipe do Kids: ganha e perde "Professor · Kids" -> continua na equipe
--   T2 pessoa fora da equipe: ganha "Professor · Kids" (entra pelo perfil) e perde -> sai da equipe (encerrada, não apagada)
--   T3 REVERTER: volta o comportamento do PERFIS_2 (tirar o último perfil tira da equipe também quem entrou à mão; usa Músico,
--      porque dentro da mesma transação now() é o mesmo instante)
-- =====================================================================
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_kids uuid; v_m_au uuid; v_m_ua uuid; v_a_ua uuid; v_a_p uuid; v_b_ua uuid; v_b_p uuid; v_res text := '';
begin
  create function pg_temp.p2b_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  select ua.id, ua.auth_user_id into v_m_ua, v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  select id into v_kids from app.ministries where church_id = v_ch and status = 'active' order by created_at limit 1;
  select ua.id, ua.person_id into v_a_ua, v_a_p from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where ua.status = 'active' and ua.id <> v_m_ua and ua.person_id is not null
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_kids and mm.person_id = ua.person_id and mm.status in ('requested', 'active', 'paused'))
     and not exists (select 1 from app.ministries m where m.id = v_kids and ua.person_id in (m.leader_person_id, m.assistant_person_id))
   order by ua.created_at limit 1;
  select ua.id, ua.person_id into v_b_ua, v_b_p from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where ua.status = 'active' and ua.id not in (v_m_ua, v_a_ua) and ua.person_id is not null and ua.person_id <> v_a_p
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_kids and mm.person_id = ua.person_id and mm.status in ('requested', 'active', 'paused'))
     and not exists (select 1 from app.ministries m where m.id = v_kids and ua.person_id in (m.leader_person_id, m.assistant_person_id))
   order by ua.created_at limit 1;
  if v_m_au is null or v_kids is null or v_a_ua is null or v_b_ua is null then raise exception 'FALHOU pre: faltam pessoas para testar'; end if;

  -- APLICAR (identico ao _aplicar, sem begin/commit)
-- PERFIS2B-BODY-BEGIN
do $g$
begin
  if to_regprocedure('private.v39_profile_unassign(uuid,uuid,uuid,uuid,text)') is null then
    raise exception 'PERFIS_2B ABORTADO: PERFIS_2 nao aplicado. Nada foi alterado.';
  end if;
end $g$;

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
      -- PERFIS_2B: só sai da equipe junto com o último perfil quem entrou na equipe pelo perfil
      if coalesce(mm.notes, '') like 'Entrou pelo perfil %'
         and not exists (select 1 from app.user_profile_assignments where church_user_access_id = p_cua and ministry_id = p_ministry_id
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
-- PERFIS2B-BODY-END

  perform pg_temp.p2b_as(v_m_au);
  -- T1 incluída à mão
  perform app.v39_min_member_set(v_ch, jsonb_build_object('ministerioId', v_kids, 'pessoaId', v_a_p, 'tipo', 'volunteer', 'funcoes', '[]'::jsonb, 'status', 'active'));
  perform app.v39_user_profile_set(v_ch, v_a_ua, 'teacher', v_kids, true, 'teste PERFIS_2B');
  perform app.v39_user_profile_set(v_ch, v_a_ua, 'teacher', v_kids, false, 'teste PERFIS_2B tirar');
  if not exists (select 1 from app.ministry_memberships where ministry_id = v_kids and person_id = v_a_p and status = 'active') then
    raise exception 'FALHOU T1: quem entrou a mao saiu da equipe ao perder o perfil'; end if;
  v_res := v_res || 'T1 ok (incluida a mao continua na equipe); ';
  -- T2 entrou pelo perfil
  perform app.v39_user_profile_set(v_ch, v_b_ua, 'teacher', v_kids, true, 'teste PERFIS_2B');
  if not exists (select 1 from app.ministry_memberships where ministry_id = v_kids and person_id = v_b_p and status = 'active' and notes like 'Entrou pelo perfil %') then
    raise exception 'FALHOU T2a: nao entrou pelo perfil'; end if;
  perform app.v39_user_profile_set(v_ch, v_b_ua, 'teacher', v_kids, false, 'teste PERFIS_2B tirar');
  if not exists (select 1 from app.ministry_memberships where ministry_id = v_kids and person_id = v_b_p and status = 'ended') then
    raise exception 'FALHOU T2b: quem entrou pelo perfil nao saiu da equipe'; end if;
  v_res := v_res || 'T2 ok (entrou pelo perfil sai junto, encerrada); ';
  perform pg_temp.p2b_as(null);

  -- REVERTER (identico ao _reverter, sem begin/commit)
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

  perform pg_temp.p2b_as(v_m_au);
  perform app.v39_user_profile_set(v_ch, v_a_ua, 'musician', v_kids, true, 'teste PERFIS_2B rev');
  perform app.v39_user_profile_set(v_ch, v_a_ua, 'musician', v_kids, false, 'teste PERFIS_2B rev tirar');
  if not exists (select 1 from app.ministry_memberships where ministry_id = v_kids and person_id = v_a_p and status = 'ended') then
    raise exception 'FALHOU T3: reverter nao voltou o comportamento do PERFIS_2'; end if;
  perform pg_temp.p2b_as(null);
  v_res := v_res || 'T3 ok (REVERTER ok)';
  raise exception 'TESTE PERFIS_2B CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
