-- =====================================================================
-- PERFIS_1 · Perfis (visões) por ministério e por função · REVERTER
-- Volta as funções alteradas para a definição guardada em private.v39_perfis1_backup (feita pelo _aplicar),
-- tira as funções novas e INATIVA os perfis de ministério/função (não apaga).
-- Mantém (sem efeito) as colunas novas, a tabela app.access_profile_signup e o ministério/função informado nos pedidos:
-- nada é apagado e o _aplicar pode ser rodado de novo depois.
-- A equipe dos ministérios não muda (quem entrou pela aprovação continua na equipe).
-- =====================================================================
begin;

-- PERFIS1-REVERTER-BEGIN
do $r$
declare b record; v_n integer := 0;
begin
  if to_regclass('private.v39_perfis1_backup') is null then
    raise exception 'PERFIS_1 REVERTER ABORTADO: copia das funcoes (private.v39_perfis1_backup) nao existe. Nada foi alterado.';
  end if;
  for b in select fn, def from private.v39_perfis1_backup loop
    execute b.def; v_n := v_n + 1;
  end loop;
  if v_n < 9 then
    raise exception 'PERFIS_1 REVERTER ABORTADO: copia incompleta (% funcoes). Nada foi alterado.', v_n;
  end if;
end $r$;

update app.access_profiles set is_active = false, updated_at = now() where kind <> 'system' and is_active;
update app.access_profiles set is_active = true, updated_at = now(),
       description = nullif(replace(description, ' [PERFIS_1: inativado, duplicado de secretary]', ''), '')
 where code = 'secretariat' and description like '%[PERFIS_1: inativado%';

drop function if exists app.v39_access_approve(uuid, uuid, text, uuid, uuid, text, text, uuid);
drop function if exists app.edge_create_access_request_with_consent_v2(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, text);
drop function if exists app.edge_signup_profiles(uuid);
drop function if exists app.v39_profile_signup_set(uuid, text, jsonb);
drop function if exists app.v39_profile_set_active(uuid, text, boolean, text);
drop function if exists app.v39_profile_ministry_save(uuid, jsonb);
drop function if exists app.v39_profiles_admin(uuid);
drop function if exists private.v39_signup_extra_apply(uuid, uuid, text);
drop function if exists private.v39_perfis_audit(uuid, text, app.access_profiles, text, jsonb);
drop function if exists private.v39_perfis_need_master(uuid);
drop function if exists private.v39_min_profile_people(uuid);
drop function if exists private.v39_min_profile_ids(uuid, uuid);
-- PERFIS1-REVERTER-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 0 from pg_proc where proname in ('v39_profiles_admin','v39_profile_ministry_save','v39_profile_set_active','v39_profile_signup_set',
                                                      'v39_access_approve','edge_signup_profiles','edge_create_access_request_with_consent_v2',
                                                      'v39_min_profile_ids','v39_min_profile_people','v39_perfis_need_master')) as funcoes_novas_removidas,
  (select pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) not like '%PERFIS_1%') as has_permission_original,
  (select count(*) = 0 from app.access_profiles where kind <> 'system' and is_active) as perfis_de_equipe_inativos;
