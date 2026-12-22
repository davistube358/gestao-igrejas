-- PUBLICO_1 - TESTE COM ROLLBACK (nada e gravado): aplica o corpo, testa e termina em erro de proposito.
-- TESTADO em 22/12/2026 (MCP execute_sql, banco real): T1 a T6 e T3b-d ok, nada gravado.
-- =====================================================================
-- PUBLICO_1 · pagina publica da igreja (sem login, via QR Code) · etapa 1
-- Cria: app.public_words; chave church_settings 'public.page'; RPCs
--   v39_public_page_get / v39_public_page_save / v39_public_word_save / v39_public_word_archive
--   edge_public_page (so service_role; chamada pela Edge 'publico')
-- Pagina nasce DESLIGADA em todas as igrejas. Nada e apagado.
-- =====================================================================
create table if not exists app.public_words (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  title text not null check (btrim(title) <> '' and length(title) <= 120),
  verse text check (length(verse) <= 80),
  body text not null check (btrim(body) <> '' and length(body) <= 6000),
  video_url text check (video_url ~ '^https://[^\s"<>]{4,}$' and length(video_url) <= 300),
  author_name text not null check (btrim(author_name) <> '' and length(author_name) <= 80),
  status text not null default 'published' check (status in ('published','archived')),
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid not null references app.user_accounts(id),
  updated_by_user_account_id uuid not null references app.user_accounts(id),
  archived_at timestamptz,
  archive_reason text,
  check ((status = 'archived') = (archived_at is not null and btrim(coalesce(archive_reason, '')) <> ''))
);
create index if not exists public_words_church_idx on app.public_words (church_id, status, published_at desc);
alter table app.public_words enable row level security;
revoke all on app.public_words from public, anon, authenticated;

create or replace function private.v39_pub_cfg(p_church_id uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, app as $f$
  select coalesce((select setting_value from app.church_settings
                    where church_id = p_church_id and lower(setting_key) = 'public.page' and is_active), '{}'::jsonb)
$f$;

create or replace function private.v39_pub_need(p_church_id uuid, p_profiles text[]) returns uuid
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not private.has_active_profile_in_church(p_church_id, p_profiles) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Seu perfil nao permite esta acao');
  end if;
  return v_me;
end $f$;

-- eventos que PODEM ir para a pagina: da igreja toda, sem lista restrita, aprovados e ainda por vir
create or replace function private.v39_pub_events(p_church_id uuid) returns table (id uuid, nome text, tipo text, inicio timestamptz, fim timestamptz, local text)
language sql stable security definer set search_path = pg_catalog, app as $f$
  select e.id, e.name, e.event_type, e.starts_at, e.ends_at, coalesce(l.name, e.location_text)
    from app.church_events e
    left join app.church_locations l on l.id = e.location_id and l.church_id = e.church_id
   where e.church_id = p_church_id and e.status in ('planned','open') and e.visibility = 'church'
     and e.view_person_ids is null and e.parent_event_id is null
     and (e.approval_status is null or e.approval_status = 'approved')
     and coalesce(e.ends_at, e.starts_at) >= now() - interval '2 hours'
$f$;

create or replace function app.v39_public_page_get(p_church_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_pub_need(p_church_id, array['master','pastor']);
  return jsonb_build_object('ok', true,
    'podeConfigurar', private.has_active_profile_in_church(p_church_id, array['master']),
    'slug', (select slug from app.churches where id = p_church_id),
    'config', private.v39_pub_cfg(p_church_id),
    'eventos', coalesce((select jsonb_agg(to_jsonb(x) order by x.inicio) from (select * from private.v39_pub_events(p_church_id) order by inicio limit 60) x), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name, 'lider', coalesce(nullif(p.preferred_name, ''), p.full_name)) order by m.name)
                      from app.ministries m left join app.people p on p.id = m.leader_person_id and p.anonymized_at is null
                     where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb),
    'palavras', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'titulo', w.title, 'versiculo', w.verse, 'texto', w.body, 'video', w.video_url,
                      'autor', w.author_name, 'publicadoEm', w.published_at) order by w.published_at desc)
                      from (select * from app.public_words where church_id = p_church_id and status = 'published' order by published_at desc limit 30) w), '[]'::jsonb));
end $f$;

create or replace function app.v39_public_page_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_pub_need(p_church_id, array['master']);
  v_old jsonb := private.v39_pub_cfg(p_church_id);
  v_new jsonb;
  v_pix jsonb := coalesce(p->'pix', '{}'::jsonb);
  v_past jsonb := coalesce(p->'pastores', '[]'::jsonb);
  v_oc jsonb := coalesce(p->'ocultos', '[]'::jsonb);
  v_min jsonb := coalesce(p->'ministerios', '[]'::jsonb);
  v_insta text := ltrim(btrim(coalesce(p->>'instagram', '')), '@');
  v_capa text := btrim(coalesce(p->>'capaPath', ''));
  v_chave text; v_nome text; v_cidade text; x jsonb;
  re_uuid constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(v_pix) <> 'object' or jsonb_typeof(v_past) <> 'array'
     or jsonb_typeof(v_oc) <> 'array' or jsonb_typeof(v_min) <> 'array'
     or jsonb_array_length(v_past) > 10 or jsonb_array_length(v_oc) > 300 or jsonb_array_length(v_min) > 60 then
    perform app.raise_domain_error('PUBLICO_INVALIDO', 'Dados invalidos');
  end if;
  if v_insta !~ '^[A-Za-z0-9._]{0,30}$' then perform app.raise_domain_error('PUBLICO_INSTAGRAM', 'Instagram: informe so o usuario, sem link'); end if;
  if length(coalesce(p->>'boasVindas', '')) > 80 or length(coalesce(p->>'primeiraVez', '')) > 1500 then
    perform app.raise_domain_error('PUBLICO_TEXTO', 'Texto muito longo');
  end if;
  if v_capa <> '' and (left(v_capa, length(p_church_id::text || '/branding/')) <> p_church_id::text || '/branding/' or v_capa ~ '\.\.' or length(v_capa) > 300) then
    perform app.raise_domain_error('PUBLICO_CAPA', 'Foto de capa fora da pasta da igreja');
  end if;
  v_chave := btrim(coalesce(v_pix->>'chave', '')); v_nome := btrim(coalesce(v_pix->>'nome', '')); v_cidade := btrim(coalesce(v_pix->>'cidade', ''));
  if v_chave <> '' and (length(v_chave) > 77 or v_chave ~ '[\s<>"]' or v_nome = '' or v_cidade = '' or length(v_nome) > 25 or length(v_cidade) > 15) then
    perform app.raise_domain_error('PUBLICO_PIX', 'Pix: informe chave, nome do recebedor (ate 25) e cidade (ate 15)');
  end if;
  for x in select * from jsonb_array_elements(v_past) loop
    if jsonb_typeof(x) <> 'object' or btrim(coalesce(x->>'nome', '')) = '' or length(x->>'nome') > 80 or length(coalesce(x->>'cargo', '')) > 60
       or ltrim(btrim(coalesce(x->>'instagram', '')), '@') !~ '^[A-Za-z0-9._]{0,30}$' then
      perform app.raise_domain_error('PUBLICO_PASTOR', 'Pastor: confira nome, funcao e Instagram');
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements_text(v_oc) e(id) where e.id !~ re_uuid)
     or exists (select 1 from jsonb_array_elements(v_min) m(j)
              where coalesce(m.j->>'id', '') !~ re_uuid or not exists (select 1 from app.ministries t where t.id::text = m.j->>'id' and t.church_id = p_church_id)) then
    perform app.raise_domain_error('PUBLICO_ITEM', 'Evento ou ministerio nao encontrado nesta igreja');
  end if;

  v_new := jsonb_build_object(
    'ativa', coalesce((p->>'ativa')::boolean, false),
    'instagram', v_insta,
    'boasVindas', btrim(coalesce(p->>'boasVindas', '')),
    'primeiraVez', btrim(coalesce(p->>'primeiraVez', '')),
    'capaPath', v_capa,
    'pix', case when v_chave = '' then '{}'::jsonb else jsonb_build_object('chave', v_chave, 'nome', v_nome, 'cidade', v_cidade) end,
    'pastores', coalesce((select jsonb_agg(jsonb_build_object('nome', btrim(j->>'nome'), 'cargo', btrim(coalesce(j->>'cargo', '')),
                  'instagram', ltrim(btrim(coalesce(j->>'instagram', '')), '@')) order by o) from jsonb_array_elements(v_past) with ordinality a(j, o)), '[]'::jsonb),
    'ocultos', v_oc,
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('id', j->>'id', 'lider', coalesce((j->>'lider')::boolean, false)) order by o)
                  from jsonb_array_elements(v_min) with ordinality a(j, o)), '[]'::jsonb));

  perform private.v39_cfg_set(p_church_id, 'public.page', v_new, 'json', v_me);
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'public_page_saved', 'app', 'church_settings', p_church_id::text, 'administrative',
          case when v_old->'pix' is distinct from v_new->'pix' then 'financial' else 'standard' end, 'success', 'rpc',
          jsonb_build_object('ativa', v_new->'ativa', 'pixMudou', v_old->'pix' is distinct from v_new->'pix', 'pixAntes', v_old->'pix', 'pixDepois', v_new->'pix'));
  return jsonb_build_object('ok', true, 'config', v_new);
end $f$;

create or replace function app.v39_public_word_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_pub_need(p_church_id, array['master','pastor']);
  v_id uuid := nullif(p->>'id', '')::uuid;
  v_t text := btrim(coalesce(p->>'titulo', '')); v_v text := nullif(btrim(coalesce(p->>'versiculo', '')), '');
  v_b text := btrim(coalesce(p->>'texto', '')); v_u text := nullif(btrim(coalesce(p->>'video', '')), '');
  v_a text := btrim(coalesce(p->>'autor', ''));
begin
  if v_t = '' or length(v_t) > 120 or v_b = '' or length(v_b) > 6000 or length(coalesce(v_v, '')) > 80 or v_a = '' or length(v_a) > 80 then
    perform app.raise_domain_error('PALAVRA_INVALIDA', 'Informe autor, titulo e texto');
  end if;
  if v_u is not null and (length(v_u) > 300 or v_u !~ '^https://[^\s"<>]{4,}$') then perform app.raise_domain_error('PALAVRA_LINK', 'O link do video precisa comecar com https://'); end if;
  if v_id is null then
    insert into app.public_words (church_id, title, verse, body, video_url, author_name, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, v_t, v_v, v_b, v_u, v_a, v_me, v_me) returning id into v_id;
  else
    update app.public_words set title = v_t, verse = v_v, body = v_b, video_url = v_u, author_name = v_a, updated_at = now(), updated_by_user_account_id = v_me
     where id = v_id and church_id = p_church_id and status = 'published';
    if not found then perform app.raise_domain_error('PALAVRA_NAO_ENCONTRADA', 'Palavra nao encontrada'); end if;
  end if;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_word_saved', 'app', 'public_words', v_id::text, 'data_change', 'standard', 'success', 'rpc');
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

create or replace function app.v39_public_word_archive(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_pub_need(p_church_id, array['master','pastor']);
begin
  if btrim(coalesce(p_reason, '')) = '' then perform app.raise_domain_error('MOTIVO_OBRIGATORIO', 'Informe o motivo'); end if;
  update app.public_words set status = 'archived', archived_at = now(), archive_reason = left(btrim(p_reason), 300), updated_at = now(), updated_by_user_account_id = v_me
   where id = p_id and church_id = p_church_id and status = 'published';
  if not found then perform app.raise_domain_error('PALAVRA_NAO_ENCONTRADA', 'Palavra nao encontrada'); end if;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_word_archived', 'app', 'public_words', p_id::text, 'status_change', 'standard', 'success', 'rpc');
  return jsonb_build_object('ok', true);
end $f$;

-- leitura anonima: LISTA FECHADA de campos. Sem telefone, sem endereco de casa, sem ids de pessoas.
create or replace function app.edge_public_page(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare c app.churches; v jsonb; o jsonb; e jsonb;
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  if c.id is null then return jsonb_build_object('ok', true, 'existe', false); end if;
  v := private.v39_pub_cfg(c.id);
  if coalesce((v->>'ativa')::boolean, false) is not true then return jsonb_build_object('ok', true, 'existe', true, 'ativa', false, 'churchId', c.id); end if;
  o := private.v39_cfg_obj(c.id);
  e := coalesce(c.legal_address, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'existe', true, 'ativa', true, 'churchId', c.id,
    'nome', coalesce(nullif(o->>'nome', ''), c.name), 'cor', o->>'cor', 'logoPath', o->>'logoPath', 'capaPath', v->>'capaPath',
    'endereco', jsonb_build_object('rua', e->>'rua', 'numero', e->>'numero', 'bairro', e->>'bairro', 'cidade', e->>'cidade'),
    'instagram', v->>'instagram', 'boasVindas', v->>'boasVindas', 'primeiraVez', v->>'primeiraVez',
    'cultos', coalesce((select setting_value from app.church_settings where church_id = c.id and lower(setting_key) = 'worship.fixed_services' and is_active), '[]'::jsonb),
    'pix', coalesce(v->'pix', '{}'::jsonb),
    'pastores', coalesce(v->'pastores', '[]'::jsonb),
    'eventos', coalesce((select jsonb_agg(jsonb_build_object('nome', x.nome, 'tipo', x.tipo, 'inicio', x.inicio, 'fim', x.fim, 'local', x.local) order by x.inicio)
                  from (select * from private.v39_pub_events(c.id) y where not coalesce(v->'ocultos', '[]'::jsonb) ? y.id::text order by y.inicio limit 20) x), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('nome', m.name, 'descricao', m.description,
                    'lider', case when coalesce(v->'ministerios', '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('id', m.id::text, 'lider', true))
                             then coalesce(nullif(p.preferred_name, ''), p.full_name) end) order by m.name)
                  from app.ministries m
                  left join app.people p on p.id = m.leader_person_id and p.anonymized_at is null
                 where m.church_id = c.id and m.status = 'active' and not coalesce(v->'ocultos', '[]'::jsonb) ? m.id::text), '[]'::jsonb),
    'palavras', coalesce((select jsonb_agg(jsonb_build_object('titulo', w.title, 'versiculo', w.verse, 'texto', w.body, 'video', w.video_url,
                    'autor', w.author_name, 'publicadoEm', w.published_at) order by w.published_at desc)
                  from (select * from app.public_words where church_id = c.id and status = 'published' order by published_at desc limit 6) w), '[]'::jsonb));
end $f$;

revoke all on function private.v39_pub_cfg(uuid), private.v39_pub_need(uuid, text[]), private.v39_pub_events(uuid) from public, anon, authenticated;
revoke all on function app.v39_public_page_get(uuid), app.v39_public_page_save(uuid, jsonb), app.v39_public_word_save(uuid, jsonb),
  app.v39_public_word_archive(uuid, uuid, text), app.edge_public_page(text) from public, anon, authenticated;
grant execute on function app.v39_public_page_get(uuid), app.v39_public_page_save(uuid, jsonb), app.v39_public_word_save(uuid, jsonb),
  app.v39_public_word_archive(uuid, uuid, text) to authenticated;
grant execute on function app.edge_public_page(text) to service_role;
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_ch2 uuid := gen_random_uuid(); v_au uuid := gen_random_uuid(); v_au2 uuid := gen_random_uuid();
  v_p1 uuid; v_p2 uuid; v_u1 uuid; v_u2 uuid; v_c1 uuid; v_c2 uuid; v_master uuid; v_disc uuid; v_min uuid; v_ev uuid; v_evm uuid; v_w uuid;
  r jsonb; cfgj jsonb; v_res text := '';
begin
  select id into v_master from app.access_profiles where code = 'master' and is_active;
  select id into v_disc from app.access_profiles where code = 'disciple' and is_active;
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste PUB', 'teste-pub-' || left(v_ch::text, 8)), (v_ch2, 'Outra PUB', 'teste-pub2-' || left(v_ch2::text, 8));
  insert into auth.users (id, email) values (v_au, 'pub1-' || left(v_au::text, 8) || '@teste.invalid'), (v_au2, 'pub2-' || left(v_au2::text, 8) || '@teste.invalid');
  insert into app.people (full_name) values ('Master Ficticio PUB') returning id into v_p1;
  insert into app.people (full_name) values ('Discipulo Ficticio PUB') returning id into v_p2;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p1, 'active', now(), 'pubm' || left(v_au::text, 8)) returning id into v_u1;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au2, v_p2, 'active', now(), 'pubd' || left(v_au2::text, 8)) returning id into v_u2;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u1, 'active', now() - interval '1 day', now() - interval '1 day', v_u1) returning id into v_c1;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u2, 'active', now() - interval '1 day', now() - interval '1 day', v_u1) returning id into v_c2;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_c1, v_master, true, now() - interval '1 day'), (v_c2, v_disc, true, now() - interval '1 day');
  insert into app.ministries (church_id, code, name, status, leader_person_id, created_by_user_account_id) values (v_ch, 'louvor_pub', 'Louvor PUB', 'active', v_p1, v_u1) returning id into v_min;
  insert into app.church_events (church_id, name, event_type, starts_at, status, visibility, created_by_user_account_id) values (v_ch, 'Culto aberto PUB', 'Culto', now() + interval '2 days', 'planned', 'church', v_u1) returning id into v_ev;
  insert into app.church_events (church_id, name, event_type, starts_at, status, visibility, created_by_user_account_id) values (v_ch, 'Reuniao interna PUB', 'Reuniao', now() + interval '2 days', 'planned', 'leadership', v_u1) returning id into v_evm;

  perform set_config('request.jwt.claims', json_build_object('sub', v_au2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au2::text, true);
  begin perform app.v39_public_page_save(v_ch, '{"ativa":true}'); raise exception 'FALHOU T1';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_res := v_res || 'T1 discipulo nao salva (' || sqlerrm || '); '; end;

  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  cfgj := jsonb_build_object('ativa', false, 'instagram', '@teste', 'pix', jsonb_build_object('chave', 'pix@teste.invalid', 'nome', 'IGREJA TESTE', 'cidade', 'MATAO'),
    'ministerios', jsonb_build_array(jsonb_build_object('id', v_min, 'lider', false)),
    'pastores', jsonb_build_array(jsonb_build_object('nome', 'Pastor Ficticio', 'cargo', 'Titular')));
  perform app.v39_public_page_save(v_ch, cfgj);
  r := app.edge_public_page('teste-pub-' || left(v_ch::text, 8));
  if (r->>'ativa')::boolean or r ? 'pix' or r ? 'nome' then raise exception 'FALHOU T2: %', r; end if;
  v_res := v_res || 'T2 desligada nao expoe nada; ';

  perform app.v39_public_page_save(v_ch, cfgj || '{"ativa":true}');
  r := app.edge_public_page('teste-pub-' || left(v_ch::text, 8));
  if jsonb_array_length(r->'eventos') <> 1 or r->'eventos'->0->>'nome' <> 'Culto aberto PUB' then raise exception 'FALHOU T3: %', r->'eventos'; end if;
  if r->'ministerios'->0->>'lider' is not null or r::text like '%Ficticio PUB%' or r::text like '%' || v_p1::text || '%' then raise exception 'FALHOU T3 lider: %', r; end if;
  if r->'pix'->>'chave' <> 'pix@teste.invalid' or r->>'instagram' <> 'teste' then raise exception 'FALHOU T3 pix: %', r; end if;
  v_res := v_res || 'T3 so evento da igreja, lider oculto; ';

  perform app.v39_public_page_save(v_ch, '{"ativa":true}');
  r := app.edge_public_page('teste-pub-' || left(v_ch::text, 8));
  if jsonb_array_length(r->'eventos') <> 1 or jsonb_array_length(r->'ministerios') <> 1 or r->'ministerios'->0->>'lider' is not null then raise exception 'FALHOU T3b um clique: %', r; end if;
  perform app.v39_public_page_save(v_ch, jsonb_build_object('ativa', true, 'ministerios', jsonb_build_array(jsonb_build_object('id', v_min, 'lider', true))));
  if app.edge_public_page('teste-pub-' || left(v_ch::text, 8))->'ministerios'->0->>'lider' is null then raise exception 'FALHOU T3c lider marcado'; end if;
  perform app.v39_public_page_save(v_ch, jsonb_build_object('ativa', true, 'ocultos', jsonb_build_array(v_ev, v_min)));
  r := app.edge_public_page('teste-pub-' || left(v_ch::text, 8));
  if jsonb_array_length(r->'eventos') <> 0 or jsonb_array_length(r->'ministerios') <> 0 then raise exception 'FALHOU T3d ocultos: %', r; end if;
  v_res := v_res || 'T3b-d um clique inclui tudo, lider so marcado, ocultos saem; ';
  perform app.v39_public_page_save(v_ch, cfgj || '{"ativa":true}');

  v_w := (app.v39_public_word_save(v_ch, '{"titulo":"T","texto":"corpo","autor":"Pr. Teste","video":"https://youtu.be/abc"}')->>'id')::uuid;
  if jsonb_array_length(app.edge_public_page('teste-pub-' || left(v_ch::text, 8))->'palavras') <> 1 then raise exception 'FALHOU T4'; end if;
  begin perform app.v39_public_word_archive(v_ch, v_w, ' '); raise exception 'FALHOU T4 motivo';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform app.v39_public_word_archive(v_ch, v_w, 'teste');
  if jsonb_array_length(app.edge_public_page('teste-pub-' || left(v_ch::text, 8))->'palavras') <> 0 then raise exception 'FALHOU T4 arquivada'; end if;
  v_res := v_res || 'T4 palavra publica, arquiva com motivo; ';

  begin perform app.v39_public_page_get(v_ch2); raise exception 'FALHOU T5';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin perform app.v39_public_page_save(v_ch, '{"instagram":"https://instagram.com/x"}'); raise exception 'FALHOU T5 insta';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin perform app.v39_public_page_save(v_ch, '{"pix":{"chave":"x@y.com"}}'); raise exception 'FALHOU T5 pix';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if jsonb_array_length(app.v39_public_page_get(v_ch)->'ministerios') <> 1 then raise exception 'FALHOU T5 get'; end if;
  v_res := v_res || 'T5 outra igreja negada e validacoes; ';

  if has_function_privilege('anon', 'app.edge_public_page(text)', 'execute') or has_function_privilege('authenticated', 'app.edge_public_page(text)', 'execute')
     or has_function_privilege('anon', 'app.v39_public_page_save(uuid,jsonb)', 'execute') or has_table_privilege('authenticated', 'app.public_words', 'select') then
    raise exception 'FALHOU T6 grants'; end if;
  v_res := v_res || 'T6 grants ok';
  raise exception 'TESTE PUBLICO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
