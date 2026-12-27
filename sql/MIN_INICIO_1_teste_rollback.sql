-- MIN_INICIO_1: Início do ministério (avisos, aniversariantes, mais tocadas, retrospectiva),
-- chave "Ministério de música" (independe do nome) e lista de músicas compartilhada.
-- TESTE: termina em erro proposital, então nada é gravado.
alter table app.ministries add column if not exists repertoire_ministry_id uuid references app.ministries(id);

create or replace function private.v39_min_rep_id(p_ministry_id uuid) returns uuid
language sql stable security definer set search_path = pg_catalog, app as
$f$ select coalesce(repertoire_ministry_id, id) from app.ministries where id = p_ministry_id $f$;
revoke all on function private.v39_min_rep_id(uuid) from public, anon, authenticated;

-- Ajusta as funções existentes; para se algum trecho esperado não existir.
do $p$
declare
  t text[]; d text; n text;
  trocas text[][] := array[
    ['v39_min_list', $a$'acompanhaCultos', m.follows_church_services,$a$,
     $b$'acompanhaCultos', m.follows_church_services, 'usaRepertorio', m.uses_repertoire, 'repertorioDe', m.repertoire_ministry_id,
               'musicas', case when m.uses_repertoire then (select count(*) from app.ministry_songs s where s.ministry_id = coalesce(m.repertoire_ministry_id, m.id) and s.status = 'active') end,$b$],
    ['v39_min_repertoire', $a$from app.ministry_songs s where s.ministry_id = m.id$a$, $b$from app.ministry_songs s where s.ministry_id = private.v39_min_rep_id(m.id)$b$],
    ['v39_min_gen_context', $a$where s.ministry_id = m.id and s.status = 'active'$a$, $b$where s.ministry_id = private.v39_min_rep_id(m.id) and s.status = 'active'$b$],
    ['v39_min_event_song_set', $a$and ministry_id = m.id;$a$, $b$and ministry_id = private.v39_min_rep_id(m.id);$b$],
    ['v39_min_suggestion_add', $a$from app.ministry_songs where ministry_id = m.id$a$, $b$from app.ministry_songs where ministry_id = private.v39_min_rep_id(m.id)$b$],
    ['v39_min_suggestion_decide', $a$from app.ministry_songs where ministry_id = s.ministry_id$a$, $b$from app.ministry_songs where ministry_id = private.v39_min_rep_id(s.ministry_id)$b$],
    ['v39_min_suggestion_decide', $a$values (p_church_id, s.ministry_id, btrim(s.title)$a$, $b$values (p_church_id, private.v39_min_rep_id(s.ministry_id), btrim(s.title)$b$],
    ['v39_min_song_save', $a$from app.ministry_songs where ministry_id = m.id and lower$a$, $b$from app.ministry_songs where ministry_id = private.v39_min_rep_id(m.id) and lower$b$],
    ['v39_min_song_save', $a$values (p_church_id, m.id, v_nome$a$, $b$values (p_church_id, private.v39_min_rep_id(m.id), v_nome$b$],
    ['v39_min_song_save', $a$where id = v_id and ministry_id = m.id and church_id$a$, $b$where id = v_id and ministry_id = private.v39_min_rep_id(m.id) and church_id$b$],
    -- destaque: mantém as funções em destaque dos outros ministérios que usam a mesma lista
    ['v39_min_song_save', $a$then array(select distinct d::uuid from jsonb_array_elements_text(p->'destaque') d)$a$,
     $b$then array(select f.id from unnest(coalesce(highlight_function_ids, '{}'::uuid[])) h join app.ministry_functions f on f.id = h where f.ministry_id <> m.id
                 union select d::uuid from jsonb_array_elements_text(p->'destaque') d)$b$],
    ['v39_min_song_set_status', $a$perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');$a$,
     $b$perform private.v39_min_esc_need(p_church_id, coalesce((select x.id from app.ministries x where x.repertoire_ministry_id = s.ministry_id and x.church_id = p_church_id
      and private.v39_min_role(p_church_id, x.id) in ('admin', 'leader') limit 1), s.ministry_id), 'leader');$b$]
  ];
begin
  foreach t slice 1 in array trocas loop
    select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'app' and p.proname = t[1];
    if d is null or position(t[2] in d) = 0 then
      if d is not null and position(t[3] in d) > 0 then continue; end if;   -- já ajustada
      raise exception 'MIN_INICIO_1: trecho não encontrado em %: %', t[1], t[2];
    end if;
    execute replace(d, t[2], t[3]);
  end loop;
end $p$;

create or replace function app.v39_min_music_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as
$f$
declare m app.ministries; o app.ministries; v_usa boolean := coalesce((p->>'musica')::boolean, false); v_de uuid := nullif(p->>'listaDe', '')::uuid;
begin
  perform private.v39_min_need(p_church_id, null, 'admin');
  select * into m from app.ministries where id = nullif(p->>'id', '')::uuid and church_id = p_church_id for update;
  if m.id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  if not v_usa then v_de := null; end if;
  if (not v_usa or v_de is not null) and exists (select 1 from app.ministries x where x.repertoire_ministry_id = m.id) then
    perform app.raise_domain_error('MIN_REPERTOIRE_IN_USE', 'Outro ministerio usa a lista deste');
  end if;
  if v_de is not null then
    select * into o from app.ministries where id = v_de and church_id = p_church_id and uses_repertoire and repertoire_ministry_id is null and status <> 'closed';
    if o.id is null or o.id = m.id then perform app.raise_domain_error('MIN_REPERTOIRE_SOURCE', 'Lista de musicas invalida'); end if;
  end if;
  update app.ministries set uses_repertoire = v_usa, repertoire_ministry_id = v_de, updated_by_user_account_id = app.current_user_account_id() where id = m.id;
  perform private.v39_min_hist(p_church_id, 'ministry', m.id, 'updated', m.status, m.status, null,
    jsonb_build_object('musica', v_usa, 'listaDe', v_de, 'antes', jsonb_build_object('musica', m.uses_repertoire, 'listaDe', m.repertoire_ministry_id)));
  return jsonb_build_object('ok', true);
end $f$;

create table if not exists app.ministry_notices (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  body text not null check (length(btrim(body)) between 1 and 300),
  status text not null default 'active' check (status in ('active', 'removed')),
  created_at timestamptz not null default now(),
  created_by_user_account_id uuid not null references app.user_accounts(id),
  removed_at timestamptz,
  removed_by_user_account_id uuid references app.user_accounts(id)
);
create index if not exists ministry_notices_min_idx on app.ministry_notices (ministry_id, created_at desc) where status = 'active';
alter table app.ministry_notices enable row level security;   -- sem política: acesso só pelas funções
revoke all on app.ministry_notices from anon, authenticated;

create or replace function app.v39_min_notice_set(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as
$f$
declare n app.ministry_notices; m app.ministries; v_txt text := nullif(btrim(p->>'texto'), ''); v_id uuid := nullif(p->>'id', '')::uuid;
begin
  if v_id is not null then
    select * into n from app.ministry_notices where id = v_id and church_id = p_church_id and status = 'active';
    if n.id is null then perform app.raise_domain_error('MIN_NOTICE_NOT_FOUND', 'Aviso nao encontrado'); end if;
    m := private.v39_min_esc_need(p_church_id, n.ministry_id, 'leader');
    update app.ministry_notices set status = 'removed', removed_at = now(), removed_by_user_account_id = app.current_user_account_id() where id = n.id;
    return jsonb_build_object('ok', true);
  end if;
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  if v_txt is null or length(v_txt) > 300 then perform app.raise_domain_error('MIN_NOTICE_TEXT', 'Escreva o aviso com ate 300 caracteres'); end if;
  insert into app.ministry_notices (church_id, ministry_id, body, created_by_user_account_id)
  values (p_church_id, m.id, v_txt, app.current_user_account_id()) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

create or replace function app.v39_min_home(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as
$f$
declare m app.ministries; v_eu uuid; v_lid boolean; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; v_ano timestamptz;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_eu := private.v39_min_esc_me();
  v_lid := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  v_ano := date_trunc('year', v_hoje)::timestamp at time zone 'America/Sao_Paulo';
  return jsonb_build_object(
    'podeAvisar', v_lid,
    'avisos', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'texto', x.body, 'em', x.created_at, 'autor', x.autor) order by x.created_at desc) from (
        select n.id, n.body, n.created_at, (select coalesce(nullif(btrim(pp.preferred_name), ''), pp.full_name) from app.user_accounts ua join app.people pp on pp.id = ua.person_id where ua.id = n.created_by_user_account_id) autor
          from app.ministry_notices n where n.ministry_id = m.id and n.church_id = p_church_id and n.status = 'active' order by n.created_at desc limit 20) x), '[]'::jsonb),
    -- só dia e mês (sem o ano de nascimento)
    'aniversariantes', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', p.id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
        'dia', extract(day from p.birth_date)::int) order by extract(day from p.birth_date), p.full_name)
        from app.ministry_memberships mm join app.people p on p.id = mm.person_id
       where mm.ministry_id = m.id and mm.status = 'active' and p.birth_date is not null and extract(month from p.birth_date) = extract(month from v_hoje)), '[]'::jsonb),
    'maisTocadas', case when m.uses_repertoire then coalesce((select jsonb_agg(jsonb_build_object('nome', x.title, 'artista', x.artist, 'vezes', x.n) order by x.n desc, x.title) from (
        select s.title, s.artist, count(*) n from app.ministry_event_songs es join app.ministry_songs s on s.id = es.song_id join app.church_events e on e.id = es.event_id
         where es.ministry_id = m.id and es.status = 'active' and e.status <> 'cancelled' and e.starts_at between now() - interval '180 days' and now()
         group by s.id, s.title, s.artist order by count(*) desc, s.title limit 10) x), '[]'::jsonb) end,
    'retro', jsonb_build_object('ano', extract(year from v_hoje)::int,
      'escalas', (select count(distinct e.id) from app.ministry_event_staff st join app.church_events e on e.id = st.event_id
                   where e.ministry_id = m.id and st.person_id = v_eu and st.status = 'active' and st.published_at is not null
                     and st.response_status <> 'declined' and e.status <> 'cancelled' and e.starts_at between v_ano and now()),
      'musicas', case when m.uses_repertoire then (select count(distinct es.song_id) from app.ministry_event_staff st join app.church_events e on e.id = st.event_id
                   join app.ministry_event_songs es on es.event_id = e.id and es.ministry_id = m.id and es.status = 'active'
                   where e.ministry_id = m.id and st.person_id = v_eu and st.status = 'active' and st.published_at is not null
                     and st.response_status <> 'declined' and e.status <> 'cancelled' and e.starts_at between v_ano and now()) end));
end $f$;

revoke all on function app.v39_min_music_set(uuid, jsonb), app.v39_min_notice_set(uuid, jsonb), app.v39_min_home(uuid, uuid) from public, anon;
grant execute on function app.v39_min_music_set(uuid, jsonb), app.v39_min_notice_set(uuid, jsonb), app.v39_min_home(uuid, uuid) to authenticated;


do $t$
declare r record; v_c uuid; v_a uuid; v_b uuid; v_song uuid; j jsonb; n int; n2 int; ok boolean := false;
begin
  for r in select ua.auth_user_id uid, mi.church_id c, mi.id m from app.ministries mi cross join app.user_accounts ua
            where mi.uses_repertoire and mi.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null and ua.person_id is not null loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.uid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', r.uid::text, true);
    if coalesce(app.v39_has_church_access(r.c), false) and app.has_permission('ministries.manage', r.c) then v_c := r.c; v_a := r.m; ok := true; exit; end if;
  end loop;
  if not ok then raise exception 'sem usuario de teste'; end if;
  execute 'set local role authenticated';
  v_b := (app.v39_min_save(v_c, jsonb_build_object('nome', 'Teste Music B', 'tipo', 'general', 'acompanhaCultos', false))->>'id')::uuid;
  perform app.v39_min_music_set(v_c, jsonb_build_object('id', v_b, 'musica', true, 'listaDe', v_a));
  n := jsonb_array_length(app.v39_min_repertoire(v_c, v_a)->'musicas'); n2 := jsonb_array_length(app.v39_min_repertoire(v_c, v_b)->'musicas');
  if n <> n2 then raise exception 'lista nao compartilhada % %', n, n2; end if;
  v_song := (app.v39_min_song_save(v_c, jsonb_build_object('ministerioId', v_b, 'nome', 'Musica Teste MI1', 'artista', 'Teste'))->>'id')::uuid;
  if not exists (select 1 from jsonb_array_elements(app.v39_min_repertoire(v_c, v_a)->'musicas') x where x->>'id' = v_song::text) then raise exception 'musica de B nao aparece em A'; end if;
  perform app.v39_min_song_set_status(v_c, jsonb_build_object('id', v_song, 'status', 'inactive', 'motivo', 'teste'));
  begin perform app.v39_min_music_set(v_c, jsonb_build_object('id', v_a, 'musica', false)); raise exception 'devia travar';
  exception when others then if sqlerrm like 'devia%' then raise; end if; end;
  perform app.v39_min_notice_set(v_c, jsonb_build_object('ministerioId', v_b, 'texto', 'Aviso teste'));
  j := app.v39_min_home(v_c, v_b);
  if jsonb_array_length(j->'avisos') <> 1 then raise exception 'aviso nao saiu: %', j; end if;
  if jsonb_array_length(app.v39_min_home(v_c, v_a)->'avisos') <> 0 then raise exception 'aviso vazou para A'; end if;
  perform app.v39_min_notice_set(v_c, jsonb_build_object('id', j->'avisos'->0->>'id'));
  if jsonb_array_length(app.v39_min_home(v_c, v_b)->'avisos') <> 0 then raise exception 'aviso nao removeu'; end if;
  j := app.v39_min_home(v_c, v_a);
  select count(*) into n from jsonb_array_elements(app.v39_min_list(v_c)) x where x->>'id' in (v_a::text, v_b::text) and x ? 'usaRepertorio' and (x->>'musicas') is not null;
  if n <> 2 then raise exception 'lista sem campos novos'; end if;
  raise exception 'TESTE MIN_INICIO_1 CONCLUIDO (nada foi gravado): musicas %, aniversariantes %, maisTocadas %, retro %, autor %', n2,
    jsonb_array_length(j->'aniversariantes'), jsonb_array_length(j->'maisTocadas'), j->'retro', j->'avisos';
end $t$;
