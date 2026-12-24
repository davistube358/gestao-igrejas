-- TESTE PALAVRA_FAIXA_1 (rollback)
do $t$
declare c uuid := 'dec0de00-0000-4000-8000-000000000001'; outra uuid; au uuid; r jsonb; s text;
begin
  set local lock_timeout = '3s';
execute $cmd$
create or replace function app.v39_word_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('palavras', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'titulo', w.title, 'versiculo', w.verse, 'texto', w.body,
      'video', w.video_url, 'imagemPath', w.image_path, 'autor', w.author_name, 'publicadoEm', w.published_at) order by w.published_at desc)
    from (select * from app.public_words where church_id = p_church_id and status = 'published' order by published_at desc limit 10) w), '[]'::jsonb));
end $f$
$cmd$;
execute $cmd$
revoke all on function app.v39_word_list(uuid) from public, anon
$cmd$;
execute $cmd$
grant execute on function app.v39_word_list(uuid) to authenticated
$cmd$;
  select ua.auth_user_id into au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = c and cua.status = 'active'
   where ua.auth_user_id is not null and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
         where upa.church_user_access_id = cua.id and ap.code in ('master','pastor')) limit 1;
  if au is null then raise exception 'FALHOU sem conta comum na Demo'; end if;
  insert into app.public_words (church_id, title, body, author_name, status, published_at, created_by_user_account_id, updated_by_user_account_id, archived_at, archive_reason)
    select c, x.t, 'texto', 'Autor', x.s, now(), ua.id, ua.id, case when x.s = 'archived' then now() end, case when x.s = 'archived' then 'teste' end
      from app.user_accounts ua, (values ('TESTE-PF publicada', 'published'), ('TESTE-PF arquivada', 'archived')) as x(t, s) where ua.auth_user_id = au;
  perform set_config('request.jwt.claim.sub', au::text, true); perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true);
  r := app.v39_word_list(c);
  if r->'palavras'->0->>'titulo' <> 'TESTE-PF publicada' or r::text like '%TESTE-PF arquivada%' then raise exception 'FALHOU lista: %', r; end if;
  select id into outra from app.churches ch where ch.id <> c and not exists (select 1 from app.church_user_access x join app.user_accounts u on u.id = x.user_account_id where x.church_id = ch.id and u.auth_user_id = au) limit 1;
  begin perform app.v39_word_list(outra); s := 'OK'; exception when others then s := sqlerrm; end;
  if s = 'OK' then raise exception 'FALHOU leu outra igreja'; end if;
  if has_function_privilege('anon', 'app.v39_word_list(uuid)', 'execute') then raise exception 'FALHOU anon'; end if;
  raise exception 'TESTE PALAVRA_FAIXA_1 CONCLUIDO (nada foi gravado): pessoa comum le so publicadas; outra igreja negada; anon sem execute';
end $t$;
