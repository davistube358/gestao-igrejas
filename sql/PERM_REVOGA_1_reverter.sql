-- Reverte o PERM_REVOGA_1 (funções anteriores e gatilho). As permissões encerradas continuam encerradas, de propósito.
drop trigger if exists perm_revoga1_cua on app.church_user_access;
drop function if exists private.v39_revoga_excecoes();
grant execute on function app.v39_link_file(uuid,uuid,text,text,uuid,text,text) to authenticated;
create or replace function app.v39_unlink_file(p_church_id uuid, p_link_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $function$
declare v_id uuid;
begin
  perform app.assert_church_access(p_church_id);
  update app.file_links set is_active=false,unlinked_at=now(),unlinked_by_user_account_id=app.current_user_account_id(),unlink_reason=p_reason
   where id=p_link_id and church_id=p_church_id and is_active=true returning id into v_id;
  if v_id is null then raise exception 'ACTIVE_FILE_LINK_NOT_FOUND'; end if;
  return jsonb_build_object('link_id',v_id,'status','unlinked');
end $function$;
-- v39_remove_person_photo: a versão anterior falhava ao remover foto registrada; não há motivo para voltar a ela.
