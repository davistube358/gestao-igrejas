-- PERFIS_FIM_C_aplicar (04/12/2026): retira o perfil "Líder de ministério" (ministry_leader).
-- Decisão do Diogo (04/12/2026): o perfil não dá nenhuma permissão, ninguém o tem e nenhuma regra o usa; quem manda no
-- ministério é o líder/auxiliar do cadastro do ministério e a equipe. Com ele inativo, o botão "Perfis" da Equipe fica sem o que
-- oferecer (front MIN-16 esconde o botão).
-- Como fica: app.access_profiles ministry_leader: is_active = false, com o motivo na descrição. Nenhuma função muda
-- (v39_ministry_team_profiles e v39_user_function* só listam perfis ativos; v39_user_profile_set recusa perfil inativo).
-- Nada é apagado. Reverter: sql/PERFIS_FIM_C_reverter.sql.

begin;

do $a$
declare v_n int;
begin
  if not exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and is_active) then
    raise exception 'PERFIS_FIM_C já está aplicado (ou o perfil não existe)';
  end if;
  select count(*) into v_n from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where ap.church_id is null and ap.code = 'ministry_leader' and (upa.valid_until is null or upa.valid_until > now());
  if v_n > 0 then raise exception 'PERFIS_FIM_C: % pessoa(s) com Líder de ministério; conferir antes', v_n; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
              where ap.church_id is null and ap.code = 'ministry_leader') then
    raise exception 'PERFIS_FIM_C: Líder de ministério tem permissão; conferir antes';
  end if;

  update app.access_profiles set is_active = false,
         description = left(coalesce(description, '') || ' [Inativado na PERFIS_FIM_C (04/12/2026): quem manda no ministério é o líder/auxiliar do cadastro e a equipe.]', 500)
   where church_id is null and code = 'ministry_leader';
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select not exists (select 1 from app.access_profiles where code = 'ministry_leader' and is_active) as lider_ministerio_inativo,
       not exists (select 1 from app.access_profiles where church_id is null and role_group = 'funcao' and is_active and scope_mode in ('ministry', 'both')) as sem_perfil_de_ministerio;
