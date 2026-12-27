-- Teste: aplica tudo, confere e desfaz (termina em erro de proposito).
begin;
-- colunas e regras: exclusao e logica (nada e apagado)
alter table app.public_words add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by_user_account_id uuid, add column if not exists delete_reason text;
alter table app.public_words drop constraint public_words_status_check;
alter table app.public_words add constraint public_words_status_check check (status in ('published','archived','deleted'));
alter table app.public_words drop constraint public_words_check;
alter table app.public_words add constraint public_words_check check (case status
  when 'archived' then archived_at is not null and btrim(coalesce(archive_reason,'')) <> ''
  when 'published' then archived_at is null
  else deleted_at is not null and btrim(coalesce(delete_reason,'')) <> '' end);

create or replace function app.v39_public_word_delete(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_pub_need(p_church_id, array['master','pastor']);
begin
  if btrim(coalesce(p_reason,'')) = '' then perform app.raise_domain_error('MOTIVO_OBRIGATORIO','Informe o motivo'); end if;
  update app.public_words set status='deleted', deleted_at=now(), deleted_by_user_account_id=v_me, delete_reason=left(btrim(p_reason),300),
    updated_at=now(), updated_by_user_account_id=v_me
   where id=p_id and church_id=p_church_id and status in ('published','archived');
  if not found then perform app.raise_domain_error('PALAVRA_NAO_ENCONTRADA','Palavra nao encontrada'); end if;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_word_deleted','app','public_words', p_id::text,'status_change','standard','success','rpc');
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function app.v39_public_word_delete(uuid,uuid,text) from public, anon;
grant execute on function app.v39_public_word_delete(uuid,uuid,text) to authenticated;

-- ajustes nas funcoes atuais: cada trecho precisa existir exatamente uma vez
do $p$
declare r record; d text;
begin
  for r in select * from (values
    ('app.v39_public_word_save(uuid,jsonb)', $a$returning id into v_id;$a$,
     $b$returning id into v_id;
    update app.public_words set status='archived', archived_at=now(), archive_reason='Substituída por nova mensagem', updated_at=now(), updated_by_user_account_id=v_me
     where church_id=p_church_id and status='published' and id<>v_id;$b$),
    ('app.v39_public_page_get(uuid)', $a$'palavras', coalesce($a$,
     $b$'arquivadas', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.title, 'autor', a.author_name, 'publicadoEm', a.published_at) order by a.published_at desc)
                      from (select * from app.public_words where church_id = p_church_id and status = 'archived' order by published_at desc limit 30) a), '[]'::jsonb),
    'palavras', coalesce($b$),
    ('app.v39_public_page_save(uuid,jsonb)', $a$'gcs', coalesce((p->>'gcs')::boolean, true),$a$,
     $b$'gcs', coalesce((p->>'gcs')::boolean, true), 'palavra', coalesce((p->>'palavra')::boolean, (v_old->>'palavra')::boolean, true),$b$),
    ('app.edge_public_page(text)', $a$status = 'published' order by published_at desc limit 6$a$,
     $b$status = 'published' and coalesce((v->>'palavra')::boolean, true) order by published_at desc limit 6$b$),
    ('app.v39_gab_panel', $a$jsonb_build_object('titulo', w.title,$a$, $b$jsonb_build_object('id', w.id, 'titulo', w.title,$b$)
  ) as t(f, de, para) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p
     where p.pronamespace='app'::regnamespace and (p.oid::regprocedure::text = r.f or p.proname = replace(r.f,'app.',''));
    if (length(d) - length(replace(d, r.de, ''))) <> length(r.de) then raise exception 'PALAVRA_GAB_1: trecho nao encontrado (ou repetido) em %', r.f; end if;
    execute replace(d, r.de, r.para);
  end loop;
end $p$;
do $t$
-- conferencias: usa uma conta master real so dentro desta transacao
declare v_c uuid; v_auth uuid; a jsonb; b jsonb; j jsonb; v_slug text; n int;
begin
  select cua.church_id, ua.auth_user_id, c.slug into v_c, v_auth, v_slug
    from app.user_profile_assignments upa join app.church_user_access cua on cua.id=upa.church_user_access_id
    join app.user_accounts ua on ua.id=cua.user_account_id join app.access_profiles ap on ap.id=upa.profile_id
    join app.churches c on c.id=cua.church_id
   where lower(ap.code)='master' and cua.status='active' and c.status='active' and ua.auth_user_id is not null
   order by (lower(c.name) like '%demo%') desc limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub',v_auth,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);

  a := app.v39_public_word_save(v_c, '{"titulo":"Teste A","texto":"texto a","autor":"Teste"}');
  b := app.v39_public_word_save(v_c, '{"titulo":"Teste B","texto":"texto b","autor":"Teste"}');
  select count(*) into n from app.public_words where church_id=v_c and status='published';
  if n<>1 then raise exception 'FALHA: publicadas=%', n; end if;
  j := app.v39_public_page_get(v_c);
  if not (j->'arquivadas') @> jsonb_build_array(jsonb_build_object('id', a->>'id')) then raise exception 'FALHA: A nao arquivada'; end if;
  if app.v39_gab_panel(v_c)::text not like '%'||(b->>'id')||'%' then raise exception 'FALHA: painel sem id'; end if;

  perform app.v39_public_page_save(v_c, '{"ativa":true,"palavra":false}');
  if jsonb_array_length(app.edge_public_page(v_slug)->'palavras')<>0 then raise exception 'FALHA: chave desligada mostra palavra'; end if;
  perform app.v39_public_page_save(v_c, '{"ativa":true}');
  if (private.v39_pub_cfg(v_c)->>'palavra')::boolean then raise exception 'FALHA: salvar sem a chave religou'; end if;
  perform app.v39_public_page_save(v_c, '{"ativa":true,"palavra":true}');
  if jsonb_array_length(app.edge_public_page(v_slug)->'palavras')<>1 then raise exception 'FALHA: chave ligada nao mostra'; end if;

  begin perform app.v39_public_word_delete(v_c,(b->>'id')::uuid,''); raise exception 'FALHA: excluiu sem motivo';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  perform app.v39_public_word_delete(v_c,(b->>'id')::uuid,'teste');
  perform app.v39_public_word_delete(v_c,(a->>'id')::uuid,'teste');
  select count(*) into n from app.public_words where id in ((a->>'id')::uuid,(b->>'id')::uuid) and status='deleted';
  if n<>2 then raise exception 'FALHA: excluidas=%', n; end if;
  j := app.v39_public_page_get(v_c);
  if (j->'palavras')::text||(j->'arquivadas')::text like '%Teste %' then raise exception 'FALHA: excluida ainda listada'; end if;

  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000000"}', true);
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000000', true);
  begin perform app.v39_public_word_delete(v_c,(a->>'id')::uuid,'x'); raise exception 'FALHA: sem acesso excluiu';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  raise exception 'TESTE PALAVRA_GAB_1 CONCLUIDO (nada foi gravado): OK';
end
$t$;
rollback;
