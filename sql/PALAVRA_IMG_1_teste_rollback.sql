-- PALAVRA_IMG_1: imagem na Palavra do pastor (coluna image_path; envio em <igreja>/palavra/ por Master e Pastor). Nada e apagado.
-- TESTE: aplica o corpo, testa e termina em erro de proposito.
begin;
alter table app.public_words add column if not exists image_path text;

create or replace function app.v39_public_word_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_pub_need(p_church_id, array['master','pastor']);
  v_id uuid := nullif(p->>'id', '')::uuid;
  v_t text := btrim(coalesce(p->>'titulo', '')); v_v text := nullif(btrim(coalesce(p->>'versiculo', '')), '');
  v_b text := btrim(coalesce(p->>'texto', '')); v_u text := nullif(btrim(coalesce(p->>'video', '')), '');
  v_a text := btrim(coalesce(p->>'autor', ''));
  v_tem boolean := p ? 'imagem'; v_i text := nullif(btrim(coalesce(p->>'imagem', '')), '');
begin
  if v_t = '' or length(v_t) > 120 or v_b = '' or length(v_b) > 6000 or length(coalesce(v_v, '')) > 80 or v_a = '' or length(v_a) > 80 then
    perform app.raise_domain_error('PALAVRA_INVALIDA', 'Informe autor, titulo e texto');
  end if;
  if v_u is not null and (length(v_u) > 300 or v_u !~ '^https://[^\s"<>]{4,}$') then perform app.raise_domain_error('PALAVRA_LINK', 'O link do video precisa comecar com https://'); end if;
  if v_i is not null and (length(v_i) > 200 or v_i !~ ('^' || p_church_id::text || '/palavra/[A-Za-z0-9._-]+$')) then perform app.raise_domain_error('PALAVRA_IMAGEM', 'Imagem invalida'); end if;
  if v_id is null then
    insert into app.public_words (church_id, title, verse, body, video_url, image_path, author_name, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, v_t, v_v, v_b, v_u, v_i, v_a, v_me, v_me) returning id into v_id;
  else
    update app.public_words set title = v_t, verse = v_v, body = v_b, video_url = v_u, image_path = case when v_tem then v_i else image_path end,
      author_name = v_a, updated_at = now(), updated_by_user_account_id = v_me
     where id = v_id and church_id = p_church_id and status = 'published';
    if not found then perform app.raise_domain_error('PALAVRA_NAO_ENCONTRADA', 'Palavra nao encontrada'); end if;
  end if;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_word_saved', 'app', 'public_words', v_id::text, 'data_change', 'standard', 'success', 'rpc');
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- leitura (app e pagina publica) passa a trazer o caminho da imagem; e o envio em <igreja>/palavra/ e de Master e Pastor
do $m$
declare f record; d text; n text;
begin
  for f in select p.oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace
            where s.nspname = 'app' and p.proname in ('v39_public_page_get', 'edge_public_page') loop
    d := pg_get_functiondef(f.oid);
    if position('''imagemPath'', w.image_path' in d) > 0 then continue; end if;
    n := replace(d, '''video'', w.video_url,', '''video'', w.video_url, ''imagemPath'', w.image_path,');
    if n = d then raise exception 'PALAVRA_IMG_1: trecho da palavra nao encontrado em %', f.oid::regprocedure; end if;
    execute n;
  end loop;
  d := pg_get_functiondef('private.v39_sto_pode(text,text,text)'::regprocedure);
  if position('p[2] = ''palavra''' in d) = 0 then
    n := replace(d, 'elsif p[2] = ''gcs'' then', 'elsif p[2] = ''palavra'' then
        return p_op = ''insert'' and private.has_active_profile_in_church(v_ig, array[''master'',''pastor'']);   -- PALAVRA_IMG_1
      elsif p[2] = ''gcs'' then');
    if n = d then raise exception 'PALAVRA_IMG_1: trecho do storage nao encontrado'; end if;
    execute n;
  end if;
end $m$;

do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au uuid; v_p uuid; v_u uuid; v_c uuid; v_prof uuid; v_w uuid; r jsonb; v_res text := ''; k text;
  v_us uuid[] := '{}';
begin
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste IMG', 'teste-img-' || left(v_ch::text, 8));
  foreach k in array array['master','pastor','disciple'] loop
    v_au := gen_random_uuid();
    select id into v_prof from app.access_profiles where code = k and is_active;
    insert into auth.users (id, email) values (v_au, k || left(v_au::text, 8) || '@teste.invalid');
    insert into app.people (full_name) values ('Ficticio IMG ' || k) returning id into v_p;
    insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 'img' || left(v_au::text, 8)) returning id into v_u;
    insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u, 'active', now() - interval '1 day', now() - interval '1 day', v_u) returning id into v_c;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_c, v_prof, true, now() - interval '1 day');
    v_us := v_us || v_au;
  end loop;

  for i in 1..3 loop
    perform set_config('request.jwt.claims', json_build_object('sub', v_us[i], 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_us[i]::text, true);
    if private.v39_sto_pode('2gather-media', v_ch || '/palavra/a.jpg', 'insert') <> (i < 3) then raise exception 'FALHOU T1 perfil %', i; end if;
    if i = 2 and private.v39_sto_pode('2gather-media', v_ch || '/branding/a.jpg', 'insert') then raise exception 'FALHOU T1 pastor ganhou branding'; end if;
  end loop;
  v_res := v_res || 'T1 master e pastor enviam, discipulo nao, branding igual; ';

  perform set_config('request.jwt.claims', json_build_object('sub', v_us[2], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_us[2]::text, true);
  begin perform app.v39_public_word_save(v_ch, jsonb_build_object('titulo', 'T', 'texto', 'x', 'autor', 'P', 'imagem', gen_random_uuid() || '/palavra/a.jpg')); raise exception 'FALHOU T2';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_res := v_res || 'T2 imagem de outra igreja recusada; '; end;

  v_w := (app.v39_public_word_save(v_ch, jsonb_build_object('titulo', 'T', 'texto', 'x', 'autor', 'P', 'imagem', v_ch || '/palavra/a.jpg'))->>'id')::uuid;
  perform app.v39_public_word_save(v_ch, jsonb_build_object('id', v_w, 'titulo', 'T2', 'texto', 'x', 'autor', 'P'));
  r := app.v39_public_page_get(v_ch);
  if r->'palavras'->0->>'imagemPath' is distinct from v_ch || '/palavra/a.jpg' then raise exception 'FALHOU T3: %', r->'palavras'; end if;
  v_res := v_res || 'T3 editar sem mexer mantem a imagem; ';

  perform set_config('request.jwt.claims', json_build_object('sub', v_us[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_us[1]::text, true);
  perform app.v39_public_page_save(v_ch, '{"ativa":true}');
  r := app.edge_public_page('teste-img-' || left(v_ch::text, 8));
  if r->'palavras'->0->>'imagemPath' is null then raise exception 'FALHOU T4: %', r->'palavras'; end if;
  perform app.v39_public_word_save(v_ch, jsonb_build_object('id', v_w, 'titulo', 'T2', 'texto', 'x', 'autor', 'P', 'imagem', ''));
  r := app.edge_public_page('teste-img-' || left(v_ch::text, 8));
  if r->'palavras'->0->>'imagemPath' is not null then raise exception 'FALHOU T5'; end if;
  v_res := v_res || 'T4 pagina publica recebe; T5 remover funciona';

  raise exception 'TESTE PALAVRA_IMG_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
