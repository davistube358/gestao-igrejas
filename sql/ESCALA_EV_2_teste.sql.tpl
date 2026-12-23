do $t$
declare
  v_church uuid; v_min uuid; v_ev uuid; v_outra uuid; v_min_outra uuid;
  v_adm uuid; v_adm_auth uuid; v_vol uuid; v_vol_auth uuid; v_vol_pes uuid; v_out_auth uuid;
  v_song uuid; r jsonb; v_cid uuid; ok text := '';
begin
  select id into v_church from app.churches where name like 'Igreja Demonstra%' limit 1;
  select id into v_min from app.ministries where church_id = v_church and uses_repertoire limit 1;
  if v_min is null then raise exception 'FALHA: nenhum ministerio de musica marcado na demonstracao'; end if;

  -- master da demonstração (administra ministérios)
  select ua.id, ua.auth_user_id into v_adm, v_adm_auth
    from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id and ua.status = 'active' and ua.auth_user_id is not null
   where c.church_id = v_church and c.status = 'active' and private.v32_has_master_profile(ua.id, v_church) limit 1;
  -- discípulo sem vínculo com o ministério vira voluntário dele só neste teste; outro fica de fora
  select ua.id, ua.auth_user_id, ua.person_id into v_vol, v_vol_auth, v_vol_pes
    from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id and ua.status = 'active' and ua.auth_user_id is not null and ua.person_id is not null
    join app.user_profile_assignments u on u.church_user_access_id = c.id and u.valid_until is null and u.is_primary
    join app.access_profiles ap on ap.id = u.profile_id and ap.code in ('disciple', 'volunteer_level')
   where c.church_id = v_church and c.status = 'active'
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_min and mm.person_id = ua.person_id)
     and not exists (select 1 from app.ministries m where m.id = v_min and ua.person_id in (m.leader_person_id, m.assistant_person_id))
   order by ua.id limit 1;
  select ua.auth_user_id into v_out_auth
    from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id and ua.status = 'active' and ua.auth_user_id is not null and ua.person_id is not null
    join app.user_profile_assignments u on u.church_user_access_id = c.id and u.valid_until is null and u.is_primary
    join app.access_profiles ap on ap.id = u.profile_id and ap.code in ('disciple', 'volunteer_level')
   where c.church_id = v_church and c.status = 'active' and ua.id <> v_vol
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_min and mm.person_id = ua.person_id and mm.status = 'active')
     and not exists (select 1 from app.ministries m where m.id = v_min and ua.person_id in (m.leader_person_id, m.assistant_person_id))
   order by ua.id desc limit 1;
  if v_adm is null or v_vol is null or v_out_auth is null then raise exception 'FALHA: faltam usuarios de teste na demonstracao'; end if;

  insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, approved_at, approved_by_user_account_id)
  values (v_church, v_min, v_vol_pes, 'volunteer', 'active', now(), v_adm);
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id)
  values (v_church, 'TESTE EV2', 'ministry', now() + interval '3 days', v_min) returning id into v_ev;

  -- T1 líder/administração cadastra música e coloca no evento
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste EV2', 'artista', 'Banda Teste',
         'tomOriginal', 'D', 'bpm', 144, 'duracao', 305, 'letra', 'https://exemplo.com/l'));
  v_song := (r->>'id')::uuid;
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', ' teste ev2 ', 'artista', 'BANDA TESTE'));
    raise exception 'FALHA T1: aceitou duplicada';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'X', 'artista', 'Y', 'video', 'javascript:alert(1)'));
    raise exception 'FALHA T1: aceitou link invalido';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  perform app.v39_min_event_song_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'musicaId', v_song, 'tom', 'C'));
  perform app.v39_min_event_info_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'paleta', 'Preto', 'cores', jsonb_build_array('#000000'), 'orientacoes', 'Chegar cedo'));
  ok := ok || 'T1 ';

  -- T2 voluntário lê, comenta, mas não cadastra
  reset role;
  perform set_config('request.jwt.claim.sub', v_vol_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_event_extra(v_church, v_min, v_ev);
  if (r->>'podeEditar')::boolean or jsonb_array_length(r->'musicas') <> 1 or r->'musicas'->0->>'tom' <> 'C' or r->'info'->>'paleta' <> 'Preto' then
    raise exception 'FALHA T2: leitura do voluntario %', r; end if;
  if jsonb_array_length(app.v39_min_repertoire(v_church, v_min)->'musicas') < 1 then raise exception 'FALHA T2: repertorio vazio'; end if;
  perform app.v39_min_event_comment(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'texto', 'oi'));
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Z', 'artista', 'Z'));
    raise exception 'FALHA T2: voluntario cadastrou';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_event_song_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'musicaId', v_song, 'remover', true));
    raise exception 'FALHA T2: voluntario retirou musica';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  if (app.v39_min_event_counts(v_church, v_min) @> jsonb_build_array(jsonb_build_object('eventoId', v_ev, 'musicas', 1, 'comentarios', 1))) is not true then
    raise exception 'FALHA T2: contadores'; end if;
  ok := ok || 'T2 ';

  -- T3 quem não é do ministério não entra
  reset role;
  perform set_config('request.jwt.claim.sub', v_out_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_out_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform app.v39_min_event_extra(v_church, v_min, v_ev);
    raise exception 'FALHA T3: pessoa de fora leu';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform 1 from app.ministry_songs;
    raise exception 'FALHA T3: leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || 'T3 ';

  -- T4 histórico, retirar e inativar (nada apagado)
  reset role;
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, staff_role)
  values (v_church, v_min, v_ev, v_vol_pes, 'Vocal');
  set local role authenticated;
  perform app.v39_min_event_song_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'musicaId', v_song, 'remover', true));
  perform app.v39_min_song_set_status(v_church, jsonb_build_object('id', v_song, 'status', 'inactive', 'motivo', 'teste'));
  r := app.v39_min_event_extra(v_church, v_min, v_ev);
  if jsonb_array_length(r->'musicas') <> 0 or (r->'historico') @> '[{"acao":"escalou"}]' is not true then raise exception 'FALHA T4: %', r->'historico'; end if;
  reset role;
  if not exists (select 1 from app.ministry_event_songs where event_id = v_ev and status = 'removed') then raise exception 'FALHA T4: apagou'; end if;
  ok := ok || 'T4 ';

  raise exception 'TESTE ESCALA_EV_2 CONCLUIDO (nada foi gravado): % ok', ok;
end $t$;
