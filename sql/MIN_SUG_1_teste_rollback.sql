-- MIN_SUG_1: TESTE (nada é gravado; termina em erro de propósito)
begin;
-- MIN_SUG_1: tema da música, sugestões de músicas pelos participantes e histórico para o gerador.
-- Só acrescenta (duas funções do repertório são recriadas com o campo tema); nada é apagado.

alter table app.ministry_songs add column theme text check (theme is null or length(theme) <= 80);

create table app.ministry_song_suggestions (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  person_id uuid not null references app.people(id),
  title text not null check (length(btrim(title)) between 1 and 200),
  artist text not null check (length(btrim(artist)) between 1 and 200),
  link text not null check (link ~* '^https?://[^ ]+$' and length(link) <= 500),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decision_reason text check (length(decision_reason) <= 300),
  decided_at timestamptz,
  decided_by_user_account_id uuid,
  song_id uuid references app.ministry_songs(id),
  created_at timestamptz not null default now()
);
create unique index ministry_song_suggestions_uk on app.ministry_song_suggestions (ministry_id, lower(btrim(title)), lower(btrim(artist))) where status = 'pending';
create index ministry_song_suggestions_min_idx on app.ministry_song_suggestions (ministry_id, status, created_at desc);
create index ministry_song_suggestions_person_idx on app.ministry_song_suggestions (person_id);
create index ministry_song_suggestions_church_idx on app.ministry_song_suggestions (church_id);
create index ministry_song_suggestions_song_idx on app.ministry_song_suggestions (song_id);

alter table app.ministry_song_suggestions enable row level security;
revoke all on app.ministry_song_suggestions from public, anon, authenticated;

create or replace function app.v39_min_repertoire(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('usa', m.uses_repertoire, 'podeEditar', v_edit, 'musicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'tema', s.theme, 'pasta', s.folder, 'album', s.album, 'capa', s.cover_url,
             'tomOriginal', s.key_original, 'tomAlterado', s.key_alt, 'bpm', s.bpm, 'duracao', s.duration_seconds,
             'letra', s.link_lyrics, 'cifra', s.link_chords, 'audio', s.link_audio, 'video', s.link_video, 'status', s.status)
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
  if v_id is null then
    insert into app.ministry_songs (church_id, ministry_id, title, artist, created_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_art, v_me) returning id into v_id;
  elsif not exists (select 1 from app.ministry_songs where id = v_id and ministry_id = m.id and church_id = p_church_id) then
    perform app.raise_domain_error('MIN_SONG_NOT_FOUND', 'Musica nao encontrada');
  end if;
  update app.ministry_songs set title = v_nome, artist = v_art,
    album = nullif(btrim(p->>'album'), ''), cover_url = nullif(btrim(p->>'capa'), ''),
    classification = nullif(btrim(p->>'classificacao'), ''), folder = nullif(btrim(p->>'pasta'), ''),
    theme = case when p ? 'tema' then nullif(btrim(p->>'tema'), '') else theme end,
    key_original = nullif(btrim(p->>'tomOriginal'), ''), key_alt = nullif(btrim(p->>'tomAlterado'), ''),
    bpm = nullif(p->>'bpm', '')::int, duration_seconds = nullif(p->>'duracao', '')::int,
    link_lyrics = nullif(btrim(p->>'letra'), ''), link_chords = nullif(btrim(p->>'cifra'), ''),
    link_audio = nullif(btrim(p->>'audio'), ''), link_video = nullif(btrim(p->>'video'), ''),
    updated_at = now(), updated_by_user_account_id = v_me
  where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- músicas ativas com o histórico de uso em relação a um evento (gerador por regras)
create function app.v39_min_gen_context(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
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

create function app.v39_min_suggestion_add(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  m app.ministries; v_pes uuid := private.v39_min_esc_me(); v_id uuid; v_p uuid;
  v_nome text := nullif(btrim(p->>'nome'), ''); v_art text := nullif(btrim(p->>'artista'), ''); v_link text := nullif(btrim(p->>'link'), '');
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'volunteer');
  if not m.uses_repertoire then perform app.raise_domain_error('MIN_REPERTOIRE_OFF', 'Este ministerio nao usa repertorio'); end if;
  if v_pes is null then perform app.raise_domain_error('PERSON_REQUIRED', 'Seu usuario nao esta ligado a um cadastro'); end if;
  if v_nome is null or v_art is null or v_link is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe a musica, o cantor e o link'); end if;
  if v_link !~* '^https?://[^ ]+$' then perform app.raise_domain_error('MIN_LINK_INVALID', 'O link precisa comecar com http:// ou https://'); end if;
  if exists (select 1 from app.ministry_songs where ministry_id = m.id and status = 'active'
              and lower(btrim(title)) = lower(v_nome) and lower(btrim(artist)) = lower(v_art)) then
    perform app.raise_domain_error('MIN_SONG_DUPLICATE', 'Esta musica ja esta no repertorio');
  end if;
  if exists (select 1 from app.ministry_song_suggestions where ministry_id = m.id and status = 'pending'
              and lower(btrim(title)) = lower(v_nome) and lower(btrim(artist)) = lower(v_art)) then
    perform app.raise_domain_error('MIN_SUGGESTION_DUPLICATE', 'Esta musica ja foi sugerida e aguarda o lider');
  end if;
  if (select count(*) from app.ministry_song_suggestions where ministry_id = m.id and person_id = v_pes and status = 'pending') >= 10 then
    perform app.raise_domain_error('MIN_SUGGESTION_LIMIT', 'Voce ja tem 10 sugestoes aguardando');
  end if;
  insert into app.ministry_song_suggestions (church_id, ministry_id, person_id, title, artist, link)
  values (p_church_id, m.id, v_pes, v_nome, v_art, v_link) returning id into v_id;
  for v_p in
    select x from (
      select m.leader_person_id x union select m.assistant_person_id
      union select person_id from app.ministry_memberships where ministry_id = m.id and status = 'active'
             and membership_type in ('leader', 'assistant', 'coordinator')) q
     where x is not null and x <> v_pes
  loop
    perform private.v39_notify(p_church_id, v_p, 'MIN_SONG_SUGGESTION', 'Sugestão de música',
      private.v39_min_nome(v_pes) || ' sugeriu "' || v_nome || '" (' || v_art || ') para o repertório.',
      'ministry_song_suggestion', v_id, jsonb_build_object('ministryId', m.id));
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- líder vê todas; participante vê só as próprias
create function app.v39_min_suggestions(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; v_pes uuid := private.v39_min_esc_me(); v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('podeDecidir', v_edit, 'itens', coalesce((
    select jsonb_agg(x.j order by x.pend desc, x.created_at desc) from (
      select s.created_at, s.status = 'pending' as pend, jsonb_build_object('id', s.id, 'nome', s.title, 'artista', s.artist, 'link', s.link,
               'situacao', s.status, 'motivo', s.decision_reason, 'por', private.v39_min_nome(s.person_id),
               'minha', coalesce(s.person_id = v_pes, false), 'em', s.created_at) j
        from app.ministry_song_suggestions s
       where s.ministry_id = m.id and (v_edit or s.person_id = v_pes)
       order by (s.status = 'pending') desc, s.created_at desc limit 50) x), '[]'::jsonb));
end $f$;

create function app.v39_min_suggestion_decide(p_church_id uuid, p jsonb) returns jsonb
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

do $g$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname in ('v39_min_repertoire', 'v39_min_song_save', 'v39_min_gen_context',
             'v39_min_suggestion_add', 'v39_min_suggestions', 'v39_min_suggestion_decide')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

do $t$
declare
  v_church uuid; v_min uuid; v_ev uuid; v_outra uuid; v_min_outra uuid;
  v_adm uuid; v_adm_auth uuid; v_vol uuid; v_vol_auth uuid; v_vol_pes uuid; v_out_auth uuid;
  v_song uuid; v_sug uuid; r jsonb; ok text := '';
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

  -- T1 participante sugere; validações; não decide nem usa o gerador
  perform set_config('request.jwt.claim.sub', v_vol_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_suggestion_add(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste SUG', 'artista', 'Banda SUG', 'link', 'https://youtu.be/abc'));
  v_sug := (r->>'id')::uuid;
  begin
    perform app.v39_min_suggestion_add(v_church, jsonb_build_object('ministerioId', v_min, 'nome', ' teste sug ', 'artista', 'BANDA SUG', 'link', 'https://x.com/a'));
    raise exception 'FALHA T1: aceitou repetida';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_suggestion_add(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'A', 'artista', 'B', 'link', 'javascript:alert(1)'));
    raise exception 'FALHA T1: aceitou link invalido';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_suggestion_add(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'A', 'artista', 'B'));
    raise exception 'FALHA T1: aceitou sem link';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_suggestion_decide(v_church, jsonb_build_object('id', v_sug, 'decisao', 'approved'));
    raise exception 'FALHA T1: participante aprovou';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform app.v39_min_gen_context(v_church, v_min, v_ev);
    raise exception 'FALHA T1: participante usou o gerador';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  r := app.v39_min_suggestions(v_church, v_min);
  if (r->>'podeDecidir')::boolean or jsonb_array_length(r->'itens') < 1 then raise exception 'FALHA T1: lista %', r; end if;
  ok := ok || 'T1 ';

  -- T2 fora do ministério não sugere nem lê as tabelas
  reset role;
  perform set_config('request.jwt.claim.sub', v_out_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_out_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform app.v39_min_suggestion_add(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'F', 'artista', 'F', 'link', 'https://x.com'));
    raise exception 'FALHA T2: pessoa de fora sugeriu';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin
    perform 1 from app.ministry_song_suggestions;
    raise exception 'FALHA T2: leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || 'T2 ';

  -- T3 líder aprova: vira música, avisa quem sugeriu, não decide duas vezes; tema é preservado
  reset role;
  perform set_config('request.jwt.claim.sub', v_adm_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_suggestion_decide(v_church, jsonb_build_object('id', v_sug, 'decisao', 'approved'));
  v_song := (r->>'musicaId')::uuid;
  begin
    perform app.v39_min_suggestion_decide(v_church, jsonb_build_object('id', v_sug, 'decisao', 'rejected', 'motivo', 'x'));
    raise exception 'FALHA T3: decidiu duas vezes';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste SUG', 'artista', 'Banda SUG',
    'tema', 'Ceia', 'video', 'https://youtu.be/abc'));
  perform app.v39_min_song_save(v_church, jsonb_build_object('id', v_song, 'ministerioId', v_min, 'nome', 'Teste SUG', 'artista', 'Banda SUG',
    'video', 'https://youtu.be/abc'));
  if not exists (select 1 from jsonb_array_elements(app.v39_min_repertoire(v_church, v_min)->'musicas') x
                  where x->>'id' = v_song::text and x->>'tema' = 'Ceia' and x->>'video' = 'https://youtu.be/abc') then
    raise exception 'FALHA T3: tema ou link'; end if;
  reset role;
  if not exists (select 1 from app.notifications where source_id = v_sug and notification_type = 'MIN_SONG_APPROVED' and user_account_id = v_vol) then
    raise exception 'FALHA T3: nao avisou quem sugeriu'; end if;
  ok := ok || 'T3 ';

  -- T4 histórico do gerador (3 semanas)
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id)
  values (v_church, 'TESTE SUG ANTES', 'ministry', now() - interval '4 days', v_min) returning id into v_outra;
  insert into app.ministry_event_songs (church_id, ministry_id, event_id, song_id) values (v_church, v_min, v_outra, v_song);
  set local role authenticated;
  r := app.v39_min_gen_context(v_church, v_min, v_ev);
  if not exists (select 1 from jsonb_array_elements(r->'musicas') x
                  where x->>'id' = v_song::text and (x->>'recente')::boolean and (x->>'vezes')::int = 1 and x->>'ultima' is not null) then
    raise exception 'FALHA T4: historico %', r; end if;
  ok := ok || 'T4 ';

  raise exception 'TESTE MIN_SUG_1 CONCLUIDO (nada foi gravado): % ok', ok;
end $t$;
rollback;
