-- Teste com rollback: nada e gravado nem enviado (o pg_net so dispara apos commit).
do $t$
declare antes text; depois text; cancelado text; v_id uuid;
begin
  select id into v_id from app.atend_wa_group_sends order by created_at desc limit 1;
  if v_id is null then raise exception 'sem linha na fila de grupos para testar'; end if;
  -- deixa so o envio a grupo como trabalho
  update app.atend_messages set send_after = now() + interval '1 day' where direction = 'out' and delivery_status = 'pending';
  update app.atend_wa_group_sends set status = 'cancelled' where id <> v_id and status in ('pending','sending');
  update app.atend_wa_group_sends set status = 'pending', send_after = now() - interval '1 minute' where id = v_id;
  update app.atend_channels set next_send_at = null;
  update app.atend_settings set auto_paused = false;
  antes := private.atend_tick();
  execute $f$
CREATE OR REPLACE FUNCTION private.atend_tick()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private', 'extensions'
AS $function$
  declare c private.atend_cfg; v_key text;
  begin
    select * into c from private.atend_cfg where id for update;
    if not found or not c.ativo then return 'desligado'; end if;
    update private.atend_cfg set ultimo_tick = now(), dia = current_date,
           chamadas_hoje = case when dia = current_date then chamadas_hoje else 0 end where id;
    begin perform private.atend_broadcast_run();
    exception when others then raise warning 'ATEND_WA_2: comunicados (%)', sqlerrm; end;
    if not exists (select 1 from app.atend_messages m join app.atend_channels k on k.id = m.channel_id
                    where m.direction = 'out' and not m.is_internal and m.delivery_status = 'pending' and m.send_after <= now()
                      and not (m.author = 'system' and exists (select 1 from app.atend_settings st where st.church_id = m.church_id and st.auto_paused))
                      and k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now()))
       and not exists (select 1 from app.atend_wa_group_sends s
                         join app.atend_channels k on k.id = s.channel_id
                         join app.atend_wa_groups g on g.id = s.wa_group_id
                    where (s.status = 'pending' and s.send_after <= now()
                           or s.status = 'sending' and s.claimed_at < now() - interval '5 minutes')
                      and g.status = 'active'
                      and not exists (select 1 from app.atend_settings st where st.church_id = s.church_id and st.auto_paused)
                      and k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())) then
      return 'sem_trabalho'; end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'atend_chave_interna' limit 1;
    begin
      perform net.http_post(url := c.edge_url, body := jsonb_build_object('acao', 'processarFila'),
        headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key, 'Authorization', 'Bearer ' || c.edge_key, 'x-atend-chave', v_key),
        timeout_milliseconds := 25000);
    exception when others then raise warning 'ATEND_WA_1B: pg_net indisponivel (%)', sqlerrm; return 'erro_pg_net'; end;
    update private.atend_cfg set ultima_chamada = now(), chamadas_hoje = chamadas_hoje + 1 where id;
    return 'chamou';
  end $function$
  $f$;
  depois := private.atend_tick();
  update app.atend_wa_group_sends set status = 'cancelled' where id = v_id;
  cancelado := private.atend_tick();
  raise exception 'TESTE WA_GRUPOS_3 CONCLUIDO (nada foi gravado): antes=% depois=% cancelado=%', antes, depois, cancelado;
end $t$;
