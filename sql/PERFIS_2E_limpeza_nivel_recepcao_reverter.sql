-- =====================================================================
-- PERFIS_2E · REVERTER: devolve ao nível Voluntário e à Recepção as permissões retiradas (do registro app.access_profile_revoke_log,
-- com o efeito e a data original). O registro fica.
-- =====================================================================
begin;

-- PERFIS2E-REV-BEGIN
insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization, created_at, created_by)
select r.profile_id, r.permission_id, coalesce(r.effect, 'allow'), coalesce(r.requires_additional_authorization, false), coalesce(r.original_created_at, now()), r.original_created_by
  from app.access_profile_revoke_log r
 where r.migration = 'PERFIS_2E'
   and not exists (select 1 from app.profile_permissions pp where pp.profile_id = r.profile_id and pp.permission_id = r.permission_id);
-- PERFIS2E-REV-END

commit;
