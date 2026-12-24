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
