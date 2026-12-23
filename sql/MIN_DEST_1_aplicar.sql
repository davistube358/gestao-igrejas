-- MIN_DEST_1: APLICAR (só depois do teste passar e do ok do Diogo)
begin;
-- MIN_DEST_1: funções em destaque por música. Só acrescenta uma coluna e recria duas funções; nada é apagado.

alter table app.ministry_songs add column highlight_function_ids uuid[] not null default '{}'
  check (cardinality(highlight_function_ids) <= 20);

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

notify pgrst, 'reload schema';
commit;
