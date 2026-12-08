
  -- T1 estrutura
  if to_regclass('app.church_event_messages') is null then raise exception 'T1: tabela'; end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'image_path') then raise exception 'T1: imagem'; end if;
  begin
    insert into app.atend_broadcasts (church_id, title, body, audience, scheduled_at) values (v_ch, 'x', '', 'all', now() + interval '1 day');
    raise exception 'T1: comunicado sem texto e sem imagem passou';
  exception when check_violation then null;
  end;
  v_res := v_res || 'T1 ';

  -- T2 permissão: quem não administra cultos/eventos não lê nem grava; outra igreja não
  select ce.id into v_ev from app.church_events ce where ce.church_id = v_ch order by ce.created_at desc limit 1;
  if v_ev is null then raise exception 'TESTE ATEND_WA_4: igreja de teste sem evento'; end if;
  for v_au in select au from t_us loop
    if pg_temp.g_sub(v_au, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'false' then v_sem := v_au; exit; end if;
  end loop;
  if v_sem is not null then
    v_r := pg_temp.g_como(v_sem, format('select app.event_messages_list(%L)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: sem permissão leu: %', v_r; end if;
    v_r := pg_temp.g_como(v_sem, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'texto','oi')));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: sem permissão gravou: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_messages_list(%L)::text', gen_random_uuid()));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: outra igreja: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',gen_random_uuid(),'texto','oi')));
  if v_r not like 'X:%NOT_FOUND%' then raise exception 'T2: evento de fora: %', v_r; end if;
  v_res := v_res || 'T2' || case when v_sem is null then '(sem usuário sem permissão)' else '' end || ' ';

  -- T3 salvar sem programar (envio manual): guarda conteúdo, sem comunicado
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Culto da Família às 19h','publico','members','programar',false)));
  if v_r like 'X:%' or v_r::jsonb #>> '{mensagem,texto}' <> 'Culto da Família às 19h' or v_r::jsonb -> 'acao' <> 'null'::jsonb
     or v_r::jsonb #> '{mensagem,programado}' <> 'null'::jsonb then raise exception 'T3: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_messages_list(%L)::text', v_ch));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb -> 'itens') e where e ->> 'id' = v_ev::text) then raise exception 'T3 lista: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto',repeat('x', 1001))));
  if v_r not like 'X:%TEXT_INVALID%' then raise exception 'T3 texto longo: %', v_r; end if;
  v_res := v_res || 'T3 ';

  -- T4 imagem (só na pasta do evento e existente) + programar = Comunicado ligado ao evento; reprogramar usa o mesmo
  v_img := v_ch || '/eventos/' || v_ev || '/msg-teste.jpg';
  insert into storage.objects (bucket_id, name) values ('2gather-media', v_img);
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'imagem', v_ch || '/eventos/' || gen_random_uuid() || '/x.jpg')));
  if v_r not like 'X:%IMAGE_INVALID%' then raise exception 'T4 pasta: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'imagem', v_ch || '/eventos/' || v_ev || '/nao-existe.jpg')));
  if v_r not like 'X:%IMAGE_NOT_FOUND%' then raise exception 'T4 inexistente: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','','imagem',v_img,'publico','all','programar',true,'quando',now() - interval '1 hour')));
  if v_r not like 'X:%WHEN_INVALID%' then raise exception 'T4 passado: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','','imagem',v_img,'publico','all','programar',true,'quando',now() + interval '1 day')));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'programado' then raise exception 'T4 programar: %', v_r; end if;
  v_b := (v_r::jsonb #>> '{mensagem,programado,id}')::uuid;
  if not exists (select 1 from app.atend_broadcasts where id = v_b and source_type = 'church_event' and source_id = v_ev and image_path = v_img
                   and body = '' and audience = 'all' and status = 'scheduled') then raise exception 'T4: comunicado'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Venha! {nome}','publico','all','programar',true,'quando',now() + interval '2 days')));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'reprogramado' or (v_r::jsonb #>> '{mensagem,programado,id}')::uuid <> v_b
     or v_r::jsonb #>> '{mensagem,imagem}' <> v_img then raise exception 'T4 reprogramar: %', v_r; end if;
  if (select count(*) from app.atend_broadcasts where source_id = v_ev) <> 1 then raise exception 'T4: dois comunicados'; end if;
  v_res := v_res || 'T4 ';

  -- T5 módulo Mensagens: vê a origem, não edita (só pela tela do evento)
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb) e where e ->> 'id' = v_b::text and e #>> '{origem,id}' = v_ev::text
                                     and (e ->> 'imagem')::boolean) then raise exception 'T5 lista: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('id',v_b,'titulo','x','mensagem','y','publico','all','quando',now() + interval '3 days')));
  if v_r not like 'X:%BROADCAST_FROM_EVENT%' then raise exception 'T5: painel editou comunicado do evento: %', v_r; end if;
  v_res := v_res || 'T5 ';

  -- T6 envio com imagem: a fila grava a mensagem como imagem com o caminho do Storage (a Edge assina na hora)
  insert into app.atend_channels (church_id, provider, display_name, connection_status, unofficial_terms_version, unofficial_terms_accepted_at, daily_auto_limit, ai_enabled)
  values (v_ch, 'zapster_qr', 'Teste', 'connected', 'teste', now(), 50, false) returning id into v_k;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  update app.atend_settings set auto_window_start = 6, auto_window_end = 22, auto_max_per_person_day = 5 where church_id = v_ch;
  select cp.person_id into v_p from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.status in ('active','integrated','member','visiting') and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and (select f.allowed from private.atend_person_phone(cp.person_id) f)
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null
                       and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys((select f.digits from private.atend_person_phone(cp.person_id) f)))
   limit 1;
  if v_p is null then raise exception 'TESTE ATEND_WA_4: nenhuma pessoa com WhatsApp e permissão de contato na igreja de teste'; end if;
  if private.atend_broadcast_enqueue((select x from app.atend_broadcasts x where x.id = v_b), (select x from app.atend_channels x where x.id = v_k),
                                     (select x from app.atend_settings x where x.church_id = v_ch), v_p) <> 'enfileirada' then raise exception 'T6: não enfileirou'; end if;
  select message_id into v_msg from app.atend_broadcast_recipients where broadcast_id = v_b and person_id = v_p;
  if not exists (select 1 from app.atend_messages where id = v_msg and msg_type = 'image' and media_ref = 'sto:2gather-media/' || v_img
                   and body like 'Venha! %' and body not like '%{nome}%') then raise exception 'T6: mensagem com imagem'; end if;
  v_res := v_res || 'T6 ';

  -- T7 desligar o envio programado cancela (com motivo) o comunicado e o que não saiu
  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('origem','church_event','id',v_ev,'texto','Venha! {nome}','publico','all','programar',false)));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'cancelado' then raise exception 'T7: %', v_r; end if;
  if not exists (select 1 from app.atend_broadcasts where id = v_b and status = 'cancelled' and cancel_reason is not null) then raise exception 'T7: comunicado'; end if;
  if (select delivery_status from app.atend_messages where id = v_msg) <> 'cancelled' then raise exception 'T7: fila'; end if;
  v_res := v_res || 'T7 ';

  -- T8 enviar agora pelo número da igreja: novo comunicado para agora; sem número conectado recusa
  v_r := pg_temp.g_como(v_master, format('select app.event_message_send_now(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r like 'X:%' or v_r::jsonb ->> 'acao' <> 'programado' or (v_r::jsonb #>> '{mensagem,programado,id}')::uuid = v_b
     or (v_r::jsonb #>> '{mensagem,programado,quando}')::timestamptz > now() then raise exception 'T8: %', v_r; end if;
  update app.atend_channels set connection_status = 'disconnected' where id = v_k;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_send_now(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r not like 'X:%NO_CHANNEL%' then raise exception 'T8 sem número: %', v_r; end if;
  v_res := v_res || 'T8 ';

  -- T9 envio manual: lista um a um (consulta registrada) e marcar como enviada
  v_r := pg_temp.g_como(v_master, format('select app.event_message_recipients(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r like 'X:%' or not exists (select 1 from jsonb_array_elements(v_r::jsonb -> 'itens') e where e ->> 'id' = v_p::text and e ->> 'fone' like '55%')
    then raise exception 'T9 lista: %', left(v_r, 200); end if;
  if not exists (select 1 from app.atend_history where church_id = v_ch and entity_type = 'event_message' and action = 'recipients_viewed') then raise exception 'T9: histórico da consulta'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_mark_manual(%L, %L, %L, %L, 3)::text', v_ch, 'church_event', v_ev, 'zap'));
  if v_r not like 'X:%MODE_INVALID%' then raise exception 'T9 modo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_message_mark_manual(%L, %L, %L, %L, 3)::text', v_ch, 'church_event', v_ev, 'lista'));
  if v_r like 'X:%' or v_r::jsonb #>> '{mensagem,manual,modo}' <> 'lista' or (v_r::jsonb #>> '{mensagem,manual,quantidade}')::int <> 3 then raise exception 'T9 marcar: %', v_r; end if;
  v_res := v_res || 'T9 ';

  -- T10 Storage: pasta eventos grava só quem administra cultos/eventos e só em culto/evento da igreja
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'insert'));
  if v_r <> 'true' then raise exception 'T10: master não grava: %', v_r; end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_ch || '/eventos/' || gen_random_uuid() || '/x.jpg', 'insert'));
  if v_r <> 'false' then raise exception 'T10: gravou em evento inexistente'; end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'delete'));
  if v_r <> 'false' then raise exception 'T10: apagou'; end if;
  if v_sem is not null then
    v_r := pg_temp.g_sub(v_sem, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_img, 'insert'));
    if v_r <> 'false' then raise exception 'T10: sem permissão gravou'; end if;
  end if;
  v_r := pg_temp.g_sub(v_master, format('select private.v39_sto_pode(%L, %L, %L)::text', '2gather-media', v_ch || '/gcs/x/y.jpg', 'insert'));
  if v_r <> 'false' then raise exception 'T10: regra antiga mudou (gcs)'; end if;
  v_res := v_res || 'T10 ';

  -- T11 nada privado aberto
  if has_function_privilege('authenticated', 'private.evmsg_json(app.church_event_messages)', 'execute') then raise exception 'T11: privado aberto'; end if;
  if has_function_privilege('anon', 'app.event_message_save(uuid,jsonb)', 'execute') then raise exception 'T11: anon grava'; end if;
  if has_table_privilege('authenticated', 'app.church_event_messages', 'select') then raise exception 'T11: tabela aberta'; end if;
  v_res := v_res || 'T11 ';
