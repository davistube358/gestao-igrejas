-- ATEND_PERM_1 — reverter (volta ao acesso pelo nível Pastor e pela Secretaria; nada é apagado)
-- Encerra os adicionais do Atendimento (com histórico), religa os padrões de antes e desativa os dois módulos.
do $r$
begin
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_removed', cua.church_id, cua.id, cua.user_account_id, null, 'ATEND_PERM_1 revertido', jsonb_build_object('profile', ap.code, 'secundario', true, 'origem', 'ATEND_PERM_1_reverter')
    from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.church_id is null and ap.code in ('atend_attendant', 'atend_manager')
    join app.church_user_access cua on cua.id = upa.church_user_access_id
   where upa.valid_until is null or upa.valid_until > now();
  update app.user_profile_assignments set valid_until = now()
   where profile_id in (select id from app.access_profiles where church_id is null and code in ('atend_attendant', 'atend_manager'))
     and (valid_until is null or valid_until > now());
  update app.level_permission_defaults set allowed = true, reason = 'ATEND_PERM_1 revertido', updated_at = now()
   where reason = 'ATEND_PERM_1: Atendimento só pelos adicionais';
  update app.level_modules set enabled = true, updated_at = now() where church_id is null and level_code = 'pastor' and module_code = 'atendimento';
  update app.access_modules set is_active = false where code in ('atend_attendant', 'atend_manager');
  update app.access_profiles set is_active = false, updated_at = now() where church_id is null and code in ('atend_attendant', 'atend_manager');
  update app.access_modules set description = 'Conversas do WhatsApp da igreja com IA e equipe' where code = 'atendimento';
end $r$;
