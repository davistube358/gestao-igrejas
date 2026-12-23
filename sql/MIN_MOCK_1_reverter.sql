-- MIN_MOCK_1: REVERTER. Volta às funções anteriores e remove as novas; a tabela e as colunas ficam (nada é apagado).
begin;
drop function if exists app.v39_kids_event_room_guidance_set(uuid, jsonb);
drop function if exists app.v39_min_event_remind(uuid, jsonb);
drop function if exists app.v39_min_spot_save(uuid, jsonb);

create or replace function app.v39_min_repertoire(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('usa', m.uses_repertoire, 'podeEditar', v_edit, 'musicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'tema', s.theme, 'pasta', s.folder, 'album', s.album, 'capa', s.cover_url,
             'tomOriginal', s.key_original, 'tomAlterado', s.key_alt, 'bpm', s.bpm, 'duracao', s.duration_seconds,
             'letra', s.link_lyrics, 'cifra', s.link_chords, 'audio', s.link_audio, 'video', s.link_video, 'status', s.status,
             'destaque', to_jsonb(s.highlight_function_ids),
             'destaqueNomes', coalesce((select jsonb_agg(f.name order by f.name) from app.ministry_functions f
                                         where f.ministry_id = m.id and f.id = any (s.highlight_function_ids)), '[]'::jsonb))
           order by lower(s.title), lower(s.artist))
      from app.ministry_songs s where s.ministry_id = m.id and (s.status = 'active' or v_edit)), '[]'::jsonb));
end $f$;

create or replace function app.v39_min_song_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  m app.ministries; v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid;
  v_nome text := nullif(btrim(p->>'nome'), ''); v_art text := nullif(btrim(p->>'artista'), '');
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  if not m.uses_repertoire then perform app.raise_domain_error('MIN_REPERTOIRE_OFF', 'Este ministerio nao usa repertorio'); end if;
  if v_nome is null or v_art is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe o nome e o grupo ou banda'); end if;
  if exists (select 1 from app.ministry_songs where ministry_id = m.id and lower(btrim(title)) = lower(v_nome)
              and lower(btrim(artist)) = lower(v_art) and id is distinct from v_id) then
    perform app.raise_domain_error('MIN_SONG_DUPLICATE', 'Esta musica deste grupo ja esta no repertorio');
  end if;
  if exists (select 1 from unnest(array['letra','cifra','audio','video']) k
              where nullif(btrim(p->>k), '') is not null and btrim(p->>k) !~* '^https?://[^ ]+$') then
    perform app.raise_domain_error('MIN_LINK_INVALID', 'O link precisa comecar com http:// ou https://');
  end if;
  if nullif(btrim(p->>'capa'), '') is not null and btrim(p->>'capa') !~* '^https://[^ ]+$' then
    perform app.raise_domain_error('MIN_LINK_INVALID', 'A capa precisa ser um endereco https://');
  end if;
  if p ? 'destaque' and (jsonb_typeof(p->'destaque') <> 'array' or exists (
       select 1 from jsonb_array_elements_text(case when jsonb_typeof(p->'destaque') = 'array' then p->'destaque' else '[]'::jsonb end) d
        where not exists (select 1 from app.ministry_functions f where f.ministry_id = m.id and f.id::text = d))) then
    perform app.raise_domain_error('MIN_FUNCTION_INVALID', 'Funcao em destaque nao e deste ministerio');
  end if;
  if v_id is null then
    insert into app.ministry_songs (church_id, ministry_id, title, artist, created_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_art, v_me) returning id into v_id;
  elsif not exists (select 1 from app.ministry_songs where id = v_id and ministry_id = m.id and church_id = p_church_id) then
    perform app.raise_domain_error('MIN_SONG_NOT_FOUND', 'Musica nao encontrada');
  end if;
  update app.ministry_songs set title = v_nome, artist = v_art,
    album = nullif(btrim(p->>'album'), ''), cover_url = nullif(btrim(p->>'capa'), ''),
    classification = nullif(btrim(p->>'classificacao'), ''), folder = nullif(btrim(p->>'pasta'), ''),
    highlight_function_ids = case when p ? 'destaque'
      then array(select distinct d::uuid from jsonb_array_elements_text(p->'destaque') d) else highlight_function_ids end,
    theme = case when p ? 'tema' then nullif(btrim(p->>'tema'), '') else theme end,
    key_original = nullif(btrim(p->>'tomOriginal'), ''), key_alt = nullif(btrim(p->>'tomAlterado'), ''),
    bpm = nullif(p->>'bpm', '')::int, duration_seconds = nullif(p->>'duracao', '')::int,
    link_lyrics = nullif(btrim(p->>'letra'), ''), link_chords = nullif(btrim(p->>'cifra'), ''),
    link_audio = nullif(btrim(p->>'audio'), ''), link_video = nullif(btrim(p->>'video'), ''),
    updated_at = now(), updated_by_user_account_id = v_me
  where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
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

create or replace function app.v39_min_gen_context(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, p_event_id);
  if not m.uses_repertoire then perform app.raise_domain_error('MIN_REPERTOIRE_OFF', 'Este ministerio nao usa repertorio'); end if;
  return jsonb_build_object('evento', e.name, 'inicio', e.starts_at, 'musicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'tema', s.theme,
             'capa', s.cover_url, 'bpm', s.bpm, 'tom', coalesce(s.key_alt, s.key_original),
             'ultima', u.ultima, 'vezes', u.vezes, 'recente', u.recente,
             'noEvento', exists (select 1 from app.ministry_event_songs x where x.event_id = e.id and x.song_id = s.id and x.status = 'active'))
           order by lower(s.title), lower(s.artist))
      from app.ministry_songs s
      cross join lateral (
        select max(ev.starts_at) filter (where ev.starts_at < e.starts_at) as ultima,
               count(*) filter (where ev.starts_at < e.starts_at and ev.starts_at > e.starts_at - interval '180 days') as vezes,
               coalesce(bool_or(ev.starts_at between e.starts_at - interval '21 days' and e.starts_at + interval '21 days'), false) as recente
          from app.ministry_event_songs es join app.church_events ev on ev.id = es.event_id
         where es.song_id = s.id and es.status = 'active' and ev.id <> e.id and ev.status <> 'cancelled') u
     where s.ministry_id = m.id and s.status = 'active'), '[]'::jsonb));
end $f$;

create or replace function app.v39_min_event_info_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; v_cores text[];
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed', 'cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  if jsonb_typeof(p->'cores') = 'array' then
    select array_agg(v) into v_cores from jsonb_array_elements_text(p->'cores') v;
    if exists (select 1 from unnest(v_cores) c where c !~ '^#[0-9A-Fa-f]{6}$') then perform app.raise_domain_error('MIN_COLOR_INVALID', 'Cor invalida'); end if;
  end if;
  insert into app.ministry_event_details (event_id, ministry_id, church_id, palette_name, palette_colors, guidance, arrival_note, updated_by_user_account_id)
  values (e.id, m.id, p_church_id, nullif(btrim(p->>'paleta'), ''), v_cores, nullif(btrim(p->>'orientacoes'), ''), nullif(btrim(p->>'chegada'), ''), app.current_user_account_id())
  on conflict (event_id, ministry_id) do update set
    palette_name = case when p ? 'paleta' then excluded.palette_name else ministry_event_details.palette_name end,
    palette_colors = case when p ? 'cores' then excluded.palette_colors else ministry_event_details.palette_colors end,
    guidance = case when p ? 'orientacoes' then excluded.guidance else ministry_event_details.guidance end,
    arrival_note = case when p ? 'chegada' then excluded.arrival_note else ministry_event_details.arrival_note end,
    updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id;
  perform private.v39_min_log(p_church_id, m.id, e.id, 'alterou os detalhes', null);
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.v39_min_locations(p_church_id uuid, p_ministry_id uuid) returns jsonb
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

create or replace function app.v39_min_suggestion_decide(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  s app.ministry_song_suggestions; v_dec text := p->>'decisao'; v_mot text := nullif(btrim(p->>'motivo'), '');
  v_me uuid := app.current_user_account_id(); v_song uuid; v_video boolean;
begin
  select * into s from app.ministry_song_suggestions where id = nullif(p->>'id', '')::uuid and church_id = p_church_id for update;
  if s.id is null then perform app.raise_domain_error('MIN_SUGGESTION_NOT_FOUND', 'Sugestao nao encontrada'); end if;
  perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');
  if v_dec is null or v_dec not in ('approved', 'rejected') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Decisao invalida'); end if;
  if s.status <> 'pending' then perform app.raise_domain_error('MIN_SUGGESTION_DECIDED', 'Esta sugestao ja foi avaliada'); end if;
  if v_dec = 'rejected' and v_mot is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if v_dec = 'approved' then
    select id into v_song from app.ministry_songs where ministry_id = s.ministry_id
       and lower(btrim(title)) = lower(btrim(s.title)) and lower(btrim(artist)) = lower(btrim(s.artist));
    if v_song is null then
      v_video := s.link ~* '(youtube\.com|youtu\.be|vimeo\.com)';
      insert into app.ministry_songs (church_id, ministry_id, title, artist, link_video, link_audio, created_by_user_account_id)
      values (p_church_id, s.ministry_id, btrim(s.title), btrim(s.artist),
              case when v_video then s.link end, case when not v_video then s.link end, v_me)
      returning id into v_song;
    else
      update app.ministry_songs set status = 'active', inactivation_reason = null, updated_at = now(), updated_by_user_account_id = v_me
       where id = v_song and status <> 'active';
    end if;
  end if;
  update app.ministry_song_suggestions set status = v_dec, decision_reason = left(v_mot, 300), decided_at = now(),
    decided_by_user_account_id = v_me, song_id = v_song where id = s.id;
  if v_dec = 'approved' then
    perform private.v39_notify(p_church_id, s.person_id, 'MIN_SONG_APPROVED', 'Sua música foi aprovada',
      '"' || s.title || '" (' || s.artist || ') entrou no repertório. Obrigado pela sugestão!',
      'ministry_song_suggestion', s.id, jsonb_build_object('ministryId', s.ministry_id));
  end if;
  return jsonb_build_object('ok', true, 'musicaId', v_song);
end $f$;

notify pgrst, 'reload schema';
commit;
