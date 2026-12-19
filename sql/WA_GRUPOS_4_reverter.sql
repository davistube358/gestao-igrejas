-- Volta ao estado anterior (sem defaults).
begin;
drop function app.edge_atend_mark_group_outbound(uuid, boolean, text, text);
CREATE OR REPLACE FUNCTION app.edge_atend_mark_group_outbound(p_send_id uuid, p_ok boolean, p_external_id text, p_error text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app'
AS $function$
declare v_st text;
begin
  update app.atend_wa_group_sends m set
    status = case when p_ok then 'sent' when m.attempts >= 3 then 'failed' else 'pending' end,
    sent_at = case when p_ok then now() end,
    external_id = case when p_ok then coalesce(nullif(btrim(p_external_id), ''), m.external_id) else m.external_id end,
    send_after = case when p_ok then m.send_after else now() + make_interval(mins => m.attempts) end,
    error = case when p_ok then null else left(coalesce(nullif(btrim(p_error), ''), 'erro'), 500) end
  where m.id = p_send_id and m.status = 'sending' returning m.status into v_st;
  return coalesce(v_st, 'ignorado');
end $function$;
revoke all on function app.edge_atend_mark_group_outbound(uuid, boolean, text, text) from public, anon, authenticated;
grant execute on function app.edge_atend_mark_group_outbound(uuid, boolean, text, text) to service_role;
notify pgrst, 'reload schema';
commit;
