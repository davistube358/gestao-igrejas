-- PALAVRA_FAIXA_1: qualquer pessoa com acesso a igreja le as mensagens publicadas do pastor.
begin;
set local lock_timeout = '3s';
create or replace function app.v39_word_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('palavras', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'titulo', w.title, 'versiculo', w.verse, 'texto', w.body,
      'video', w.video_url, 'imagemPath', w.image_path, 'autor', w.author_name, 'publicadoEm', w.published_at) order by w.published_at desc)
    from (select * from app.public_words where church_id = p_church_id and status = 'published' order by published_at desc limit 10) w), '[]'::jsonb));
end $f$;
revoke all on function app.v39_word_list(uuid) from public, anon;
grant execute on function app.v39_word_list(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
