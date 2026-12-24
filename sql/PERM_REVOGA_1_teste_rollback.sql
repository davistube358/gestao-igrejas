-- PERM_REVOGA_1: teste com rollback. A exceção final desfaz tudo (inclusive o DDL abaixo). Gerado a partir do aplicar.
-- PERM_REVOGA_1: foto e arquivo exigem permissão; acesso revogado encerra as permissões individuais concedidas.
-- Nada é apagado. Rodar depois do PERM_REVOGA_1_teste_rollback.sql.

-- 1) Remover foto: quem gerencia fotos, quem pode editar o cadastro ou a própria pessoa (regra da tela); arquivo passa a 'archived' (antes quebrava files_status_integrity).
create or replace function app.v39_remove_person_photo(p_church_id uuid, p_person_id uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $function$
declare v_actor uuid := app.current_user_account_id(); v_aviso text;
begin
  if v_actor is null or not app.v39_has_church_access(p_church_id)
     or not (app.has_permission('people.photo.manage', p_church_id, 'church', p_church_id)
     or app.v39_pode_editar_pessoa(p_church_id, p_person_id)
     or exists (select 1 from app.user_accounts ua where ua.id = v_actor and ua.person_id = p_person_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao para remover fotos');
  end if;
  update app.file_links set is_active = false, unlinked_at = now(), unlinked_by_user_account_id = v_actor,
         unlink_reason = coalesce(nullif(btrim(p_reason),''), 'Foto removida no app')
   where church_id = p_church_id and entity_id = p_person_id and unlinked_at is null
     and file_id in (select f.id from app.files f join app.file_repositories r on r.id = f.repository_id
                      where r.code like 'person-photos%' or r.storage_reference = 'person-photos');
  update app.people p set photo_file_id = null, updated_at = now(), updated_by = v_actor
   where p.id = p_person_id and exists (select 1 from app.files f where f.id = p.photo_file_id and f.church_id = p_church_id);
  update app.files f set status = 'archived', archived_at = now(), updated_by_user_account_id = v_actor
   where f.church_id = p_church_id and f.owner_person_id = p_person_id and f.archived_at is null and f.deleted_at is null
     and f.repository_id in (select id from app.file_repositories where code like 'person-photos%' or storage_reference = 'person-photos');
  begin
    update storage.objects set metadata = coalesce(metadata, '{}'::jsonb) || '{"g2_removida":"true"}'::jsonb
     where bucket_id = 'person-photos' and name like p_church_id::text || '/' || p_person_id::text || '/%';
  exception when others then v_aviso := sqlerrm;
  end;
  return jsonb_build_object('ok', true, 'aviso', v_aviso);
end $function$;

-- 2) Desvincular: só foto de pessoa, com a mesma regra.
create or replace function app.v39_unlink_file(p_church_id uuid, p_link_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $function$
declare v_id uuid; v_file uuid; v_person uuid; v_actor uuid := app.current_user_account_id();
begin
  perform app.assert_church_access(p_church_id);
  select entity_id into v_person from app.file_links
   where id = p_link_id and church_id = p_church_id and is_active and entity_schema = 'app' and entity_name = 'people';
  if v_actor is null or not (app.has_permission('people.photo.manage', p_church_id, 'church', p_church_id)
     or coalesce(app.v39_pode_editar_pessoa(p_church_id, v_person), false)
     or exists (select 1 from app.user_accounts ua where ua.id = v_actor and ua.person_id = v_person)) then
    perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao para remover arquivos');
  end if;
  update app.file_links set is_active = false, unlinked_at = now(), unlinked_by_user_account_id = v_actor, unlink_reason = p_reason
   where id = p_link_id and church_id = p_church_id and is_active and entity_schema = 'app' and entity_name = 'people'
   returning id, file_id, entity_id into v_id, v_file, v_person;
  if v_id is null then raise exception 'ACTIVE_FILE_LINK_NOT_FOUND'; end if;
  update app.people set photo_file_id = null, updated_at = now(), updated_by = v_actor where id = v_person and photo_file_id = v_file;
  return jsonb_build_object('link_id', v_id, 'status', 'unlinked');
end $function$;

-- 3) Vincular arquivo: nenhuma tela usa; sai do alcance do usuário logado.
revoke execute on function app.v39_link_file(uuid,uuid,text,text,uuid,text,text) from public, anon, authenticated;

-- 4) Acesso revogado encerra as permissões individuais do tipo "permitir" (as de "negar" ficam: são restrição).
create or replace function private.v39_revoga_excecoes()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app' as $function$
begin
  update app.user_permission_overrides o
     set revoked_at = now(),
         revoked_by_user_account_id = coalesce(app.current_user_account_id(), new.updated_by, o.granted_by_user_account_id),
         revocation_reason = 'Acesso revogado'
   where o.church_user_access_id = new.id and o.revoked_at is null and o.effect = 'allow';
  return null;
end $function$;
revoke execute on function private.v39_revoga_excecoes() from public, anon, authenticated;

drop trigger if exists perm_revoga1_cua on app.church_user_access;
create trigger perm_revoga1_cua after update of status on app.church_user_access
  for each row when (new.status = 'revoked' and old.status is distinct from 'revoked')
  execute function private.v39_revoga_excecoes();

-- 5) O que já estava revogado (32 linhas em 2 acessos na conferência de 23/12).
update app.user_permission_overrides o
   set revoked_at = now(), revoked_by_user_account_id = coalesce(a.updated_by, o.granted_by_user_account_id),
       revocation_reason = 'Acesso já revogado (PERM_REVOGA_1)'
  from app.church_user_access a
 where a.id = o.church_user_access_id and a.status = 'revoked' and o.revoked_at is null and o.effect = 'allow';

do $t$
declare
  ig uuid := 'dec0de00-0000-4000-8000-000000000001';
  u_ok uuid; u_no uuid; v_person uuid; v_path text; v_r jsonb; v_link uuid; v_file uuid; v_err text; ac uuid; v_perm uuid; v_by uuid; n int; antes int; v_own uuid;
begin
  select auth_user_id into u_ok from app.user_accounts where username='treino.master';
  select auth_user_id into u_no from app.user_accounts where username='demo.camila';
  select p.id into v_person from app.church_people cp join app.people p on p.id=cp.person_id
   where cp.church_id=ig and cp.ended_at is null and p.status='active' and p.photo_file_id is null limit 1;

  -- T0: o que já estava revogado foi encerrado
  select count(*) into n from app.user_permission_overrides o join app.church_user_access a on a.id=o.church_user_access_id
   where a.status='revoked' and o.revoked_at is null and o.effect='allow';
  if n<>0 then raise exception 'FALHA T0 %', n; end if;

  -- registra uma foto como quem tem permissão
  perform set_config('request.jwt.claim.sub', u_ok::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub',u_ok,'role','authenticated')::text, true);
  v_path := ig||'/people/'||v_person||'/'||gen_random_uuid()||'.jpg';
  insert into storage.objects(bucket_id,name,metadata) values ('person-photos', v_path, '{"size":1000,"mimetype":"image/jpeg"}');
  v_r := app.register_person_photo(ig, v_person, v_path, 'foto.jpg', null);
  v_link := (v_r->>'link_id')::uuid; v_file := (v_r->>'file_id')::uuid;

  -- T1/T2: sem permissão não remove nem desvincula
  perform set_config('request.jwt.claim.sub', u_no::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub',u_no,'role','authenticated')::text, true);
  begin perform app.v39_remove_person_photo(ig, v_person, 'x'); raise exception 'FALHA T1';
  exception when others then v_err := sqlerrm; if v_err like 'FALHA%' or v_err !~* 'permiss|PERMISSION' then raise exception 'FALHA T1 %', v_err; end if; end;
  begin perform app.v39_unlink_file(ig, v_link, 'x'); raise exception 'FALHA T2';
  exception when others then v_err := sqlerrm; if v_err like 'FALHA%' or v_err !~* 'permiss|PERMISSION' then raise exception 'FALHA T2 %', v_err; end if; end;

  -- T3: com permissão remove (antes quebrava na constraint)
  perform set_config('request.jwt.claim.sub', u_ok::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub',u_ok,'role','authenticated')::text, true);
  perform app.v39_remove_person_photo(ig, v_person, 'teste');
  if exists(select 1 from app.people where id=v_person and photo_file_id is not null) then raise exception 'FALHA T3 pessoa'; end if;
  if not exists(select 1 from app.files where id=v_file and status='archived') then raise exception 'FALHA T3 arquivo'; end if;
  if exists(select 1 from app.file_links where id=v_link and is_active) then raise exception 'FALHA T3 link'; end if;

  -- T4: desvincular com permissão
  v_path := ig||'/people/'||v_person||'/'||gen_random_uuid()||'.jpg';
  insert into storage.objects(bucket_id,name,metadata) values ('person-photos', v_path, '{"size":1000,"mimetype":"image/jpeg"}');
  v_r := app.register_person_photo(ig, v_person, v_path, 'foto.jpg', null);
  perform app.v39_unlink_file(ig, (v_r->>'link_id')::uuid, 'teste');
  if exists(select 1 from app.people where id=v_person and photo_file_id is not null) then raise exception 'FALHA T4'; end if;

  -- T5: grants
  if has_function_privilege('authenticated','app.v39_link_file(uuid,uuid,text,text,uuid,text,text)','execute') then raise exception 'FALHA T5 link'; end if;
  if not has_function_privilege('authenticated','app.v39_remove_person_photo(uuid,uuid,text)','execute')
     or not has_function_privilege('authenticated','app.v39_unlink_file(uuid,uuid,text)','execute') then raise exception 'FALHA T5'; end if;

  -- T8: a própria pessoa remove a própria foto, mesmo sem a permissão
  select u.person_id into v_own from app.user_accounts u join app.people p on p.id=u.person_id where u.username='demo.camila' and p.photo_file_id is null;
  if v_own is null then raise exception 'FALHA T8 sem pessoa'; end if;
  v_path := ig||'/people/'||v_own||'/'||gen_random_uuid()||'.jpg';
  insert into storage.objects(bucket_id,name,metadata) values ('person-photos', v_path, '{"size":1000,"mimetype":"image/jpeg"}');
  perform app.register_person_photo(ig, v_own, v_path, 'foto.jpg', null);
  perform set_config('request.jwt.claim.sub', u_no::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub',u_no,'role','authenticated')::text, true);
  perform app.v39_remove_person_photo(ig, v_own, 'teste');
  if exists(select 1 from app.people where id=v_own and photo_file_id is not null) then raise exception 'FALHA T8'; end if;

  -- T6/T7: suspender mantém; revogar encerra "permitir" e mantém "negar"
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  select a.id, a.user_account_id into ac, v_by from app.church_user_access a join app.user_accounts u on u.id=a.user_account_id
   where a.church_id=ig and u.username='demo.camila';
  select id into v_perm from app.permissions where code='people.photo.manage';
  insert into app.user_permission_overrides(church_user_access_id,permission_id,effect,scope_type,justification,granted_by_user_account_id)
  values (ac,v_perm,'allow','church','teste',v_by),(ac,v_perm,'deny','own_record','teste',v_by);
  select count(*) into antes from app.user_permission_overrides where church_user_access_id=ac and revoked_at is null and effect='allow';
  update app.church_user_access set status='suspended' where id=ac;
  select count(*) into n from app.user_permission_overrides where church_user_access_id=ac and revoked_at is null and effect='allow';
  if n<>antes then raise exception 'FALHA T6'; end if;
  update app.church_user_access set status='revoked', ended_at=greatest(now(),coalesce(started_at,now())), end_reason='teste revogacao' where id=ac;
  select count(*) into n from app.user_permission_overrides where church_user_access_id=ac and revoked_at is null and effect='allow';
  if n<>0 then raise exception 'FALHA T7 allow'; end if;
  select count(*) into n from app.user_permission_overrides where church_user_access_id=ac and revoked_at is null and effect='deny';
  if n<1 then raise exception 'FALHA T7 deny'; end if;

  raise exception 'TESTE PERM_REVOGA_1 CONCLUIDO (nada foi gravado): T0-T8 PASS';
end $t$;
