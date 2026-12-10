  -- T1: desligar sem motivo
  v_r := pg_temp.g_como(v_master, format('select app.atend_ai_toggle(%L, false, null)::text', v_ch));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T1: %', v_r; end if;
  v_res := v_res || 'T1 ';
  -- T2: sem atend.manage
  if v_sem is not null then
    v_r := pg_temp.g_como(v_sem, format('select app.atend_ai_toggle(%L, true, null)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: %', v_r; end if;
  end if;
  v_res := v_res || 'T2 ';
  -- T3: ligar (ajustes e canal) e devolve os ajustes com a franquia
  v_j := pg_temp.g_como(v_master, format('select app.atend_ai_toggle(%L, true, null)::text', v_ch))::jsonb;
  if (v_j ->> 'iaLigada')::boolean is not true or not (v_j ? 'franquiaUsd') or not (v_j ? 'uso') then raise exception 'T3: %', v_j; end if;
  if not (select ai_enabled from app.atend_settings where church_id = v_ch) or not (select ai_enabled from app.atend_channels where id = v_k) then raise exception 'T3: chaves'; end if;
  if (select status from app.atend_conversations where id = v_cv) <> 'ai' then raise exception 'T3: ligar mexeu na conversa'; end if;
  v_res := v_res || 'T3 ';
  -- T4: desligar com motivo: conversa da IA vai para a equipe, histórico com motivo
  v_j := pg_temp.g_como(v_master, format('select app.atend_ai_toggle(%L, false, %L)::text', v_ch, 'teste de desligar'))::jsonb;
  if (v_j ->> 'iaLigada')::boolean is not false or (v_j ->> 'conversasParaEquipe')::int < 1 then raise exception 'T4: %', v_j; end if;
  if (select ai_enabled from app.atend_settings where church_id = v_ch) or (select ai_enabled from app.atend_channels where id = v_k) then raise exception 'T4: chaves'; end if;
  if (select status from app.atend_conversations where id = v_cv) <> 'waiting' or (select waiting_team_since from app.atend_conversations where id = v_cv) is null then raise exception 'T4: conversa'; end if;
  if not exists (select 1 from app.atend_history where church_id = v_ch and action = 'ai_off' and reason = 'teste de desligar') then raise exception 'T4: histórico'; end if;
  v_res := v_res || 'T4 ';
  -- T5: mensagem chega numa conversa que ficou com a IA, com a IA desligada
  update app.atend_conversations set status = 'ai', waiting_team_since = null where id = v_cv;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste IA_1', 'teste-ia1-a', 'text', 'oi');
  if v_j ->> 'statusConversa' <> 'waiting' or (v_j ->> 'iaPode')::boolean then raise exception 'T5: %', v_j; end if;
  v_res := v_res || 'T5 ';
  -- T6: IA ligada com franquia zerada: vai para a equipe; com franquia, a IA responde
  perform pg_temp.g_como(v_master, format('select app.atend_ai_toggle(%L, true, null)::text', v_ch));
  update app.atend_settings set monthly_ai_budget_usd = 0 where church_id = v_ch;
  update app.atend_conversations set status = 'ai', waiting_team_since = null, ai_paused_until = null, sensitivity = 'standard' where id = v_cv;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste IA_1', 'teste-ia1-b', 'text', 'oi de novo');
  if v_j ->> 'statusConversa' <> 'waiting' then raise exception 'T6 franquia zerada: %', v_j; end if;
  update app.atend_settings set monthly_ai_budget_usd = 1000 where church_id = v_ch;
  update app.atend_conversations set status = 'ai', waiting_team_since = null where id = v_cv;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste IA_1', 'teste-ia1-c', 'text', 'e agora');
  if v_j ->> 'statusConversa' <> 'ai' or (v_j ->> 'iaPode')::boolean is not true then raise exception 'T6 com franquia: %', v_j; end if;
  v_res := v_res || 'T6 ';
  -- T7: desligar pelos ajustes também passa a conversa para a equipe
  v_r := pg_temp.g_como(v_master, format('select app.atend_settings_save(%L, %L::jsonb)::text', v_ch, '{"iaLigada": false}'));
  if v_r like 'X:%' then raise exception 'T7: %', v_r; end if;
  if (select status from app.atend_conversations where id = v_cv) <> 'waiting' then raise exception 'T7: conversa'; end if;
  v_res := v_res || 'T7 ';
  -- T8: canal novo nasce com a IA escolhida nos ajustes
  perform pg_temp.g_como(v_master, format('select app.atend_ai_toggle(%L, true, null)::text', v_ch));
  update app.atend_channels set is_active = false, deactivated_at = now(), deactivation_reason = 'teste ATEND_IA_1' where church_id = v_ch and is_active;
  v_j := pg_temp.g_como(v_master, format('select app.atend_channel_create(%L, %L, %L)::text', v_ch, 'Teste', 'termo-teste'))::jsonb;
  if (v_j ->> 'novo')::boolean is not true or not (select ai_enabled from app.atend_channels where id = (v_j ->> 'id')::uuid) then raise exception 'T8: %', v_j; end if;
  v_res := v_res || 'T8 ';
  -- T9: privilégios
  if has_function_privilege('anon', 'app.atend_ai_toggle(uuid,boolean,text)', 'execute') then raise exception 'T9: anon'; end if;
  if not has_function_privilege('authenticated', 'app.atend_ai_toggle(uuid,boolean,text)', 'execute') then raise exception 'T9: authenticated'; end if;
  if has_function_privilege('authenticated', 'private.atend_ai_handoff(uuid,text)', 'execute') then raise exception 'T9: handoff exposto'; end if;
  v_res := v_res || 'T9';
