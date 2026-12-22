-- PALAVRA_IMG_1: imagem na Palavra do pastor (coluna image_path; envio em <igreja>/palavra/ por Master e Pastor). Nada e apagado.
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
