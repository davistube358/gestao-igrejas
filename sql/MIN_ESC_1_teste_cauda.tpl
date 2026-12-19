  -- ===================== TESTE =====================
  create function pg_temp.me_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p::text, true) $x$;
  create function pg_temp.me_q(p_sql text) returns jsonb language plpgsql as $x$
    declare v jsonb; begin execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return v; end $x$;
  create function pg_temp.me_err(p_sql text) returns text language plpgsql as $x$
    declare v jsonb; begin
      execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return 'SEM ERRO';
    exception when others then execute 'reset role'; return sqlerrm; end $x$;
  create function pg_temp.me_user(p_ch uuid, p_au uuid, p_nome text, p_user text, out o_pessoa uuid) language plpgsql as $x$
    declare v_ua uuid; v_cua uuid; v_prof uuid; begin
      insert into auth.users (id, email) values (p_au, p_user || '@teste.invalid');
      insert into app.people (full_name) values (p_nome) returning id into o_pessoa;
      insert into app.church_people (church_id, person_id, status) values (p_ch, o_pessoa, 'active');
      insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (p_au, o_pessoa, 'active', now(), p_user) returning id into v_ua;
      insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (p_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
      select id into v_prof from app.access_profiles where code = 'disciple';
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
    end $x$;
  create function pg_temp.me_avisos(p uuid, p_tipo text) returns integer language sql as $x$
    select count(*)::int from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id where ua.person_id = p and n.notification_type = p_tipo $x$;

  v_ch := gen_random_uuid();
  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste MIN_ESC_1', 'teste-minesc1-' || left(v_ch::text, 8), 'America/Sao_Paulo');
  v_p_l := (select o_pessoa from pg_temp.me_user(v_ch, v_au_l, 'ME Lider', 'mel'));
  v_p_a := (select o_pessoa from pg_temp.me_user(v_ch, v_au_a, 'ME Membro A', 'mea'));
  v_p_b := (select o_pessoa from pg_temp.me_user(v_ch, v_au_b, 'ME Membro B', 'meb'));
  v_p_c := (select o_pessoa from pg_temp.me_user(v_ch, v_au_c, 'ME Fora da Equipe', 'mec'));
  select id into v_ua from app.user_accounts where person_id = v_p_l;
  insert into app.ministries (church_id, name, status, kind, leader_person_id, created_by_user_account_id) values (v_ch, 'Louvor Teste', 'active', 'general', v_p_l, v_ua) returning id into v_min;
  insert into app.ministries (church_id, name, status, kind, leader_person_id, created_by_user_account_id) values (v_ch, 'Kids Teste', 'active', 'kids', v_p_l, v_ua) returning id into v_kids;
  insert into app.ministry_functions (ministry_id, name) values (v_min, 'Guitarra') returning id into v_fn;
  insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, approved_at, approved_by_user_account_id) values
    (v_ch, v_min, v_p_a, 'volunteer', 'active', now(), v_ua), (v_ch, v_min, v_p_b, 'volunteer', 'active', now(), v_ua);
  insert into app.church_events (church_id, name, event_type, starts_at, status, ministry_id, visibility)
    values (v_ch, 'Ensaio Teste', 'ministry', (date_trunc('day', now() at time zone 'America/Sao_Paulo') + interval '5 days 12 hours') at time zone 'America/Sao_Paulo', 'planned', v_min, 'church') returning id into v_ev;
  v_dia := ((now() at time zone 'America/Sao_Paulo')::date + 5);

  -- T1 membro marca o dia; só ele vê o próprio
  perform pg_temp.me_as(v_au_a);
  r := pg_temp.me_q(format('app.v39_min_unavail_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'marcar', jsonb_build_array(jsonb_build_object('dia', v_dia + 1, 'motivo', 'Viagem')))));
  if (r->>'ok')::boolean is not true or jsonb_array_length(r->'dias') <> 1 then raise exception 'T1 falhou: %', r; end if;
  perform pg_temp.me_as(v_au_b);
  r := pg_temp.me_q(format('app.v39_min_unavail_my(%L, %L)', v_ch, v_min));
  if jsonb_array_length(r->'dias') <> 0 then raise exception 'T1b: B viu dia de A: %', r; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2 só o líder vê a equipe (membro comum e quem está fora não)
  perform pg_temp.me_as(v_au_a);
  v_txt := pg_temp.me_err(format('app.v39_min_unavail_team(%L, %L)', v_ch, v_min));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T2a: membro comum viu a equipe (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_c);
  v_txt := pg_temp.me_err(format('app.v39_min_unavail_team(%L, %L)', v_ch, v_min));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T2b: de fora viu a equipe (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_unavail_team(%L, %L)', v_ch, v_min));
  if jsonb_array_length(r) <> 1 or r->0->>'motivo' <> 'Viagem' then raise exception 'T2c: líder não viu: %', r; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 de fora da equipe não marca; dia passado recusado
  perform pg_temp.me_as(v_au_c);
  v_txt := pg_temp.me_err(format('app.v39_min_unavail_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'marcar', jsonb_build_array(jsonb_build_object('dia', v_dia)))));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T3a: (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_a);
  v_txt := pg_temp.me_err(format('app.v39_min_unavail_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'marcar', jsonb_build_array(jsonb_build_object('dia', v_dia - 30)))));
  if v_txt <> 'MIN_UNAVAIL_DATE_INVALID' then raise exception 'T3b: (%)', v_txt; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 líder escala A (Guitarra) e B (livre); C (fora da equipe) é recusado; Kids recusa (tem salas); membro comum não escala
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe',
         jsonb_build_array(jsonb_build_object('pessoaId', v_p_a, 'funcaoId', v_fn), jsonb_build_object('pessoaId', v_p_b, 'funcao', 'Apoio')))));
  if jsonb_array_length(r->'equipe') <> 2 or pg_temp.me_avisos(v_p_a, 'min_escala') <> 1 or pg_temp.me_avisos(v_p_b, 'min_escala') <> 1 then raise exception 'T4a: %', r; end if;
  if not exists (select 1 from jsonb_array_elements(r->'equipe') x where x->>'nome' = 'ME Membro A' and x->>'funcao' = 'Guitarra') then raise exception 'T4b função: %', r; end if;
  v_txt := pg_temp.me_err(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p_c)))));
  if v_txt <> 'MIN_STAFF_NOT_MEMBER' then raise exception 'T4c: (%)', v_txt; end if;
  v_txt := pg_temp.me_err(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_kids, 'eventoId', v_ev, 'equipe', '[]'::jsonb)));
  if v_txt <> 'MIN_USE_KIDS_ROOMS' then raise exception 'T4d: (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_a);
  v_txt := pg_temp.me_err(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', '[]'::jsonb)));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T4e: membro comum escalou (%)', v_txt; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 A marca indisponível no dia em que está escalado: conflito + líder avisado; líder vê o alerta, B não
  r := pg_temp.me_q(format('app.v39_min_unavail_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'marcar', jsonb_build_array(jsonb_build_object('dia', v_dia, 'motivo', 'Prova')))));
  if jsonb_array_length(r->'conflitos') <> 1 or pg_temp.me_avisos(v_p_l, 'min_indisponivel_escalado') <> 1 then raise exception 'T5a: %', r; end if;
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_event_staff(%L, %L, %L)', v_ch, v_min, v_ev));
  if not exists (select 1 from jsonb_array_elements(r->'equipe') x where x->>'nome' = 'ME Membro A' and (x->>'indisponivel')::boolean) then raise exception 'T5b: %', r; end if;
  perform pg_temp.me_as(v_au_b);
  r := pg_temp.me_q(format('app.v39_min_event_staff(%L, %L, %L)', v_ch, v_min, v_ev));
  if exists (select 1 from jsonb_array_elements(r->'equipe') x where x->'indisponivel' is not null and x->>'indisponivel' <> 'null') then raise exception 'T5c: voluntário viu indisponibilidade: %', r; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 confirmar / recusar (motivo obrigatório; só a própria pessoa)
  perform pg_temp.me_as(v_au_a);
  r := pg_temp.me_q(format('app.v39_min_my_schedule(%L)', v_ch));
  if jsonb_array_length(r->'escalas') <> 1 then raise exception 'T6a: %', r; end if;
  v_staff_a := (r->'escalas'->0->>'staffId')::uuid;
  r := pg_temp.me_q(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_staff_a, 'resposta', 'confirmed')));
  perform pg_temp.me_as(v_au_b);
  v_staff_b := (pg_temp.me_q(format('app.v39_min_my_schedule(%L)', v_ch))->'escalas'->0->>'staffId')::uuid;
  v_txt := pg_temp.me_err(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_staff_b, 'resposta', 'declined')));
  if v_txt <> 'REASON_REQUIRED' then raise exception 'T6b: (%)', v_txt; end if;
  v_txt := pg_temp.me_err(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_staff_a, 'resposta', 'declined', 'motivo', 'x')));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T6c: B respondeu por A (%)', v_txt; end if;
  perform pg_temp.me_q(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_staff_b, 'resposta', 'declined', 'motivo', 'Doente')));
  if pg_temp.me_avisos(v_p_l, 'min_escala_recusa') <> 1 then raise exception 'T6d: líder não foi avisado'; end if;
  v_res := v_res || 'T6 ok; ';

  -- T7 resumo da agenda
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_schedule_summary(%L, %L)', v_ch, v_min));
  if (r->0->>'total')::int <> 2 or (r->0->>'confirmados')::int <> 1 or (r->0->>'recusados')::int <> 1 then raise exception 'T7: %', r; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8 líder retira B: B é avisado; nada some (fica removed)
  r := pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p_a, 'funcaoId', v_fn)))));
  if jsonb_array_length(r->'equipe') <> 1 or pg_temp.me_avisos(v_p_b, 'min_escala_removida') <> 1 then raise exception 'T8a: %', r; end if;
  if (select count(*) from app.ministry_event_staff where event_id = v_ev and person_id = v_p_b and status = 'removed') <> 1 then raise exception 'T8b: linha de B sumiu'; end if;
  v_res := v_res || 'T8 ok; ';

  -- T9 A sai da equipe: escala futura sai sozinha
  update app.ministry_memberships set status = 'ended', ended_at = now(), end_reason = 'teste' where ministry_id = v_min and person_id = v_p_a;
  if (select count(*) from app.ministry_event_staff where event_id = v_ev and person_id = v_p_a and status = 'active') <> 0 then raise exception 'T9: A continua escalado'; end if;
  v_res := v_res || 'T9 ok; ';

  -- T10 desmarcar mantém a linha (cancelled) e apagar é proibido
  update app.ministry_memberships set status = 'active', ended_at = null, end_reason = null, approved_at = now(), approved_by_user_account_id = v_ua where ministry_id = v_min and person_id = v_p_a;
  perform pg_temp.me_as(v_au_a);
  r := pg_temp.me_q(format('app.v39_min_unavail_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'desmarcar', jsonb_build_array(v_dia, v_dia + 1))));
  if jsonb_array_length(r->'dias') <> 0 or (select count(*) from app.ministry_unavailable_days where person_id = v_p_a and status = 'cancelled') <> 2 then raise exception 'T10a: %', r; end if;
  begin delete from app.ministry_unavailable_days where person_id = v_p_a; raise exception 'T10b: apagou'; exception when others then if sqlerrm <> 'MIN_ESC_NO_DELETE' then raise; end if; end;
  v_res := v_res || 'T10 ok';

  raise exception 'TESTE MIN_ESC_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
