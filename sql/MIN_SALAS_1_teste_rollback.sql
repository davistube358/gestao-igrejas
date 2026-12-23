-- MIN_SALAS_1: TESTE (nada é gravado; termina em erro de propósito)
begin;
-- MIN_SALAS_1: orientações no cadastro de salas do Kids, idade das salas no evento (inclui sala só daquele culto)
-- e lista de locais com as orientações do ministério. Recria 2 funções e cria 1; nenhuma tabela ou dado muda.

create or replace function app.v39_kids_rooms(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries := private.v39_kids_need(p_church_id, p_ministry_id, 'ministries.view');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'nome', r.name, 'unidade', r.age_unit, 'idadeMin', r.min_age, 'idadeMax', r.max_age,
                                                       'genero', r.gender, 'capacidade', r.capacity, 'ordem', r.sort_order, 'status', r.status,
                                                       'orientacoes', r.guidance, 'motivoInativacao', r.inactivation_reason, 'localId', r.location_id, 'localNome', (select l.name from app.church_locations l where l.id = r.location_id)) order by (r.status = 'active') desc, r.sort_order, r.name)
                     from app.kids_rooms r where r.ministry_id = p_ministry_id and r.church_id = p_church_id), '[]'::jsonb);
end $f$;

create or replace function app.v39_min_event_extra(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; v_pes uuid := private.v39_min_esc_me(); v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  e := private.v39_min_ev(p_church_id, m.id, p_event_id);
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object(
    'podeEditar', v_edit, 'usaRepertorio', m.uses_repertoire,
    'musicas', coalesce((
      select jsonb_agg(jsonb_build_object('id', es.id, 'musicaId', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'album', s.album, 'capa', s.cover_url,
               'tom', coalesce(es.key_event, s.key_alt, s.key_original), 'tomOriginal', s.key_original, 'bpm', s.bpm, 'duracao', s.duration_seconds,
               'letra', s.link_lyrics, 'cifra', s.link_chords, 'audio', s.link_audio, 'video', s.link_video,
               'pessoaId', es.leader_person_id, 'pessoa', case when es.leader_person_id is not null then private.v39_min_nome(es.leader_person_id) end)
             order by es.position, es.created_at)
        from app.ministry_event_songs es join app.ministry_songs s on s.id = es.song_id
       where es.event_id = e.id and es.ministry_id = m.id and es.status = 'active'), '[]'::jsonb),
    'comentarios', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'nome', private.v39_min_nome(c.person_id), 'texto', c.body, 'em', c.created_at,
               'meu', coalesce(c.person_id = v_pes, false)) order by c.created_at)
        from app.ministry_event_comments c where c.event_id = e.id and c.ministry_id = m.id and c.removed_at is null), '[]'::jsonb),
    'info', (select jsonb_build_object('paleta', d.palette_name, 'cores', d.palette_colors, 'orientacoes', d.guidance, 'chegada', d.arrival_note)
               from app.ministry_event_details d where d.event_id = e.id and d.ministry_id = m.id),
    'local', (select jsonb_build_object('id', l.id, 'nome', l.name, 'orientacoes', n.guidance)
                from app.church_locations l left join app.ministry_location_notes n on n.location_id = l.id and n.ministry_id = m.id
               where l.id = e.location_id and l.church_id = p_church_id),
    'salas', case when m.kind = 'kids' then coalesce((
      select jsonb_agg(jsonb_build_object('salaId', r.id, 'nome', er.name, 'orientacoes', r.guidance,
               'unidade', er.age_unit, 'idadeMin', er.min_age, 'idadeMax', er.max_age) order by er.sort_order, er.name)
        from app.kids_event_rooms er left join app.kids_rooms r on r.id = er.room_id and r.ministry_id = m.id
       where er.event_id = e.id and er.status <> 'closed'), '[]'::jsonb) end,
    'historico', coalesce((
      select jsonb_agg(x.j order by x.occurred_at desc) from (
        select l.occurred_at, jsonb_build_object('em', l.occurred_at, 'acao', l.action, 'detalhe', l.detail,
                 'por', (select private.v39_min_nome(ua.person_id) from app.user_accounts ua where ua.id = l.by_user_account_id)) j
          from app.ministry_event_log l where l.event_id = e.id and l.ministry_id = m.id
         order by l.occurred_at desc limit 50) x), '[]'::jsonb));
end $f$;


create function app.v39_min_locations(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('podeEditar', v_edit, 'locais', coalesce((
    select jsonb_agg(jsonb_build_object('id', l.id, 'nome', l.name, 'capacidade', l.capacity, 'obs', l.notes, 'status', l.status, 'orientacoes', n.guidance)
           order by l.status, lower(l.name))
      from app.church_locations l left join app.ministry_location_notes n on n.location_id = l.id and n.ministry_id = m.id
     where l.church_id = p_church_id and (l.status = 'active' or v_edit)), '[]'::jsonb));
end $f$;
revoke all on function app.v39_min_locations(uuid, uuid) from public, anon;
grant execute on function app.v39_min_locations(uuid, uuid) to authenticated;

do $t$
declare
  v_church uuid; v_kids uuid; v_min uuid; v_ev uuid; v_sala uuid; v_loc uuid;
  v_adm uuid; v_adm_auth uuid; v_vol uuid; v_vol_auth uuid; v_vol_pes uuid; v_out_auth uuid;
  r jsonb; x jsonb; ok text := '';
begin
  select id into v_church from app.churches where name like 'Igreja Demonstra%' limit 1;
  select id into v_min from app.ministries where church_id = v_church and kind = 'general' and status = 'active' order by name limit 1;
  select id into v_kids from app.ministries where church_id = v_church and kind = 'kids' and status = 'active' limit 1;
  if v_min is null or v_kids is null then raise exception 'FALHA: faltam ministerios na demonstracao'; end if;

  select ua.id, ua.auth_user_id into v_adm, v_adm_auth
    from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id and ua.status = 'active' and ua.auth_user_id is not null
   where c.church_id = v_church and c.status = 'active' and private.v32_has_master_profile(ua.id, v_church) limit 1;
  select ua.id, ua.auth_user_id, ua.person_id into v_vol, v_vol_auth, v_vol_pes
    from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id and ua.status = 'active' and ua.auth_user_id is not null and ua.person_id is not null
    join app.user_profile_assignments u on u.church_user_access_id = c.id and u.valid_until is null and u.is_primary
    join app.access_profiles ap on ap.id = u.profile_id and ap.code in ('disciple', 'volunteer_level')
   where c.church_id = v_church and c.status = 'active'
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_min and mm.person_id = ua.person_id)
     and not exists (select 1 from app.ministries m where m.id = v_min and ua.person_id in (m.leader_person_id, m.assistant_person_id))
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = v_kids and mm.person_id = ua.person_id)
     and not exists (select 1 from app.ministries m where m.id = v_kids and ua.person_id in (m.leader_person_id, m.assistant_person_id))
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
  insert into app.church_locations (church_id, name) values (v_church, 'TESTE LOCAL SALAS') returning id into v_loc;
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id)
  values (v_church, 'TESTE SALAS', 'ministry', now() + interval '3 days', v_kids) returning id into v_ev;
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age)
  values (v_church, v_kids, 'TESTE SALA', 'anos', 3, 5) returning id into v_sala;
  insert into app.kids_event_rooms (church_id, event_id, room_id, name, age_unit, min_age, max_age, sort_order, status)
  values (v_church, v_ev, v_sala, 'TESTE SALA', 'anos', 3, 5, 1, 'open'),
         (v_church, v_ev, null, 'TESTE SO DO CULTO', 'anos', 6, 8, 2, 'open');

  -- T1 líder grava orientação da sala, vê no cadastro e no evento (com idade e a sala só do culto)
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform app.v39_kids_room_guidance_set(v_church, jsonb_build_object('salaId', v_sala, 'orientacoes', 'Lanche sem amendoim'));
  select y into x from jsonb_array_elements(app.v39_kids_rooms(v_church, v_kids)) y where y->>'id' = v_sala::text;
  if x->>'orientacoes' is distinct from 'Lanche sem amendoim' or x->>'idadeMax' <> '5' then raise exception 'FALHA T1 cadastro: %', x; end if;
  r := app.v39_min_event_extra(v_church, v_kids, v_ev)->'salas';
  if jsonb_array_length(r) <> 2 or r->0->>'orientacoes' is distinct from 'Lanche sem amendoim' or r->0->>'idadeMin' <> '3' or r->1->>'salaId' is not null then
    raise exception 'FALHA T1 evento: %', r; end if;
  ok := ok || 'T1 ';

  -- T2 locais: líder grava a orientação e participante lê, sem gravar
  perform app.v39_min_location_note_set(v_church, jsonb_build_object('ministerioId', v_min, 'localId', v_loc, 'orientacoes', 'Roupa preta'));
  reset role;
  perform set_config('request.jwt.claim.sub', v_vol_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_locations(v_church, v_min);
  select y into x from jsonb_array_elements(r->'locais') y where y->>'id' = v_loc::text;
  if (r->>'podeEditar')::boolean or x->>'orientacoes' is distinct from 'Roupa preta' then raise exception 'FALHA T2: %', r; end if;
  begin
    perform app.v39_min_location_note_set(v_church, jsonb_build_object('ministerioId', v_min, 'localId', v_loc, 'orientacoes', 'x'));
    raise exception 'FALHA T2: participante gravou';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_kids_room_guidance_set(v_church, jsonb_build_object('salaId', v_sala, 'orientacoes', 'x'));
    raise exception 'FALHA T2: fora do Kids gravou na sala';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T2 ';

  -- T3 quem não é do ministério não lê
  reset role;
  perform set_config('request.jwt.claim.sub', v_out_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_out_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform app.v39_min_locations(v_church, v_min);
    raise exception 'FALHA T3: leu sem ser do ministerio';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T3 ';
  reset role;
  if has_function_privilege('anon', 'app.v39_min_locations(uuid, uuid)', 'execute') then raise exception 'FALHA T4: anon executa'; end if;
  ok := ok || 'T4 ';

  raise exception 'TESTE MIN_SALAS_1 CONCLUIDO (nada foi gravado): % ok', ok;
end $t$;
rollback;
