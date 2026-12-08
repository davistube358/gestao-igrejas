  -- ATEND_ETQ_1: a etiqueta "Envio automático ligado" nos módulos precisa saber se o número da igreja está enviando de fato
  -- (fila ligada, número conectado, sem pausa) e o nome de cada ponto. As chaves antigas (pausada, pontos) continuam iguais.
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
                           where c.is_active and c.listed), '{}'::jsonb),
      'nomes', coalesce((select jsonb_object_agg(c.code, c.name) from app.atend_automation_catalog c where c.is_active and c.listed), '{}'::jsonb),
      'canal', private.evmsg_canal(p_church_id));
  end $f$;
  revoke all on function app.atend_points_mode(uuid) from public, anon;
  grant execute on function app.atend_points_mode(uuid) to authenticated;
