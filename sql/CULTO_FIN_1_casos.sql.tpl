  -- usuários de teste (dentro da transação): uma discípula vira Secretaria e outra vira Tesouraria
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason) values
    ('6a44fa80-d590-4af6-8a45-1ae277600e6e', 'f32eb7ae-46cb-4e93-af83-3bf1d443a47c', 'teste CULTO_FIN_1'),
    ('defed08f-2b8e-477d-af25-a3658a012bee', '4b574d9d-82b9-4807-a0d3-45d25b533467', 'teste CULTO_FIN_1');

  -- evento futuro da igreja (o encerrado há mais de 24 h é travado pela TRAVA24)
  -- (a demo não tem evento futuro: cria um culto e um evento do Kids dentro da transação)
  insert into app.church_events (church_id, name, event_type, starts_at, status) values (v_ch, 'Culto teste CULTO_FIN_1', 'Culto', now() + interval '2 days', 'planned')
  returning id into v_ev;

  -- T0 permissões padrão (regra única de Módulos e níveis) e chaves do menu
  perform pg_temp.ok((pg_temp.q(v_master, $s$select to_jsonb(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'))$s$, false))::text = 'true', 'T0 master ve');
  perform pg_temp.ok((pg_temp.q(v_pastor, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, false]', 'T0 pastor ve e nao lanca');
  perform pg_temp.ok((pg_temp.q(v_sec, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, true]', 'T0 secretaria ve e lanca');
  perform pg_temp.ok((pg_temp.q(v_tes, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, true]', 'T0 tesouraria ve e lanca');
  perform pg_temp.ok((pg_temp.q(v_lider, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[false, false]', 'T0 lider de GC sem nada');
  perform pg_temp.ok((pg_temp.q(v_super, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[false, false]', 'T0 supervisor sem nada');
  r := pg_temp.q(v_tes, $s$select app.v39_my_menu('dec0de00-0000-4000-8000-000000000001')->'chaves'$s$);
  perform pg_temp.ok(r->>'cultoValores' = 'true' and r->>'cultoValoresVer' = 'true', 'T0 menu da tesouraria: ' || r::text);
  r := pg_temp.q(v_pastor, $s$select app.v39_my_menu('dec0de00-0000-4000-8000-000000000001')->'chaves'$s$);
  perform pg_temp.ok(r->>'cultoValores' = 'false' and r->>'cultoValoresVer' = 'true', 'T0 menu do pastor: ' || r::text);
  v_res := v_res || 'T0 ';

  -- T1 secretaria lança valores e dados do culto
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"100,50","oferta":"20","outras":"5","presentes":"80","tema":"Fe","pregador":"Ana"}')$s$, v_ev));
  perform pg_temp.ok(r->>'tithe_amount' = '100.50' and r->>'attendance_total' = '80' and r->>'theme' = 'Fe', 'T1 secretaria gravou: ' || r::text);
  v_res := v_res || 'T1 ';

  -- T2 tesouraria muda valores; presença e tema não mudam
  r := pg_temp.q(v_tes, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"200","oferta":"20","outras":"5","presentes":"999","tema":"X"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '80' and r->>'theme' = 'Fe', 'T2 tesouraria so valores: ' || r::text);
  v_res := v_res || 'T2 ';

  -- T3 pastor muda presença; valores não mudam
  r := pg_temp.q(v_pastor, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"1","presentes":"50"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '50', 'T3 pastor so presenca: ' || r::text);
  v_res := v_res || 'T3 ';

  -- T4 líder de GC e supervisor não gravam
  r := pg_temp.q(v_lider, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"9"}')$s$, v_ev));
  perform pg_temp.ok(r->>'erro' like 'PERMISSION_DENIED%', 'T4 lider recusado: ' || r::text);
  r := pg_temp.q(v_super, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"presentes":"9"}')$s$, v_ev));
  perform pg_temp.ok(r->>'erro' like 'PERMISSION_DENIED%', 'T4 supervisor recusado: ' || r::text);
  v_res := v_res || 'T4 ';

  -- T5 leitura: líder vê presença sem valores; pastor vê valores
  r := pg_temp.q(v_lider, $s$select app.v39_list_event_summaries('dec0de00-0000-4000-8000-000000000001')$s$);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev::text and x->>'dizimo' = '' and x->>'oferta' = '' and x->>'outras' = '' and x->>'presentes' = '50' and x->>'tema' = 'Fe'), 'T5 lider sem valores');
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(r) x where x->>'dizimo' <> '' or x->>'oferta' <> '' or x->>'outras' <> ''), 'T5 lider nao ve valor de nenhum culto');
  r := pg_temp.q(v_pastor, $s$select app.v39_list_event_summaries('dec0de00-0000-4000-8000-000000000001')$s$);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev::text and x->>'dizimo' = '200.00' and x->>'oferta' = '20.00'), 'T5 pastor ve valores');
  v_res := v_res || 'T5 ';

  -- T6 campo que não veio fica como estava (antes virava vazio)
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"recados":"Avisos"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '50' and r->>'theme' = 'Fe' and r->>'announcements' = 'Avisos' and r->'extra'->>'pregador' = 'Ana', 'T6 manteve o resto: ' || r::text);
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"outras":""}')$s$, v_ev));
  perform pg_temp.ok(r->>'other_amount' is null and (r->>'tithe_amount')::numeric = 200, 'T6 vazio limpa so o campo: ' || r::text);
  v_res := v_res || 'T6 ';

  -- T7 mudança de valor foi para a auditoria (3 mudanças: T1, T2, T6)
  perform pg_temp.ok((select count(*) from audit.events where entity_id = v_ev::text and action = 'event_values_updated') = 3, 'T7 auditoria dos valores');
  v_res := v_res || 'T7 ';

  -- T8 agenda do ministério: líder do Kids vê presença do evento, não os valores
  insert into app.church_events (church_id, ministry_id, name, event_type, starts_at, status) values (v_ch, v_min_kids, 'Kids teste CULTO_FIN_1', 'Kids', now() + interval '3 days', 'planned')
  returning id into v_kev;
  if v_kev is not null then
    insert into app.church_event_summaries (source, record_id, church_id, tithe_amount, offering_amount, attendance_total)
    values ('church_events', v_kev, v_ch, 77, 33, 12)
    on conflict (source, record_id) do update set tithe_amount = 77, offering_amount = 33, attendance_total = 12;
    r := pg_temp.q(v_daniela, format($s$select app.v39_min_events('dec0de00-0000-4000-8000-000000000001', %L, now()::date - 400, now()::date + 400)$s$, v_min_kids));
    perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_kev::text and x->'resumo'->>'presentes' = '12' and x->'resumo'->>'dizimo' is null and x->'resumo'->>'oferta' is null), 'T8 lider do Kids sem valores: ' || left(r::text, 300));
    v_res := v_res || 'T8 ';
  else
    v_res := v_res || 'T8(sem evento do Kids) ';
  end if;
