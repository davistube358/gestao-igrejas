-- PERFIS_FIM_B_reverter (04/12/2026): desfaz a PERFIS_FIM_B.
-- Volta as 7 funções para as cópias em private.perfis_fim_b_backup, reativa Músico, Professor, Mídia e Intercessão e os perfis padrão
-- do ministério, e reabre as atribuições encerradas (registrando em access_history com motivo; o histórico do encerramento fica).
-- Rodar antes de qualquer reverter da INST_PERM_1.

begin;

do $r$
declare r record; v_mot text := 'PERFIS_FIM_B_reverter: atribuição reaberta (reversão da PERFIS_FIM_B)';
begin
  if to_regclass('private.perfis_fim_b_backup') is null then raise exception 'PERFIS_FIM_B não está aplicado'; end if;
  if (select count(*) from private.perfis_fim_b_backup where fname like '%(%') <> 7 then raise exception 'PERFIS_FIM_B_reverter: cópia incompleta'; end if;

  -- 1. funções como eram
  for r in select * from private.perfis_fim_b_backup where fname like '%(%' order by fname loop
    execute r.def;
  end loop;

  -- 2. perfis e perfis padrão do ministério
  update app.access_profiles set is_active = true,
         description = nullif(replace(coalesce(description, ''), ' [Inativado na PERFIS_FIM_B (04/12/2026): o acesso vem da equipe do ministério.]', ''), '')
   where church_id is null and code in (select jsonb_array_elements_text((select def::jsonb from private.perfis_fim_b_backup where fname = 'profiles')));
  update app.ministry_default_profiles set is_active = true
   where id in (select (jsonb_array_elements_text((select def::jsonb from private.perfis_fim_b_backup where fname = 'ministry_default_profiles')))::uuid);

  -- 3. atribuições reabertas (só as que a PERFIS_FIM_B encerrou e ninguém mexeu depois)
  create temp table t_vol on commit drop as
  select (e->>'id')::uuid id, nullif(e->>'valid_until', '')::timestamptz valid_until
    from jsonb_array_elements((select def::jsonb from private.perfis_fim_b_backup where fname = 'assignments')) e;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_assigned', cua.church_id, cua.id, cua.user_account_id, null, v_mot, jsonb_build_object('profile', ap.code, 'assignment_id', upa.id, 'origem', 'PERFIS_FIM_B_reverter')
    from t_vol t join app.user_profile_assignments upa on upa.id = t.id
    join app.access_profiles ap on ap.id = upa.profile_id join app.church_user_access cua on cua.id = upa.church_user_access_id
   where upa.valid_until >= (select min(saved_at) from private.perfis_fim_b_backup);
  update app.user_profile_assignments upa set valid_until = t.valid_until
    from t_vol t where t.id = upa.id and upa.valid_until >= (select min(saved_at) from private.perfis_fim_b_backup);

  drop table private.perfis_fim_b_backup;
  drop table t_vol;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_profiles where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active) = 4 as perfis_ativos,
       pg_get_functiondef('app.v39_set_profile_permissions(uuid,text,jsonb,text)'::regprocedure) not like '%PERFIS_FIM_B%' as tela_antiga_como_antes,
       to_regclass('private.perfis_fim_b_backup') is null as copia_removida;
