  -- ===== testes =====
  -- T1 catálogo: pontos por módulo com modos; comunicado escondido; só "Configurar" lê
  v_r := pg_temp.g_como(v_master, format('select app.atend_automations_list(%L)::text', v_ch));
  if v_r like 'X:%' then raise exception 'T1 lista: %', v_r; end if;
  v_j := v_r::jsonb;
  if jsonb_array_length(v_j) <> 17 then raise exception 'T1: esperava 17 pontos, veio %', jsonb_array_length(v_j); end if;
  if exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'acao' = 'comunicado_igreja') then raise exception 'T1: comunicado apareceu na lista'; end if;
  if (select e -> 'modosPermitidos' from jsonb_array_elements(v_j) e where e ->> 'acao' = 'lv_cheguei') <> '["manual"]'::jsonb then raise exception 'T1: lv_cheguei deveria ser só manual'; end if;
  if (select e ->> 'horaEnvio' from jsonb_array_elements(v_j) e where e ->> 'acao' = 'aniversario') <> '9' then raise exception 'T1: hora do aniversário'; end if;
  if v_sec is not null then
    v_r := pg_temp.g_como(v_sec, format('select app.atend_automations_list(%L)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T1: secretaria leu os pontos: %', left(v_r, 80); end if;
  end if;
  v_res := v_res || 'T1 ';

  -- T2 modo por ponto: permitido grava e liga; não permitido recusa; hora inválida recusa; "ligada" antigo continua valendo
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"escala_lembrete","modo":"scheduled","antecedenciaHoras":24}'));
  if v_r like 'X:%' or (v_r::jsonb ->> 'modo') <> 'scheduled' or not (v_r::jsonb ->> 'ligada')::boolean then raise exception 'T2 agendado: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"lv_cheguei","modo":"automatic"}'));
  if v_r not like 'X:%MODE_NOT_ALLOWED%' then raise exception 'T2: lv_cheguei automático passou: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"aniversario","modo":"scheduled","horaEnvio":25}'));
  if v_r not like 'X:%HOUR_INVALID%' then raise exception 'T2: hora 25 passou: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"gc_falta_ausente","ligada":true}'));
  if v_r like 'X:%' or (v_r::jsonb ->> 'modo') <> 'automatic' then raise exception 'T2 ligada: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"gc_falta_ausente","modo":"manual"}'));
  if v_r like 'X:%' or (v_r::jsonb ->> 'ligada')::boolean then raise exception 'T2 manual: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"comunicado_igreja","modo":"scheduled"}'));
  if v_r not like 'X:%ACTION_NOT_FOUND%' then raise exception 'T2: comunicado salvo como ponto: %', v_r; end if;
  v_res := v_res || 'T2 ';

  -- T3 comunicado: validações, prévia do público e permissão
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', '', 'mensagem', 'x', 'publico', 'all', 'quando', now() + interval '1 hour')));
  if v_r not like 'X:%REQUIRED_FIELD%' then raise exception 'T3 título: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', 'T', 'mensagem', 'x', 'publico', 'all', 'quando', now() - interval '1 day')));
  if v_r not like 'X:%WHEN_INVALID%' then raise exception 'T3 data passada: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', 'T', 'mensagem', 'x', 'publico', 'gc',
           'publicoRef', coalesce((select id from app.growth_groups where church_id <> v_ch limit 1), gen_random_uuid()), 'quando', now() + interval '1 hour')));
  if v_r not like 'X:%AUDIENCE_INVALID%' then raise exception 'T3 GC de outra igreja: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, null)::text', v_ch, 'members'));
  if v_r like 'X:%' then raise exception 'T3 prévia: %', v_r; end if;
  v_j := v_r::jsonb; v_alc := (v_j ->> 'alcancaveis')::int;
  if (v_j ->> 'pessoas')::int < v_alc then raise exception 'T3 prévia incoerente: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', 'Culto especial', 'mensagem', 'Olá, {nome}! Domingo tem culto especial.', 'publico', 'members', 'quando', now() + interval '1 hour')));
  if v_r like 'X:%' then raise exception 'T3 criar: %', v_r; end if;
  v_b := (v_r::jsonb ->> 'id')::uuid;
  if v_sec is not null then
    v_r := pg_temp.g_como(v_sec, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', 'T', 'mensagem', 'x', 'publico', 'all', 'quando', now() + interval '1 hour')));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T3: secretaria criou comunicado: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_audiences(%L)::text', v_ch));
  if v_r like 'X:%' or not (v_r::jsonb ? 'gcs') then raise exception 'T3 públicos: %', v_r; end if;
  v_res := v_res || 'T3 ';

  -- T4 agendador: número conectado, janela aberta, limite diário 3 → solta no máximo 3 por vez e registra cada pessoa
  insert into app.atend_channels (church_id, provider, display_name, connection_status, unofficial_terms_version, unofficial_terms_accepted_at, daily_auto_limit, ai_enabled)
  values (v_ch, 'zapster_qr', 'Teste', 'connected', 'teste', now(), 3, false) returning id into v_k;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  update app.atend_settings set auto_window_start = 6, auto_window_end = 22, auto_max_per_person_day = 5 where church_id = v_ch;
  if extract(hour from now() at time zone 'America/Sao_Paulo') not between 6 and 21 then
    raise exception 'TESTE ATEND_WA_2: rode entre 6h e 22h (o agendador só envia dentro da janela de horário)'; end if;
  update app.atend_broadcasts set scheduled_at = now() - interval '1 minute' where id = v_b;
  v_n := private.atend_broadcast_run();
  if v_n > 3 or v_n <> (select count(*) from app.atend_broadcast_recipients where broadcast_id = v_b and result = 'enfileirada') then raise exception 'T4: enfileirou %', v_n; end if;
  if (select count(*) from app.atend_broadcast_recipients where broadcast_id = v_b) <> least(3, (select count(*) from private.atend_broadcast_people(v_ch, 'members', null))::int)
    then raise exception 'T4: pessoas registradas no lote'; end if;
  if v_alc > 0 and v_n = 0 and not exists (select 1 from app.atend_broadcast_recipients where broadcast_id = v_b and result <> 'enfileirada') then raise exception 'T4: nada enfileirado'; end if;
  if (select count(*) from app.atend_messages where metadata ->> 'comunicado' = v_b::text and delivery_status = 'pending' and author = 'system') <> v_n then raise exception 'T4: mensagens na fila'; end if;
  if (select count(*) from app.atend_auto_sends where ref_key like 'bc:' || v_b || ':%') <> v_n then raise exception 'T4: contagem do limite diário'; end if;
  v_st := case when (select count(*) from private.atend_broadcast_people(v_ch, 'members', null)) > 3 then 'sending' else 'sent' end;
  if (select status from app.atend_broadcasts where id = v_b) <> v_st then raise exception 'T4: status %', (select status from app.atend_broadcasts where id = v_b); end if;
  v_n := v_n + private.atend_broadcast_run();
  if v_n > 3 or (select count(*) from app.atend_auto_sends where channel_id = v_k) > 3 then raise exception 'T4: passou do limite diário do número'; end if;
  if exists (select 1 from app.atend_messages where metadata ->> 'comunicado' = v_b::text and body like '%{nome}%') then raise exception 'T4: {nome} não trocado'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('id', v_b, 'titulo', 'X', 'mensagem', 'x', 'publico', 'all', 'quando', now() + interval '1 hour')));
  if (select status from app.atend_broadcasts where id = v_b) = 'sending' and v_r not like 'X:%BROADCAST_LOCKED%' then raise exception 'T4: editou comunicado em envio: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch));
  if v_r like 'X:%' or (select (e ->> 'enfileiradas')::int from jsonb_array_elements(v_r::jsonb) e where e ->> 'id' = v_b::text) <> v_n then raise exception 'T4 lista: %', left(v_r, 200); end if;
  v_res := v_res || 'T4 ';

  -- T5 cancelar: exige motivo, cancela o que está na fila, não apaga nada
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo', 'Outro', 'mensagem', 'Oi {nome}', 'publico', 'all', 'quando', now() + interval '2 hours')));
  v_b2 := (v_r::jsonb ->> 'id')::uuid;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b2, ''));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T5 sem motivo: %', v_r; end if;
  if (select status from app.atend_broadcasts where id = v_b) = 'sending' then
    v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b, 'teste de cancelamento'));
    if v_r like 'X:%' then raise exception 'T5 cancelar: %', v_r; end if;
    if exists (select 1 from app.atend_messages where metadata ->> 'comunicado' = v_b::text and delivery_status = 'pending') then raise exception 'T5: ficou mensagem na fila'; end if;
    if (select count(*) from app.atend_messages where metadata ->> 'comunicado' = v_b::text) <> v_n then raise exception 'T5: mensagem apagada'; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b2, 'mudou a data'));
  if v_r like 'X:%' then raise exception 'T5 cancelar agendado: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b2, 'de novo'));
  if v_r not like 'X:%BROADCAST_LOCKED%' then raise exception 'T5 cancelar duas vezes: %', v_r; end if;
  if (select cancel_reason from app.atend_broadcasts where id = v_b2) <> 'mudou a data' then raise exception 'T5 motivo'; end if;
  v_res := v_res || 'T5 ';

  -- T6 tick continua compilando e respeita a fila desligada; T7 permissões das funções
  perform private.atend_tick();
  if has_function_privilege('anon', 'app.atend_broadcast_list(uuid)', 'execute') then raise exception 'T7: anon executa'; end if;
  if not has_function_privilege('authenticated', 'app.atend_broadcast_save(uuid,jsonb)', 'execute') then raise exception 'T7: authenticated sem acesso'; end if;
  if has_function_privilege('authenticated', 'private.atend_broadcast_run()', 'execute') then raise exception 'T7: authenticated roda o agendador'; end if;
  if has_table_privilege('authenticated', 'app.atend_broadcasts', 'select') then raise exception 'T7: tabela aberta'; end if;
  v_res := v_res || 'T6 T7';
