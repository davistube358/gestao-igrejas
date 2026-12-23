-- MIN_MOCK_1: TESTE (nada é gravado; termina em erro de propósito)
begin;
-- MIN_MOCK_1: o que faltava do mockup. Versão da música, orientação por sala em cada culto, lembrete a quem não
-- respondeu, locais do próprio ministério, aviso de sugestão recusada e histórico por culto para o gerador. Só acrescenta tabela, colunas e funções.

alter table app.ministry_songs add column version text check (version is null or length(version) <= 60);
alter table app.kids_event_rooms add column guidance text check (guidance is null or length(guidance) <= 2000);

create table app.ministry_spots (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  name text not null check (length(btrim(name)) between 1 and 80),
  location_id uuid references app.church_locations(id),
  guidance text check (guidance is null or length(guidance) <= 2000),
  status text not null default 'active' check (status in ('active', 'inactive')),
  inactivation_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid,
  updated_by_user_account_id uuid
);
create unique index ministry_spots_uk on app.ministry_spots (ministry_id, lower(btrim(name))) where status = 'active';
create index ministry_spots_loc_idx on app.ministry_spots (location_id);
create index ministry_spots_church_idx on app.ministry_spots (church_id);
alter table app.ministry_spots enable row level security;
revoke all on app.ministry_spots from public, anon, authenticated;
alter table app.ministry_event_details add column spot_ids uuid[] not null default '{}' check (cardinality(spot_ids) <= 10);

create or replace function app.v39_min_repertoire(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('usa', m.uses_repertoire, 'podeEditar', v_edit, 'musicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'tema', s.theme, 'versao', s.version, 'pasta', s.folder, 'album', s.album, 'capa', s.cover_url,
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
    version = case when p ? 'versao' then nullif(btrim(p->>'versao'), '') else version end,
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
               'tom', coalesce(es.key_event, s.key_alt, s.key_original), 'tomOriginal', s.key_original, 'versao', s.version, 'bpm', s.bpm, 'duracao', s.duration_seconds,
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
    'pontos', coalesce((
      select jsonb_agg(jsonb_build_object('id', sp.id, 'nome', sp.name, 'localNome', cl.name, 'orientacoes', sp.guidance) order by lower(sp.name))
        from app.ministry_event_details d join app.ministry_spots sp on sp.id = any (d.spot_ids) and sp.ministry_id = d.ministry_id and sp.status = 'active'
        left join app.church_locations cl on cl.id = sp.location_id
       where d.event_id = e.id and d.ministry_id = m.id), '[]'::jsonb),
    'salas', case when m.kind = 'kids' then coalesce((
      select jsonb_agg(jsonb_build_object('salaId', r.id, 'nome', er.name, 'orientacoes', r.guidance, 'salaEventoId', er.id, 'doCulto', er.guidance,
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
             'vezesCulto', (select count(*) from app.ministry_event_songs es join app.church_events ev on ev.id = es.event_id
                             where es.song_id = s.id and es.status = 'active' and ev.status <> 'cancelled' and ev.id <> e.id
                               and ev.starts_at < e.starts_at and ev.starts_at > e.starts_at - interval '365 days'
                               and to_char(ev.starts_at at time zone 'America/Sao_Paulo', 'D HH24') = to_char(e.starts_at at time zone 'America/Sao_Paulo', 'D HH24')),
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
declare m app.ministries; e app.church_events; v_cores text[]; v_pts uuid[];
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed', 'cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  if jsonb_typeof(p->'cores') = 'array' then
    select array_agg(v) into v_cores from jsonb_array_elements_text(p->'cores') v;
    if exists (select 1 from unnest(v_cores) c where c !~ '^#[0-9A-Fa-f]{6}$') then perform app.raise_domain_error('MIN_COLOR_INVALID', 'Cor invalida'); end if;
  end if;
  if jsonb_typeof(p->'pontos') = 'array' then
    select coalesce(array_agg(distinct v::uuid), '{}') into v_pts from jsonb_array_elements_text(p->'pontos') v;
    if exists (select 1 from unnest(v_pts) x where not exists (select 1 from app.ministry_spots s where s.id = x and s.ministry_id = m.id and s.status = 'active')) then
      perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao e deste ministerio');
    end if;
  end if;
  insert into app.ministry_event_details (event_id, ministry_id, church_id, palette_name, palette_colors, guidance, arrival_note, updated_by_user_account_id)
  values (e.id, m.id, p_church_id, nullif(btrim(p->>'paleta'), ''), v_cores, nullif(btrim(p->>'orientacoes'), ''), nullif(btrim(p->>'chegada'), ''), app.current_user_account_id())
  on conflict (event_id, ministry_id) do update set
    palette_name = case when p ? 'paleta' then excluded.palette_name else ministry_event_details.palette_name end,
    palette_colors = case when p ? 'cores' then excluded.palette_colors else ministry_event_details.palette_colors end,
    guidance = case when p ? 'orientacoes' then excluded.guidance else ministry_event_details.guidance end,
    arrival_note = case when p ? 'chegada' then excluded.arrival_note else ministry_event_details.arrival_note end,
    updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id;
  if v_pts is not null then update app.ministry_event_details set spot_ids = v_pts where event_id = e.id and ministry_id = m.id; end if;
  perform private.v39_min_log(p_church_id, m.id, e.id, 'alterou os detalhes', null);
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.v39_min_locations(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('podeEditar', v_edit, 'pontos', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.name, 'localId', s.location_id, 'localNome', cl.name, 'orientacoes', s.guidance, 'status', s.status,
             'motivo', case when v_edit then s.inactivation_reason end) order by s.status, lower(s.name))
      from app.ministry_spots s left join app.church_locations cl on cl.id = s.location_id
     where s.ministry_id = m.id and (s.status = 'active' or v_edit)), '[]'::jsonb), 'locais', coalesce((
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
  else
    perform private.v39_notify(p_church_id, s.person_id, 'MIN_SONG_REJECTED', 'Sua sugestão de música não entrou',
      '"' || s.title || '" (' || s.artist || ') não entrou no repertório. Motivo: ' || left(v_mot, 300),
      'ministry_song_suggestion', s.id, jsonb_build_object('ministryId', s.ministry_id));
  end if;
  return jsonb_build_object('ok', true, 'musicaId', v_song);
end $f$;

create function app.v39_kids_event_room_guidance_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; v_id uuid := nullif(p->>'salaEventoId', '')::uuid;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if m.kind <> 'kids' then perform app.raise_domain_error('KIDS_ROOM_NOT_FOUND', 'Sala nao encontrada'); end if;
  if e.status in ('completed', 'cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  update app.kids_event_rooms set guidance = nullif(btrim(p->>'orientacoes'), ''), updated_at = now(),
    updated_by_user_account_id = app.current_user_account_id() where id = v_id and event_id = e.id and church_id = p_church_id;
  if not found then perform app.raise_domain_error('KIDS_ROOM_NOT_FOUND', 'Sala nao encontrada'); end if;
  return jsonb_build_object('ok', true);
end $f$;

-- lembrete pedido pelo líder a quem não respondeu (mesmo tipo do lembrete automático; no máximo um a cada 6 horas por escala)
create function app.v39_min_event_remind(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; x record; v_n int := 0; v_sem int := 0; v_ja int := 0;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed', 'cancelled') or e.starts_at < now() then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  for x in select s.id, s.person_id, s.staff_role from app.ministry_event_staff s
            where s.event_id = e.id and s.ministry_id = m.id and s.status = 'active' and s.response_status = 'pending' loop
    if exists (select 1 from app.notifications n where n.source_id = x.id and n.notification_type = 'min_lembrete'
                and n.metadata->>'janela' = 'manual' and n.created_at > now() - interval '6 hours') then
      v_ja := v_ja + 1; continue;
    end if;
    if private.v39_notify(p_church_id, x.person_id, 'min_lembrete', 'Responda sua escala de ' || m.name,
         private.v39_min_esc_label(e) || ' (' || coalesce(x.staff_role, 'Voluntário') || '). Confirme ou avise que não pode em "Minhas escalas".',
         'ministry_event_staff', x.id, jsonb_build_object('janela', 'manual', 'event_id', e.id, 'ministry_id', m.id), 'high') > 0
    then v_n := v_n + 1; else v_sem := v_sem + 1; end if;
  end loop;
  return jsonb_build_object('ok', true, 'avisados', v_n, 'semApp', v_sem, 'jaAvisados', v_ja);
end $f$;

-- locais do próprio ministério (ex.: mesa de transmissão), dentro ou não de um local da igreja
create function app.v39_min_spot_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  m app.ministries; s app.ministry_spots; v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid;
  v_nome text := nullif(btrim(p->>'nome'), ''); v_loc uuid := nullif(p->>'localId', '')::uuid;
  v_st text := coalesce(nullif(p->>'status', ''), 'active'); v_mot text := nullif(btrim(p->>'motivo'), '');
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  if v_st not in ('active', 'inactive') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Situacao invalida'); end if;
  if v_id is not null then
    select * into s from app.ministry_spots where id = v_id and ministry_id = m.id and church_id = p_church_id for update;
    if s.id is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
  end if;
  if v_st = 'inactive' and s.status = 'active' and v_mot is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if v_nome is null then perform app.raise_domain_error('LOCATION_NAME_REQUIRED', 'Informe o nome do local'); end if;
  if length(v_nome) > 80 then perform app.raise_domain_error('LOCATION_NAME_TOO_LONG', 'Nome do local com ate 80 caracteres'); end if;
  if v_loc is not null and not exists (select 1 from app.church_locations where id = v_loc and church_id = p_church_id) then
    perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local da igreja nao encontrado');
  end if;
  if v_st = 'active' and exists (select 1 from app.ministry_spots x where x.ministry_id = m.id and x.status = 'active'
       and lower(btrim(x.name)) = lower(v_nome) and x.id is distinct from v_id) then
    perform app.raise_domain_error('LOCATION_DUPLICATE', 'Ja existe local ativo com este nome');
  end if;
  if v_id is null then
    insert into app.ministry_spots (church_id, ministry_id, name, location_id, guidance, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_loc, nullif(btrim(p->>'orientacoes'), ''), v_me, v_me) returning id into v_id;
  else
    update app.ministry_spots set name = v_nome, location_id = v_loc, guidance = nullif(btrim(p->>'orientacoes'), ''), status = v_st,
      inactivation_reason = case when v_st = 'inactive' then coalesce(left(v_mot, 300), inactivation_reason) end,
      updated_at = now(), updated_by_user_account_id = v_me where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

do $g$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname in ('v39_kids_event_room_guidance_set', 'v39_min_event_remind', 'v39_min_spot_save')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

do $t$
declare
  v_church uuid; v_kids uuid; v_min uuid; v_ev uuid; v_sala uuid; v_loc uuid;
  v_song uuid; v_er uuid; v_evg uuid; v_adm uuid; v_adm_auth uuid; v_vol uuid; v_vol_auth uuid; v_vol_pes uuid; v_out_auth uuid;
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

  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id)
  values (v_church, 'TESTE MOCK', 'ministry', now() + interval '2 days', v_min) returning id into v_evg;
  insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, staff_role)
  values (v_church, v_min, v_evg, v_vol_pes, 'Teste');
  insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, staff_role, response_status)
  select v_church, v_min, v_evg, ua.person_id, 'Teste 2', 'confirmed' from app.user_accounts ua where ua.id = v_adm and ua.person_id is not null;
  select id into v_er from app.kids_event_rooms where event_id = v_ev and room_id = v_sala;

  -- T1 orientação da sala só deste culto
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform app.v39_kids_event_room_guidance_set(v_church, jsonb_build_object('ministerioId', v_kids, 'eventoId', v_ev, 'salaEventoId', v_er, 'orientacoes', 'Licao de hoje'));
  r := app.v39_min_event_extra(v_church, v_kids, v_ev)->'salas';
  if r->0->>'doCulto' is distinct from 'Licao de hoje' or r->0->>'salaEventoId' <> v_er::text then raise exception 'FALHA T1: %', r; end if;
  ok := ok || 'T1 ';

  -- T2 local do ministério: cria, escolhe no evento, repetido é recusado; a lista da igreja não muda
  declare v_sp uuid; v_qt int; begin
    reset role; select count(*) into v_qt from app.church_locations where church_id = v_church; set local role authenticated;
    v_sp := (app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'TESTE MESA', 'localId', v_loc, 'orientacoes', 'Chegar cedo'))->>'id')::uuid;
    perform app.v39_min_event_info_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_evg, 'pontos', jsonb_build_array(v_sp)));
    r := app.v39_min_event_extra(v_church, v_min, v_evg)->'pontos';
    if r->0->>'nome' is distinct from 'TESTE MESA' or r->0->>'localNome' is distinct from 'TESTE LOCAL SALAS' then raise exception 'FALHA T2: %', r; end if;
    perform app.v39_min_event_info_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_evg, 'chegada', '30 min antes'));
    if jsonb_array_length(app.v39_min_event_extra(v_church, v_min, v_evg)->'pontos') <> 1 then raise exception 'FALHA T2: perdeu o local'; end if;
    begin
      perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'teste mesa'));
      raise exception 'FALHA T2: aceitou repetido';
    exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
    begin
      perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'id', v_sp, 'nome', 'TESTE MESA', 'status', 'inactive'));
      raise exception 'FALHA T2: inativou sem motivo';
    exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
    perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'id', v_sp, 'nome', 'TESTE MESA', 'status', 'inactive', 'motivo', 'teste'));
    reset role;
    if (select count(*) from app.church_locations where church_id = v_church) <> v_qt then raise exception 'FALHA T2: mexeu na lista da igreja'; end if;
    set local role authenticated;
  end;
  ok := ok || 'T2 ';

  -- T3 versão: grava, mantém sem o campo e aparece no repertório (só onde o ministério usa repertório)
  reset role;
  select id into v_song from app.ministries where church_id = v_church and uses_repertoire limit 1;
  if v_song is not null then
    insert into app.church_events (church_id, name, event_type, starts_at, ministry_id)
    values (v_church, 'TESTE GEN', 'ministry', now() + interval '9 days', v_song) returning id into v_er;
    set local role authenticated;
    r := app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_song, 'nome', 'Teste VERSAO', 'artista', 'Banda', 'versao', 'Ao vivo'));
    perform app.v39_min_song_save(v_church, jsonb_build_object('id', r->>'id', 'ministerioId', v_song, 'nome', 'Teste VERSAO', 'artista', 'Banda'));
    if not exists (select 1 from jsonb_array_elements(app.v39_min_repertoire(v_church, v_song)->'musicas') y where y->>'id' = r->>'id' and y->>'versao' = 'Ao vivo') then
      raise exception 'FALHA T3'; end if;
    if not exists (select 1 from jsonb_array_elements(app.v39_min_gen_context(v_church, v_song, v_er)->'musicas') y where y ? 'vezesCulto') then
      raise exception 'FALHA T3: gerador'; end if;
    ok := ok || 'T3 ';
  end if;
  reset role;
  set local role authenticated;

  -- T4 lembrete: avisa uma vez e não repete em 6 horas
  r := app.v39_min_event_remind(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_evg));
  if (r->>'avisados')::int <> 1 then raise exception 'FALHA T4: %', r; end if;
  r := app.v39_min_event_remind(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_evg));
  if (r->>'avisados')::int <> 0 or (r->>'jaAvisados')::int <> 1 then raise exception 'FALHA T4 repeticao: %', r; end if;
  ok := ok || 'T4 ';

  -- T5 participante não lembra, não cria local nem grava sala
  reset role;
  perform set_config('request.jwt.claim.sub', v_vol_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform app.v39_min_event_remind(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_evg)); raise exception 'FALHA T5: lembrou';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'TESTE X')); raise exception 'FALHA T5: criou local';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin perform app.v39_kids_event_room_guidance_set(v_church, jsonb_build_object('ministerioId', v_kids, 'eventoId', v_ev, 'orientacoes', 'x')); raise exception 'FALHA T5: gravou sala';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T5 ';
  -- T7 recusar sugestão avisa quem sugeriu (só onde há repertório)
  reset role;
  select id into v_song from app.ministries where church_id = v_church and uses_repertoire limit 1;
  if v_song is not null then
    insert into app.ministry_song_suggestions (church_id, ministry_id, person_id, title, artist, link)
    values (v_church, v_song, v_vol_pes, 'TESTE RECUSA', 'Banda', 'https://youtu.be/x') returning id into v_er;
    perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
    set local role authenticated;
    perform app.v39_min_suggestion_decide(v_church, jsonb_build_object('id', v_er, 'decisao', 'rejected', 'motivo', 'Ja temos parecida'));
    reset role;
    if not exists (select 1 from app.notifications where source_id = v_er and notification_type = 'MIN_SONG_REJECTED' and body like '%Ja temos parecida%') then
      raise exception 'FALHA T7'; end if;
    ok := ok || 'T7 ';
  end if;
  if has_function_privilege('anon', 'app.v39_min_event_remind(uuid, jsonb)', 'execute') or has_function_privilege('anon', 'app.v39_min_spot_save(uuid, jsonb)', 'execute') then raise exception 'FALHA T6: anon'; end if;
  ok := ok || 'T6 ';

  raise exception 'TESTE MIN_MOCK_1 CONCLUIDO (nada foi gravado): % ok', ok;
end $t$;
rollback;
