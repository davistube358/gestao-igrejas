-- LIC_ENVIO_1: teste completo; termina em erro de propósito e não grava nada.
do $t$
declare r record; v_oid oid; v_def text; v_ch uuid; v_canal uuid; v_conv uuid; v_msg uuid; v_j jsonb; v_res text; v_ok int := 0;
begin
  set local lock_timeout = '3s';
  execute $ddl$
create function private.v39_lic_envio(p_church_id uuid, p_action text) returns boolean
language sql stable security definer set search_path = pg_catalog, private as $f$
  select private.v39_lic_escrita(p_church_id)   -- somente leitura, bloqueada e cancelada não enviam; carência envia
     and private.v39_lic_modulo(p_church_id, 'whatsapp')
     and case when p_action like 'kids\_%' then private.v39_lic_modulo(p_church_id, 'kids')
              when p_action like 'min\_%' then private.v39_lic_modulo(p_church_id, 'ministries')
              when p_action like 'treinamento\_%' then private.v39_lic_modulo(p_church_id, 'training')
              when p_action like 'gc\_%' then private.v39_lic_modulo(p_church_id, 'gcs')
              else true end
$f$;
revoke all on function private.v39_lic_envio(uuid, text) from public, anon, authenticated;
$ddl$;
  for r in select * from (values
      ($x$app.edge_atend_enqueue_auto$x$, $x$if not found or not a.enabled then return 'desligada'; end if;$x$, $x$if not found or not a.enabled then return 'desligada'; end if; if not private.v39_lic_envio(p_church_id, p_action) then return 'sem_licenca'; end if; /* LIC_ENVIO_1 */$x$),
      ($x$app.edge_atend_claim_outbound$x$, $x$and msg.delivery_status = 'pending' and msg.send_after <= now()$x$, $x$and msg.delivery_status = 'pending' and msg.send_after <= now() and private.v39_lic_envio(msg.church_id, msg.metadata ->> 'automacao') /* LIC_ENVIO_1 */$x$),
      ($x$app.edge_atend_claim_group_outbound$x$, $x$and s.status = 'pending' and s.send_after <= now() and g.status = 'active'$x$, $x$and s.status = 'pending' and s.send_after <= now() and g.status = 'active' and private.v39_lic_envio(s.church_id, null) /* LIC_ENVIO_1 */$x$),
      ($x$app.v39_kids_message$x$, $x$if p ? 'para' then$x$, $x$if not private.v39_lic_envio(p_church_id, 'kids_mensagem') then k := null; end if; /* LIC_ENVIO_1: sem o módulo, segue o envio manual (sem_canal) */
    if p ? 'para' then$x$)) as t(f, de, para) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = r.f;
    v_def := pg_get_functiondef(v_oid);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'LIC_ENVIO_1: trecho nao encontrado em %', r.f; end if;
    execute replace(v_def, r.de, r.para);
  end loop;

  -- igreja do canal conectado, com uma conversa aberta
  select k.church_id, k.id, c.id into v_ch, v_canal, v_conv from app.atend_channels k join app.atend_conversations c on c.channel_id = k.id
   where k.is_active and k.connection_status = 'connected' and c.status <> 'closed' limit 1;
  if v_ch is null then raise exception 'TESTE LIC_ENVIO_1: sem canal conectado com conversa para testar'; end if;
  update app.atend_settings set auto_paused = false where church_id = v_ch;

  -- 1) com tudo contratado
  if not (private.v39_lic_envio(v_ch, 'kids_retirada') and private.v39_lic_envio(v_ch, 'aviso_nao_lido') and private.v39_lic_envio(v_ch, null)) then raise exception 'FALHA 1: contratado devia enviar'; end if; v_ok := v_ok + 1;
  -- 2) sem o Kids: avisos gerais saem, os do Kids não
  update private.plat_license_modules set enabled = false where church_id = v_ch and module_code = 'kids';
  if private.v39_lic_envio(v_ch, 'kids_retirada') or not private.v39_lic_envio(v_ch, 'aviso_nao_lido') then raise exception 'FALHA 2: sem Kids'; end if; v_ok := v_ok + 1;
  update private.plat_license_modules set enabled = true where church_id = v_ch and module_code = 'kids';

  -- mensagem de teste na fila (some no rollback)
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (v_ch, v_canal, v_conv, 'out', 'system', 'text', 'teste LIC_ENVIO_1', 'pending', '2000-01-01', jsonb_build_object('automacao', 'kids_retirada'))
  returning id into v_msg;

  -- 3) sem o WhatsApp: nada é enfileirado nem retirado da fila
  update private.plat_license_modules set enabled = false where church_id = v_ch and module_code = 'whatsapp';
  insert into app.atend_automations (church_id, action_code, template, frequency, min_interval_hours)
    select v_ch, 'kids_retirada', c.default_template, 'once', 1 from app.atend_automation_catalog c
     where c.code = 'kids_retirada' and not exists (select 1 from app.atend_automations a where a.church_id = v_ch and a.action_code = 'kids_retirada');
  update app.atend_automations set enabled = true where church_id = v_ch and action_code = 'kids_retirada';
  v_res := app.edge_atend_enqueue_auto(v_ch, 'kids_retirada', gen_random_uuid(), 'teste-lic-envio', 'x');
  if v_res <> 'sem_licenca' then raise exception 'FALHA 3a: enfileirar devia recusar, veio %', v_res; end if; v_ok := v_ok + 1;
  update app.atend_channels set next_send_at = null where id = v_canal;
  v_j := app.edge_atend_claim_outbound(50);
  if v_j @> jsonb_build_array(jsonb_build_object('id', v_msg)) then raise exception 'FALHA 3b: a fila entregou mensagem sem o modulo'; end if; v_ok := v_ok + 1;
  if app.edge_atend_claim_group_outbound(50) @> jsonb_build_array(jsonb_build_object('canalId', v_canal)) then raise exception 'FALHA 3c: grupo'; end if; v_ok := v_ok + 1;

  -- 4) WhatsApp de volta: a mesma mensagem sai
  update private.plat_license_modules set enabled = true where church_id = v_ch and module_code = 'whatsapp';
  v_res := app.edge_atend_enqueue_auto(v_ch, 'kids_retirada', gen_random_uuid(), 'teste-lic-envio', 'x');
  if v_res = 'sem_licenca' then raise exception 'FALHA 4a'; end if; v_ok := v_ok + 1;
  update app.atend_channels set next_send_at = null where id = v_canal;
  v_j := app.edge_atend_claim_outbound(50);
  if not v_j @> jsonb_build_array(jsonb_build_object('id', v_msg)) then raise exception 'FALHA 4b: com o modulo a mensagem devia sair'; end if; v_ok := v_ok + 1;

  -- 5) somente leitura não envia; carência envia
  update private.plat_licenses set status = 'read_only' where church_id = v_ch;
  if private.v39_lic_envio(v_ch, 'aviso_nao_lido') then raise exception 'FALHA 5c: somente leitura'; end if; v_ok := v_ok + 1;
  update private.plat_licenses set status = 'active', valid_until = current_date - 1, grace_days = 5 where church_id = v_ch;
  if not private.v39_lic_envio(v_ch, 'aviso_nao_lido') then raise exception 'FALHA 5d: carencia devia enviar'; end if; v_ok := v_ok + 1;
  update private.plat_licenses set grace_days = 0 where church_id = v_ch;
  if private.v39_lic_envio(v_ch, 'aviso_nao_lido') then raise exception 'FALHA 5e: vencida sem carencia'; end if; v_ok := v_ok + 1;
  v_res := app.edge_atend_enqueue_auto(v_ch, 'kids_retirada', gen_random_uuid(), 'teste-lic-envio-2', 'x');
  if v_res <> 'sem_licenca' then raise exception 'FALHA 5f: vencida enfileirou (%)', v_res; end if; v_ok := v_ok + 1;

  -- 6) assinatura bloqueada não envia; igreja sem licença cadastrada segue como hoje
  update private.plat_licenses set status = 'blocked' where church_id = v_ch;
  if private.v39_lic_envio(v_ch, 'aviso_nao_lido') then raise exception 'FALHA 5a: bloqueada'; end if; v_ok := v_ok + 1;
  if not private.v39_lic_envio(gen_random_uuid(), 'kids_retirada') then raise exception 'FALHA 5b: sem licenca cadastrada'; end if; v_ok := v_ok + 1;

  raise exception 'TESTE LIC_ENVIO_1 CONCLUIDO (nada foi gravado): % verificacoes OK', v_ok;
end $t$;
