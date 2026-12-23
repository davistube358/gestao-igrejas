-- ESCALA_EV_2: TESTE (nada é gravado; termina em erro de propósito)
begin;
-- ESCALA_EV_2: repertório, músicas do evento (roteiro), comentários, paleta/orientações, histórico,
-- orientações de sala (Kids) e de local (demais). Só acrescenta; nada existente é alterado ou apagado.

alter table app.ministries add column if not exists uses_repertoire boolean not null default false;
update app.ministries set uses_repertoire = true
 where kind = 'general' and lower(btrim(name)) in ('música', 'musica', 'louvor') and not uses_repertoire;

alter table app.kids_rooms add column if not exists guidance text check (guidance is null or length(guidance) <= 2000);

create table app.ministry_songs (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  title text not null check (length(btrim(title)) between 1 and 200),
  artist text not null check (length(btrim(artist)) between 1 and 200),
  album text check (length(album) <= 200),
  cover_url text check (cover_url ~* '^https://[^ ]+$' and length(cover_url) <= 500),
  classification text check (length(classification) <= 80),
  folder text check (length(folder) <= 80),
  key_original text check (length(key_original) <= 12),
  key_alt text check (length(key_alt) <= 12),
  bpm int check (bpm between 20 and 300),
  duration_seconds int check (duration_seconds between 1 and 3600),
  link_lyrics text check (link_lyrics ~* '^https?://[^ ]+$' and length(link_lyrics) <= 500),
  link_chords text check (link_chords ~* '^https?://[^ ]+$' and length(link_chords) <= 500),
  link_audio text check (link_audio ~* '^https?://[^ ]+$' and length(link_audio) <= 500),
  link_video text check (link_video ~* '^https?://[^ ]+$' and length(link_video) <= 500),
  status text not null default 'active' check (status in ('active', 'inactive')),
  inactivation_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid,
  updated_by_user_account_id uuid
);
create unique index ministry_songs_uk on app.ministry_songs (ministry_id, lower(btrim(title)), lower(btrim(artist)));
create index ministry_songs_church_idx on app.ministry_songs (church_id);

create table app.ministry_event_songs (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  event_id uuid not null references app.church_events(id),
  song_id uuid not null references app.ministry_songs(id),
  position int not null default 1,
  key_event text check (length(key_event) <= 12),
  leader_person_id uuid references app.people(id),
  status text not null default 'active' check (status in ('active', 'removed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid,
  updated_by_user_account_id uuid
);
create unique index ministry_event_songs_uk on app.ministry_event_songs (event_id, song_id) where status = 'active';
create index ministry_event_songs_ev_idx on app.ministry_event_songs (ministry_id, event_id);
create index ministry_event_songs_song_idx on app.ministry_event_songs (song_id);
create index ministry_event_songs_church_idx on app.ministry_event_songs (church_id);
create index ministry_event_songs_leader_idx on app.ministry_event_songs (leader_person_id);

create table app.ministry_event_comments (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  event_id uuid not null references app.church_events(id),
  person_id uuid not null references app.people(id),
  body text not null check (length(btrim(body)) between 1 and 1000),
  removed_at timestamptz,
  removed_by_user_account_id uuid,
  created_at timestamptz not null default now()
);
create index ministry_event_comments_ev_idx on app.ministry_event_comments (ministry_id, event_id, created_at);
create index ministry_event_comments_event_idx on app.ministry_event_comments (event_id);
create index ministry_event_comments_person_idx on app.ministry_event_comments (person_id);
create index ministry_event_comments_church_idx on app.ministry_event_comments (church_id);

-- paleta de cores, orientações e chegada: por ministério e evento
create table app.ministry_event_details (
  event_id uuid not null references app.church_events(id),
  ministry_id uuid not null references app.ministries(id),
  church_id uuid not null references app.churches(id),
  palette_name text check (length(palette_name) <= 80),
  palette_colors text[] check (cardinality(palette_colors) <= 5),
  guidance text check (length(guidance) <= 2000),
  arrival_note text check (length(arrival_note) <= 200),
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid,
  primary key (event_id, ministry_id)
);
create index ministry_event_details_min_idx on app.ministry_event_details (ministry_id);
create index ministry_event_details_church_idx on app.ministry_event_details (church_id);

-- orientações de um local (cadastro de Locais) para um ministério
create table app.ministry_location_notes (
  ministry_id uuid not null references app.ministries(id),
  location_id uuid not null references app.church_locations(id),
  church_id uuid not null references app.churches(id),
  guidance text check (length(guidance) <= 2000),
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid,
  primary key (ministry_id, location_id)
);
create index ministry_location_notes_loc_idx on app.ministry_location_notes (location_id);
create index ministry_location_notes_church_idx on app.ministry_location_notes (church_id);

create table app.ministry_event_log (
  id bigint generated always as identity primary key,
  church_id uuid not null,
  ministry_id uuid not null,
  event_id uuid not null,
  by_user_account_id uuid,
  action text not null,
  detail text,
  occurred_at timestamptz not null default now()
);
create index ministry_event_log_ev_idx on app.ministry_event_log (ministry_id, event_id, occurred_at desc);

alter table app.ministry_songs enable row level security;
alter table app.ministry_event_songs enable row level security;
alter table app.ministry_event_comments enable row level security;
alter table app.ministry_event_details enable row level security;
alter table app.ministry_location_notes enable row level security;
alter table app.ministry_event_log enable row level security;
revoke all on app.ministry_songs, app.ministry_event_songs, app.ministry_event_comments,
  app.ministry_event_details, app.ministry_location_notes, app.ministry_event_log from public, anon, authenticated;

create function private.v39_min_log(p_church uuid, p_min uuid, p_event uuid, p_action text, p_detail text) returns void
language sql security definer set search_path = pg_catalog, app as $f$
  insert into app.ministry_event_log (church_id, ministry_id, event_id, by_user_account_id, action, detail)
  values (p_church, p_min, p_event, app.current_user_account_id(), p_action, left(p_detail, 300));
$f$;

-- o evento precisa ser deste ministério e desta igreja
create function private.v39_min_ev(p_church uuid, p_min uuid, p_event uuid) returns app.church_events
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare e app.church_events;
begin
  select * into e from app.church_events where id = p_event and church_id = p_church and ministry_id = p_min;
  if e.id is null then perform app.raise_domain_error('MIN_EVENT_NOT_FOUND', 'Evento nao encontrado neste ministerio'); end if;
  return e;
end $f$;

-- escala também entra no histórico (gatilho: não muda nenhuma função existente)
create function private.v39_min_staff_log() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_nome text := private.v39_min_nome(new.person_id); v_acao text; v_det text;
begin
  if tg_op = 'INSERT' then v_acao := 'escalou';
  elsif new.status <> old.status then v_acao := case when new.status = 'active' then 'escalou' else 'retirou da escala' end;
  elsif new.response_status is distinct from old.response_status then
    v_acao := case new.response_status when 'confirmed' then 'confirmou' when 'declined' then 'não pode' else 'voltou a aguardar' end;
  else return new; end if;
  v_det := v_nome || coalesce(' · ' || new.staff_role, '');
  perform private.v39_min_log(new.church_id, new.ministry_id, new.event_id, v_acao, v_det);
  return new;
end $f$;
create trigger ministry_event_staff_log after insert or update on app.ministry_event_staff
  for each row execute function private.v39_min_staff_log();

create function app.v39_min_repertoire(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('usa', m.uses_repertoire, 'podeEditar', v_edit, 'musicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'pasta', s.folder, 'album', s.album, 'capa', s.cover_url,
             'tomOriginal', s.key_original, 'tomAlterado', s.key_alt, 'bpm', s.bpm, 'duracao', s.duration_seconds,
             'letra', s.link_lyrics, 'cifra', s.link_chords, 'audio', s.link_audio, 'video', s.link_video, 'status', s.status)
           order by lower(s.title), lower(s.artist))
      from app.ministry_songs s where s.ministry_id = m.id and (s.status = 'active' or v_edit)), '[]'::jsonb));
end $f$;

create function app.v39_min_song_save(p_church_id uuid, p jsonb) returns jsonb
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
  if v_id is null then
    insert into app.ministry_songs (church_id, ministry_id, title, artist, created_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_art, v_me) returning id into v_id;
  elsif not exists (select 1 from app.ministry_songs where id = v_id and ministry_id = m.id and church_id = p_church_id) then
    perform app.raise_domain_error('MIN_SONG_NOT_FOUND', 'Musica nao encontrada');
  end if;
  update app.ministry_songs set title = v_nome, artist = v_art,
    album = nullif(btrim(p->>'album'), ''), cover_url = nullif(btrim(p->>'capa'), ''),
    classification = nullif(btrim(p->>'classificacao'), ''), folder = nullif(btrim(p->>'pasta'), ''),
    key_original = nullif(btrim(p->>'tomOriginal'), ''), key_alt = nullif(btrim(p->>'tomAlterado'), ''),
    bpm = nullif(p->>'bpm', '')::int, duration_seconds = nullif(p->>'duracao', '')::int,
    link_lyrics = nullif(btrim(p->>'letra'), ''), link_chords = nullif(btrim(p->>'cifra'), ''),
    link_audio = nullif(btrim(p->>'audio'), ''), link_video = nullif(btrim(p->>'video'), ''),
    updated_at = now(), updated_by_user_account_id = v_me
  where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

create function app.v39_min_song_set_status(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare s app.ministry_songs; v_st text := p->>'status'; v_mot text := nullif(btrim(p->>'motivo'), '');
begin
  select * into s from app.ministry_songs where id = nullif(p->>'id', '')::uuid and church_id = p_church_id;
  if s.id is null then perform app.raise_domain_error('MIN_SONG_NOT_FOUND', 'Musica nao encontrada'); end if;
  perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');
  if v_st is null or v_st not in ('active', 'inactive') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Situacao invalida'); end if;
  if v_st = 'inactive' and v_mot is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.ministry_songs set status = v_st, inactivation_reason = case when v_st = 'inactive' then left(v_mot, 300) end,
    updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = s.id;
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_min_event_extra(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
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
      select jsonb_agg(jsonb_build_object('salaId', r.id, 'nome', er.name, 'orientacoes', r.guidance) order by er.sort_order, er.name)
        from app.kids_event_rooms er join app.kids_rooms r on r.id = er.room_id
       where er.event_id = e.id and er.status <> 'closed' and r.ministry_id = m.id), '[]'::jsonb) end,
    'historico', coalesce((
      select jsonb_agg(x.j order by x.occurred_at desc) from (
        select l.occurred_at, jsonb_build_object('em', l.occurred_at, 'acao', l.action, 'detalhe', l.detail,
                 'por', (select private.v39_min_nome(ua.person_id) from app.user_accounts ua where ua.id = l.by_user_account_id)) j
          from app.ministry_event_log l where l.event_id = e.id and l.ministry_id = m.id
         order by l.occurred_at desc limit 50) x), '[]'::jsonb));
end $f$;

-- contadores dos cartões da lista de escalas
create function app.v39_min_event_counts(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  return coalesce((
    select jsonb_agg(jsonb_build_object('eventoId', e.id,
             'musicas', (select count(*) from app.ministry_event_songs es where es.event_id = e.id and es.ministry_id = m.id and es.status = 'active'),
             'comentarios', (select count(*) from app.ministry_event_comments c where c.event_id = e.id and c.ministry_id = m.id and c.removed_at is null),
             'cores', (select d.palette_colors from app.ministry_event_details d where d.event_id = e.id and d.ministry_id = m.id)))
      from app.church_events e
     where e.church_id = p_church_id and e.ministry_id = m.id and e.status <> 'cancelled'
       and e.starts_at > now() - interval '90 days' and e.starts_at < now() + interval '180 days'), '[]'::jsonb);
end $f$;

create function app.v39_min_event_song_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  m app.ministries; e app.church_events; s app.ministry_songs; es app.ministry_event_songs;
  v_me uuid := app.current_user_account_id(); v_tom text := nullif(btrim(p->>'tom'), '');
  v_pes uuid := nullif(p->>'pessoaId', '')::uuid; v_pos int := nullif(p->>'posicao', '')::int;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed', 'cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  select * into s from app.ministry_songs where id = nullif(p->>'musicaId', '')::uuid and ministry_id = m.id;
  if s.id is null then perform app.raise_domain_error('MIN_SONG_NOT_FOUND', 'Musica nao encontrada'); end if;
  select * into es from app.ministry_event_songs where event_id = e.id and song_id = s.id and status = 'active';
  if coalesce((p->>'remover')::boolean, false) then
    if es.id is not null then
      update app.ministry_event_songs set status = 'removed', updated_at = now(), updated_by_user_account_id = v_me where id = es.id;
      perform private.v39_min_log(p_church_id, m.id, e.id, 'retirou a música', s.title);
    end if;
    return jsonb_build_object('ok', true);
  end if;
  if v_pes is not null and not exists (select 1 from app.ministry_memberships where ministry_id = m.id and person_id = v_pes and status = 'active') then
    perform app.raise_domain_error('MIN_MEMBER_NOT_FOUND', 'A pessoa nao esta na equipe');
  end if;
  if es.id is null then
    if s.status <> 'active' then perform app.raise_domain_error('MIN_SONG_INACTIVE', 'Musica inativa'); end if;
    insert into app.ministry_event_songs (church_id, ministry_id, event_id, song_id, position, key_event, leader_person_id, created_by_user_account_id)
    values (p_church_id, m.id, e.id, s.id,
            coalesce(v_pos, (select coalesce(max(position), 0) + 1 from app.ministry_event_songs where event_id = e.id and status = 'active')),
            v_tom, v_pes, v_me);
    perform private.v39_min_log(p_church_id, m.id, e.id, 'incluiu a música', s.title);
  else
    update app.ministry_event_songs set position = coalesce(v_pos, position),
      key_event = case when p ? 'tom' then v_tom else key_event end,
      leader_person_id = case when p ? 'pessoaId' then v_pes else leader_person_id end,
      updated_at = now(), updated_by_user_account_id = v_me where id = es.id;
    perform private.v39_min_log(p_church_id, m.id, e.id, 'alterou a música', s.title);
  end if;
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_min_event_info_set(p_church_id uuid, p jsonb) returns jsonb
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

create function app.v39_min_event_comment(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; c app.ministry_event_comments; v_pes uuid := private.v39_min_esc_me();
  v_txt text := nullif(btrim(p->>'texto'), '');
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'volunteer');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if nullif(p->>'removerId', '') is not null then
    select * into c from app.ministry_event_comments where id = (p->>'removerId')::uuid and event_id = e.id and ministry_id = m.id and removed_at is null;
    if c.id is null then perform app.raise_domain_error('MIN_COMMENT_NOT_FOUND', 'Comentario nao encontrado'); end if;
    if c.person_id is distinct from v_pes and private.v39_min_role(p_church_id, m.id) not in ('admin', 'leader') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'So quem escreveu ou o lider remove');
    end if;
    update app.ministry_event_comments set removed_at = now(), removed_by_user_account_id = app.current_user_account_id() where id = c.id;
    return jsonb_build_object('ok', true);
  end if;
  if e.status = 'cancelled' then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento cancelado'); end if;
  if v_pes is null or v_txt is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Escreva o comentario'); end if;
  insert into app.ministry_event_comments (church_id, ministry_id, event_id, person_id, body)
  values (p_church_id, m.id, e.id, v_pes, left(v_txt, 1000));
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_min_location_note_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_loc uuid := nullif(p->>'localId', '')::uuid;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  if not exists (select 1 from app.church_locations where id = v_loc and church_id = p_church_id) then
    perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado');
  end if;
  insert into app.ministry_location_notes (ministry_id, location_id, church_id, guidance, updated_by_user_account_id)
  values (m.id, v_loc, p_church_id, nullif(btrim(p->>'orientacoes'), ''), app.current_user_account_id())
  on conflict (ministry_id, location_id) do update set guidance = excluded.guidance, updated_at = now(),
    updated_by_user_account_id = excluded.updated_by_user_account_id;
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_kids_room_guidance_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r app.kids_rooms;
begin
  select * into r from app.kids_rooms where id = nullif(p->>'salaId', '')::uuid and church_id = p_church_id;
  if r.id is null then perform app.raise_domain_error('KIDS_ROOM_NOT_FOUND', 'Sala nao encontrada'); end if;
  perform private.v39_min_esc_need(p_church_id, r.ministry_id, 'leader');
  update app.kids_rooms set guidance = nullif(btrim(p->>'orientacoes'), ''), updated_at = now(),
    updated_by_user_account_id = app.current_user_account_id() where id = r.id;
  return jsonb_build_object('ok', true);
end $f$;

do $g$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'app' and p.proname in ('v39_min_repertoire', 'v39_min_song_save', 'v39_min_song_set_status', 'v39_min_event_extra',
             'v39_min_event_counts', 'v39_min_event_song_set', 'v39_min_event_info_set', 'v39_min_event_comment',
             'v39_min_location_note_set', 'v39_kids_room_guidance_set'))
       or (n.nspname = 'private' and p.proname in ('v39_min_log', 'v39_min_ev', 'v39_min_staff_log'))
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if (select nspname from pg_namespace n join pg_proc p on p.pronamespace = n.oid where p.oid = f) = 'app' then
      execute format('grant execute on function %s to authenticated', f);
    end if;
  end loop;
end $g$;

notify pgrst, 'reload schema';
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
rollback;
