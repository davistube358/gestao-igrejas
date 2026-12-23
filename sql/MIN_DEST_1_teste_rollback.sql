-- MIN_DEST_1: TESTE (nada é gravado; termina em erro de propósito)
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

do $t$
declare
  v_church uuid; v_min uuid; v_ev uuid; v_fun uuid; v_fun_outra uuid;
  v_adm uuid; v_adm_auth uuid; v_vol uuid; v_vol_auth uuid; v_vol_pes uuid; v_out_auth uuid;
  v_song uuid; r jsonb; ok text := '';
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

  select id into v_fun from app.ministry_functions where ministry_id = v_min and is_active order by name limit 1;
  if v_fun is null then
    insert into app.ministry_functions (ministry_id, code, name) values (v_min, 'teste_dest', 'Teste destaque') returning id into v_fun;
  end if;
  select id into v_fun_outra from app.ministry_functions where ministry_id <> v_min limit 1;

  -- T1 líder grava e lê; salvar sem o campo mantém; lista vazia limpa
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_song_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST', 'destaque', jsonb_build_array(v_fun, v_fun)));
  v_song := (r->>'id')::uuid;
  perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST'));
  select x into r from jsonb_array_elements(app.v39_min_repertoire(v_church, v_min)->'musicas') x where x->>'id' = v_song::text;
  if r->'destaque' <> jsonb_build_array(v_fun) or jsonb_array_length(r->'destaqueNomes') <> 1 then raise exception 'FALHA T1: %', r; end if;
  perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST', 'destaque', '[]'::jsonb));
  select x into r from jsonb_array_elements(app.v39_min_repertoire(v_church, v_min)->'musicas') x where x->>'id' = v_song::text;
  if jsonb_array_length(r->'destaque') <> 0 then raise exception 'FALHA T1: nao limpou %', r; end if;
  ok := ok || 'T1 ';

  -- T2 função de outro ministério ou inválida é recusada
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST',
      'destaque', jsonb_build_array(coalesce(v_fun_outra, gen_random_uuid()))));
    raise exception 'FALHA T2: aceitou funcao de fora';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST', 'destaque', 'x'));
    raise exception 'FALHA T2: aceitou texto';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T2 ';

  -- T3 participante lê, não grava
  reset role;
  perform set_config('request.jwt.claim.sub', v_vol_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from jsonb_array_elements(app.v39_min_repertoire(v_church, v_min)->'musicas') x where x->>'id' = v_song::text and x ? 'destaqueNomes') then
    raise exception 'FALHA T3: participante nao le'; end if;
  begin
    perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste DEST', 'artista', 'Banda DEST', 'destaque', '[]'::jsonb));
    raise exception 'FALHA T3: participante gravou';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T3 ';

  raise exception 'TESTE MIN_DEST_1 CONCLUIDO (nada foi gravado): % ok', ok;
end $t$;
rollback;
