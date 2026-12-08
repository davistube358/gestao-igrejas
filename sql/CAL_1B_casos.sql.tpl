  -- ===================== casos do CAL_1B =====================
  -- T0 permissões padrão
  perform pg_temp.ok((pg_temp.q(v_pastor, format('select to_jsonb(private.v39_pode(%L, ''worship.events.approve''))', v_ch), false))::boolean, 'T0 pastor aprova');
  perform pg_temp.ok((pg_temp.q(v_pastor, format('select to_jsonb(private.v39_pode(%L, ''worship.locations.manage''))', v_ch), false))::boolean, 'T0 pastor cadastra locais');
  perform pg_temp.ok(not (pg_temp.q(v_rafael, format('select to_jsonb(private.v39_pode(%L, ''worship.events.approve''))', v_ch), false))::boolean, 'T0 discípulo líder da Música não aprova');
  perform pg_temp.ok((pg_temp.q(v_marcos, format('select to_jsonb(private.v39_pode(%L, ''worship.events.leadership_view''))', v_ch), false))::boolean, 'T0 líder de GC vê liderança');
  perform pg_temp.ok(not (pg_temp.q(v_camila, format('select to_jsonb(private.v39_pode(%L, ''worship.events.leadership_view''))', v_ch), false))::boolean, 'T0 discípula não vê liderança');
  v_res := v_res || 'T0 ';

  -- T1 Locais: quem não tem a função não cadastra; nome repetido é recusado; todos veem os ativos
  r := pg_temp.q(v_rafael, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Templo"}'));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T1 rafael não cadastra local: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Templo","capacidade":"300"}')); v_templo := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Sala 2"}')); v_sala2 := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Sala Kids"}')); v_salak := (r->>'id')::uuid;
  perform pg_temp.ok(v_templo is not null and v_sala2 is not null and v_salak is not null, 'T1 pastor cadastra 3 locais');
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":" templo "}'));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_DUPLICATE%', 'T1 nome repetido: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_locais(%L)', v_ch));
  perform pg_temp.ok(jsonb_array_length(r->'locais') = 3 and not (r->>'podeGerir')::boolean, 'T1 camila vê 3 locais e não gere: ' || r::text);
  v_res := v_res || 'T1 ';

  -- T2 culto no Templo (D 19h-21h): local gravado e eventos dos ministérios criados junto
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '19:00', 'fim', '21:00', 'localId', v_templo)));
  v_culto := (r->>'id')::uuid;
  perform pg_temp.ok(v_culto is not null and (r->>'location_id')::uuid = v_templo and r->>'location_text' = 'Templo', 'T2 culto com local: ' || r::text);
  select id into v_mus from app.church_events where parent_event_id = v_culto and ministry_id = v_min_mus;
  select id into v_kidsev from app.church_events where parent_event_id = v_culto and ministry_id = v_min_kids;
  perform pg_temp.ok(v_mus is not null and v_kidsev is not null, 'T2 eventos da Música e do Kids criados com o culto');
  v_res := v_res || 'T2 ';

  -- T3 choque no Templo: 20h-22h bloqueia (mensagem com o culto); 21h-22h encosta e passa
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência X', 'tipo', 'Evento', 'data', v_d, 'inicio', '20:00', 'fim', '22:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Culto CAL1B%' and r->>'erro' like '%19:00%21:00%', 'T3 choque: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência Y', 'tipo', 'Evento', 'data', v_d, 'inicio', '21:00', 'fim', '22:00', 'localId', v_templo)));
  v_conf := (r->>'id')::uuid;
  perform pg_temp.ok(v_conf is not null, 'T3 encostar (21h) passa: ' || r::text);
  v_res := v_res || 'T3 ';

  -- T4 mesmo culto não se choca: a Música que acompanha o culto usa o Templo
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_mus, 'localId', v_templo)));
  perform pg_temp.ok(r->>'ok' = 'true' and (select location_id from app.church_events where id = v_mus) = v_templo, 'T4 Música do culto no Templo: ' || r::text);
  v_res := v_res || 'T4 ';

  -- T5 evento próprio da Música para a igreja toda: pendente; no Templo às 18h-19h30 choca com o culto
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Ensaio aberto',
         'data', v_d, 'inicio', '17:00', 'fim', '18:30', 'localId', v_sala2, 'visibilidade', 'church')));
  v_ens := (r->>'id')::uuid;
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'pending' and (select visibility from app.church_events where id = v_ens) = 'church'
                     and (select location_text from app.church_events where id = v_ens) = 'Sala 2', 'T5 ensaio pendente: ' || r::text);
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Ensaio 2',
         'data', v_d, 'inicio', '18:00', 'fim', '19:30', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Culto CAL1B%', 'T5 choque com o culto: ' || r::text);
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'X', 'data', v_d, 'visibilidade', 'todos')));
  perform pg_temp.ok(r->>'erro' like '%VISIBILITY_INVALID%', 'T5 quem vê inválido: ' || r::text);
  v_res := v_res || 'T5 ';

  -- T6 privacidade: evento só da Música (10h-11h, Sala 2); a líder do Kids não vê o título no choque
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Reunião interna',
         'data', v_d, 'inicio', '10:00', 'fim', '11:00', 'localId', v_sala2)));
  v_int := (r->>'id')::uuid;
  perform pg_temp.ok((select visibility from app.church_events where id = v_int) = 'ministry' and (select approval_status from app.church_events where id = v_int) is null, 'T6 padrão = só o ministério');
  r := pg_temp.q(v_daniela, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_kids, 'nome', 'Treino Kids',
         'data', v_d, 'inicio', '10:30', 'fim', '11:30', 'localId', v_sala2)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%um evento reservado%' and r->>'erro' like '%Música%' and r->>'erro' not like '%Reunião interna%', 'T6 título escondido: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_local_livre(%L, %L, %L, ''10:00'', ''11:00'')', v_ch, v_sala2, v_d));
  perform pg_temp.ok(not (r->>'livre')::boolean and r->'conflitos'->0->>'titulo' = 'um evento reservado', 'T6 local_livre da camila: ' || r::text);
  v_res := v_res || 'T6 ';

  -- T7 quem vê no calendário: liderança e igreja toda
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Planejamento',
         'data', v_d, 'inicio', '08:00', 'fim', '09:00', 'visibilidade', 'leadership')));
  v_plan := (r->>'id')::uuid;
  r := pg_temp.q(v_marcos, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Planejamento%' and r::text not like '%Reunião interna%' and r::text not like '%Ensaio aberto%', 'T7 líder de GC: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text not like '%Planejamento%' and r::text not like '%Reunião interna%' and r::text not like '%Ensaio aberto%', 'T7 discípula: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Planejamento%' and r::text like '%Reunião interna%' and r::text like '%Ensaio aberto%', 'T7 pastor vê tudo');
  v_res := v_res || 'T7 ';

  -- T8 aprovação
  r := pg_temp.q(v_camila, format('select app.v39_cal_aprovacoes(%L)', v_ch));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T8 camila não lista aprovações');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_aprovacoes(%L)', v_ch));
  perform pg_temp.ok(r::text like '%Ensaio aberto%' and r::text like '%Sala 2%', 'T8 pastor lista: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''recusar'', '''')', v_ch, v_ens));
  perform pg_temp.ok(r->>'erro' like '%REASON_REQUIRED%', 'T8 recusar sem motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''aprovar'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'aprovacao' = 'approved', 'T8 aprovado: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Ensaio aberto%', 'T8 aprovado aparece para a igreja toda');
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_ens, 'nome', 'Ensaio aberto', 'data', v_d,
         'inicio', '17:00', 'fim', '18:30', 'localId', v_sala2, 'obs', 'tragam instrumentos')));
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'approved', 'T8 mudar só a observação mantém aprovado');
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_ens, 'nome', 'Ensaio aberto', 'data', v_d,
         'inicio', '16:00', 'fim', '18:30', 'localId', v_sala2)));
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'pending', 'T8 mudar o horário volta para pendente');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''recusar'', ''Sala ocupada pela limpeza'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'aprovacao' = 'rejected' and (select approval_reason from app.church_events where id = v_ens) = 'Sala ocupada pela limpeza', 'T8 recusado com motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_local_livre(%L, %L, %L, ''16:00'', ''18:30'')', v_ch, v_sala2, v_d));
  perform pg_temp.ok((r->>'livre')::boolean, 'T8 recusado libera o local: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''aprovar'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'erro' like '%EVENT_NOT_PENDING%', 'T8 decidir de novo');
  r := pg_temp.q(v_master, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Louvor na praça',
         'data', v_d + 1, 'inicio', '15:00', 'fim', '16:00', 'visibilidade', 'church')));
  perform pg_temp.ok((select approval_status from app.church_events where id = (r->>'id')::uuid) = 'approved', 'T8 master marca igreja toda: aprovado direto');
  r := pg_temp.q(v_rafael, format('select app.v39_min_events(%L, %L, %L, %L)', v_ch, v_min_mus, v_d, v_d));
  perform pg_temp.ok(r::text like '%"localNome": "Sala 2"%' and r::text like '%"aprovacao": "rejected"%' and r::text like '%Sala ocupada pela limpeza%', 'T8 v39_min_events traz local e aprovação: ' || left(r::text, 300));
  v_res := v_res || 'T8 ';

  -- T9 sala do Kids reserva o local no horário do culto
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age) values (v_ch, v_min_kids, 'Sala CAL1B', 'anos', 3, 5) returning id into v_kroom;
  r := pg_temp.q(v_rafael, format('select app.v39_kids_sala_local(%L, %L, %L)', v_ch, v_kroom, v_salak));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T9 líder da Música não mexe na sala do Kids: ' || r::text);
  r := pg_temp.q(v_daniela, format('select app.v39_kids_sala_local(%L, %L, %L)', v_ch, v_kroom, v_salak));
  perform pg_temp.ok(r->>'ok' = 'true', 'T9 líder do Kids liga a sala ao local: ' || r::text);
  insert into app.kids_event_rooms (church_id, event_id, room_id, name, age_unit, min_age, max_age) values (v_ch, v_kidsev, v_kroom, 'Sala CAL1B', 'anos', 3, 5);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Reunião de pais', 'tipo', 'Evento', 'data', v_d, 'inicio', '19:30', 'fim', '20:30', 'localId', v_salak)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%sala Sala CAL1B%', 'T9 sala do Kids reserva: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Reunião de pais', 'tipo', 'Evento', 'data', v_d, 'inicio', '08:00', 'fim', '09:00', 'localId', v_salak)));
  v_pais := (r->>'id')::uuid;
  perform pg_temp.ok(v_pais is not null, 'T9 de manhã a Sala Kids está livre: ' || r::text);
  v_res := v_res || 'T9 ';

  -- T10 inativar local: com reserva futura ou sala do Kids não pode; sem motivo não pode; inativo não é escolhido
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', ''reforma'')', v_ch, v_salak));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_HAS_RESERVATIONS%', 'T10 com reserva futura: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Cantina"}')); v_cant := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', '''')', v_ch, v_cant));
  perform pg_temp.ok(r->>'erro' like '%REASON_REQUIRED%', 'T10 sem motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', ''Em reforma'')', v_ch, v_cant));
  perform pg_temp.ok(r->>'status' = 'inactive', 'T10 inativado: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Café', 'tipo', 'Evento', 'data', v_d, 'inicio', '07:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_INVALID%', 'T10 local inativo recusado: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_locais(%L)', v_ch));
  perform pg_temp.ok(r::text not like '%Cantina%', 'T10 inativo some para quem não gere');
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''active'')', v_ch, v_cant));
  perform pg_temp.ok(r->>'status' = 'active', 'T10 reativado');
  v_res := v_res || 'T10 ';

  -- T11 sem término reserva até o fim do dia
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Vigília', 'tipo', 'Evento', 'data', v_d + 2, 'inicio', '14:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'id' is not null, 'T11 sem término gravado');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Noite', 'tipo', 'Evento', 'data', v_d + 2, 'inicio', '22:00', 'fim', '23:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%', 'T11 22h choca com quem não tem término: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Manhã seguinte', 'tipo', 'Evento', 'data', v_d + 3, 'inicio', '00:00', 'fim', '01:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'id' is not null, 'T11 dia seguinte livre: ' || r::text);
  v_res := v_res || 'T11 ';

  -- T12 mover o culto: os eventos do culto vão junto sem se chocar; 20h choca com a Conferência Y (21h-22h)
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'localId', v_templo)));
  perform pg_temp.ok(r->>'id' is not null and (select starts_at from app.church_events where id = v_mus) = (select starts_at from app.church_events where id = v_culto), 'T12 culto e Música movidos juntos: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '20:00', 'fim', '22:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Conferência Y%', 'T12 mover para 20h choca: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'obs', 'sem a chave do local')));
  perform pg_temp.ok((select location_id from app.church_events where id = v_culto) = v_templo, 'T12 salvar sem a chave do local mantém o local');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'deleted', true, 'motivo', 'teste')));
  perform pg_temp.ok((select status from app.church_events where id = v_mus) = 'cancelled', 'T12 culto cancelado cancela a Música');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência Z', 'tipo', 'Evento', 'data', v_d, 'inicio', '19:00', 'fim', '20:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'id' is not null, 'T12 culto cancelado libera o Templo: ' || r::text);
  v_res := v_res || 'T12 ';
