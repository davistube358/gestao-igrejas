  -- ===== testes ATEND_WA_3 =====
  -- T1 catálogo com variáveis por ponto; a lista do painel mostra as variáveis
  v_r := pg_temp.g_como(v_master, format('select app.atend_automations_list(%L)::text', v_ch));
  if v_r like 'X:%' then raise exception 'T1 lista: %', v_r; end if;
  if not exists (select 1 from jsonb_array_elements(v_r::jsonb) e where e ->> 'acao' = 'lv_visita_combinada' and (e -> 'variaveis') ? 'data') then
    raise exception 'T1: variáveis do ponto não vieram'; end if;
  if (select default_template from app.atend_automation_catalog where code = 'escala_lembrete') not like '%{funcao}%' then raise exception 'T1: texto padrão'; end if;
  v_res := v_res || 'T1 ';

  -- T2 "desde quando": ligar marca a hora; voltar para manual limpa (fatos antigos nunca disparam)
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"aniversario","modo":"scheduled","horaEnvio":0}'));
  if v_r like 'X:%' then raise exception 'T2 salvar: %', v_r; end if;
  if (select active_since from app.atend_automations where church_id = v_ch and action_code = 'aniversario') is null then raise exception 'T2: sem active_since'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"kids_lembrete","modo":"automatic"}'));
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"kids_lembrete","modo":"manual"}'));
  if (select active_since from app.atend_automations where church_id = v_ch and action_code = 'kids_lembrete') is not null then raise exception 'T2: manual com active_since'; end if;
  v_res := v_res || 'T2 ';

  -- T3 texto: troca variáveis, some com variável sem valor, deixa {nome} para a fila
  if private.atend_render('Oi {nome}, {data} às {hora}{xyz}', '{"data":"01/02","hora":"19:30","nome":"ZZ"}'::jsonb) <> 'Oi {nome}, 01/02 às 19:30' then
    raise exception 'T3: %', private.atend_render('Oi {nome}, {data} às {hora}{xyz}', '{"data":"01/02","hora":"19:30","nome":"ZZ"}'::jsonb); end if;
  v_res := v_res || 'T3 ';

  -- T4 disparo de ponta a ponta (aniversário agendado): número conectado, pessoa alcançável, uma vez só por fato
  insert into app.atend_channels (church_id, provider, display_name, connection_status, unofficial_terms_version, unofficial_terms_accepted_at, daily_auto_limit, ai_enabled)
  values (v_ch, 'zapster_qr', 'Teste', 'connected', 'teste', now(), 50, false) returning id into v_k;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  update app.atend_settings set auto_window_start = 6, auto_window_end = 22, auto_max_per_person_day = 5 where church_id = v_ch;
  select cp.person_id into v_p from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.status = 'active' and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and (select f.allowed from private.atend_person_phone(cp.person_id) f)
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null
                       and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys((select f.digits from private.atend_person_phone(cp.person_id) f)))
   limit 1;
  if v_p is null then raise exception 'TESTE ATEND_WA_3: nenhuma pessoa com WhatsApp e permissão de contato na igreja de teste'; end if;
  v_hoje := (now() at time zone 'America/Sao_Paulo')::date;
  update app.people set birth_date = make_date(case when extract(month from v_hoje) = 2 and extract(day from v_hoje) = 29 then 1992 else 1990 end,
                                               extract(month from v_hoje)::integer, extract(day from v_hoje)::integer) where id = v_p;
  v_ref := 'aniv:' || v_p || ':' || extract(year from v_hoje)::integer;
  v_n := private.atend_dispatch_run();
  select message_id into v_msg from app.atend_auto_sends where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref;
  if v_msg is null then raise exception 'T4: aniversário não entrou na fila (rodada=%; fato=%)', v_n,
    (select result from app.atend_dispatch_facts where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref); end if;
  if (select author || '/' || delivery_status from app.atend_messages where id = v_msg) <> 'system/pending' then raise exception 'T4: mensagem fora da fila'; end if;
  if exists (select 1 from app.atend_messages where id = v_msg and body ~ '\{[a-z_]+\}') then raise exception 'T4: variável não trocada'; end if;
  if (select result from app.atend_dispatch_facts where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref) <> 'enfileirada' then raise exception 'T4: fato'; end if;
  v_n := private.atend_dispatch_run();
  if (select count(*) from app.atend_auto_sends where church_id = v_ch and action_code = 'aniversario' and ref_key = v_ref) <> 1 then raise exception 'T4: disparou duas vezes'; end if;
  if private.atend_dispatch(v_ch, 'aniversario', v_p, v_ref, '{}'::jsonb) <> 'ja_tratado' then raise exception 'T4: fato repetido'; end if;
  if private.atend_dispatch(v_ch, 'visitante_boas_vindas', v_p, 'teste:manual', '{}'::jsonb) <> 'manual' then raise exception 'T4: ponto manual disparou'; end if;
  -- visitante automático: só fato novo (depois de ligar)
  v_r := pg_temp.g_como(v_master, format('select app.atend_automation_save(%L, %L::jsonb)::text', v_ch, '{"acao":"visitante_boas_vindas","modo":"automatic"}'));
  if v_r like 'X:%' then raise exception 'T4 visitante: %', v_r; end if;
  select count(*) into v_n from private.atend_dispatch_candidates(
    (select x from app.atend_automations x where x.church_id = v_ch and x.action_code = 'visitante_boas_vindas'));
  if v_n > 0 then raise exception 'T4: visitante antigo virou fato novo (%)', v_n; end if;
  v_res := v_res || 'T4 ';

  -- T5 chave geral: só "Configurar"; pausa exige motivo; pausada não enfileira, não roda e segura a fila; religar volta
  if v_sec is not null then
    v_r := pg_temp.g_como(v_sec, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, 'teste'));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T5: secretaria pausou: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, ''));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T5 sem motivo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, true, %L)::text', v_ch, 'número em manutenção'));
  if v_r like 'X:%' or not (v_r::jsonb ->> 'pausada')::boolean or v_r::jsonb ->> 'motivoPausa' <> 'número em manutenção' then raise exception 'T5 pausar: %', v_r; end if;
  if app.edge_atend_enqueue_auto(v_ch, 'aniversario', v_p, 'teste:pausa') <> 'pausada' then raise exception 'T5: enfileirou pausada'; end if;
  update app.atend_messages set send_after = now() - interval '1 minute' where id = v_msg;
  update app.atend_channels set next_send_at = null where id = v_k;
  v_j := app.edge_atend_claim_outbound(50);
  if exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'canalId' = v_k::text) then raise exception 'T5: Edge pegou mensagem de igreja pausada'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_auto_pause(%L, false, null)::text', v_ch));
  if v_r like 'X:%' or (v_r::jsonb ->> 'pausada')::boolean or v_r::jsonb ->> 'motivoPausa' is not null then raise exception 'T5 religar: %', v_r; end if;
  if (v_r::jsonb #>> '{pontos,aniversario,enfileiradas}')::integer < 1 then raise exception 'T5 resumo: %', v_r; end if;
  update app.atend_channels set next_send_at = null where id = v_k;
  v_j := app.edge_atend_claim_outbound(50);
  if not exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'canalId' = v_k::text) then raise exception 'T5: religado e a Edge não pegou'; end if;
  if (select count(*) from app.atend_history where church_id = v_ch and action in ('auto_paused', 'auto_resumed')) < 2 then raise exception 'T5: histórico'; end if;
  v_res := v_res || 'T5 ';

  -- T6 todas as consultas dos módulos compilam e rodam (cada ponto × cada modo permitido)
  for v_code, v_mode in select c.code, m from app.atend_automation_catalog c cross join lateral unnest(c.modes_allowed) m
                         where c.listed and c.trigger_kind <> 'manual_only' and m <> 'manual' loop
    begin
      perform count(*) from private.atend_dispatch_candidates(jsonb_populate_record(null::app.atend_automations,
        jsonb_build_object('church_id', v_ch, 'action_code', v_code, 'mode', v_mode, 'active_since', now() - interval '30 days', 'lead_hours', 336, 'send_hour', 0)));
    exception when others then raise exception 'T6 % / %: %', v_code, v_mode, sqlerrm;
    end;
  end loop;
  v_r := private.atend_dispatch_tick();
  if v_r not in ('desligado', 'ocupado') and v_r not like 'enfileiradas:%' then raise exception 'T6 tick: %', v_r; end if;
  perform private.atend_tick();
  if not exists (select 1 from cron.job where jobname = 'v39-atend-disparos' and schedule = '*/5 * * * *') then raise exception 'T6: cron'; end if;
  v_res := v_res || 'T6 ';

  -- T7 permissões: módulos leem só o modo; nada privado aberto
  v_r := pg_temp.g_como(coalesce(v_sec, v_master), format('select app.atend_points_mode(%L)::text', v_ch));
  if v_r like 'X:%' or (v_r::jsonb #>> '{pontos,aniversario}') <> 'scheduled' then raise exception 'T7 modo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_points_mode(%L)::text', gen_random_uuid()));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T7: outra igreja: %', v_r; end if;
  if has_function_privilege('authenticated', 'private.atend_dispatch_run()', 'execute') then raise exception 'T7: authenticated roda a rodada'; end if;
  if has_function_privilege('authenticated', 'app.edge_atend_enqueue_auto(uuid,text,uuid,text,text,timestamptz)', 'execute') then raise exception 'T7: authenticated enfileira'; end if;
  if has_function_privilege('anon', 'app.atend_auto_pause(uuid,boolean,text)', 'execute') then raise exception 'T7: anon pausa'; end if;
  if has_table_privilege('authenticated', 'app.atend_dispatch_facts', 'select') then raise exception 'T7: fatos abertos'; end if;
  if not has_function_privilege('service_role', 'app.edge_atend_claim_outbound(integer)', 'execute') then raise exception 'T7: Edge perdeu a fila'; end if;
  v_res := v_res || 'T7';
