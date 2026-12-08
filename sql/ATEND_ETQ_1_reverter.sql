-- ATEND_ETQ_1_reverter: volta atend_points_mode ao formato da ATEND_WA_3 (sem 'canal' e 'nomes'). Não mexe em dados.
begin;
create or replace function app.atend_points_mode(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  if app.current_user_account_id() is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a igreja'); end if;
  return jsonb_build_object(
    'pausada', coalesce((select auto_paused from app.atend_settings where church_id = p_church_id), false),
    'pontos', coalesce((select jsonb_object_agg(c.code, coalesce(a.mode, 'manual'))
                          from app.atend_automation_catalog c
                          left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
                         where c.is_active and c.listed), '{}'::jsonb));
end $f$;
commit;
