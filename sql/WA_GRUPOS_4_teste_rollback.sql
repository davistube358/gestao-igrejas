-- Teste com rollback: nada e gravado.
do $t$
declare v_id uuid; antes text; ok text; falha text; acl text;
begin
  select id into v_id from app.atend_wa_group_sends order by created_at desc limit 1;
  update app.atend_wa_group_sends set status = 'sending', attempts = 1 where id = v_id;
  begin
    execute 'select app.edge_atend_mark_group_outbound(p_send_id => $1, p_ok => true, p_external_id => ''x'')' into antes using v_id;
  exception when undefined_function then antes := 'nao_encontrada'; end;
  execute $f$
CREATE OR REPLACE FUNCTION app.edge_atend_mark_group_outbound(p_send_id uuid, p_ok boolean, p_external_id text DEFAULT NULL::text, p_error text DEFAULT NULL::text)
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
end $function$
  $f$;
  execute 'select app.edge_atend_mark_group_outbound(p_send_id => $1, p_ok => true, p_external_id => ''x'')' into ok using v_id;
  update app.atend_wa_group_sends set status = 'sending' where id = v_id;
  execute 'select app.edge_atend_mark_group_outbound(p_send_id => $1, p_ok => false, p_error => ''erro_teste'')' into falha using v_id;
  select proacl::text into acl from pg_proc where oid = 'app.edge_atend_mark_group_outbound(uuid,boolean,text,text)'::regprocedure;
  raise exception 'TESTE WA_GRUPOS_4 CONCLUIDO (nada foi gravado): antes=% sucesso=% falha=% acl=%', antes, ok, falha, acl;
end $t$;
