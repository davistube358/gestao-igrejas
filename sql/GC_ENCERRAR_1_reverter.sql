-- GC_ENCERRAR_1 · REVERTER: delete_growth_group volta a ser a exclusão física (que o banco recusa quando há agenda ou histórico).
-- GCs já encerrados continuam encerrados (status 'closed', com data e motivo).
begin;
create or replace function app.delete_growth_group(p_church_id uuid, p_growth_group_id uuid, p_reason text)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare
  v_name text;
begin
  if app.current_user_account_id() is null then
    raise exception 'PERMISSION_DENIED: usuario nao autenticado';
  end if;
  if not private.has_active_profile_in_church(p_church_id,array['master']::text[]) then
    raise exception 'PERMISSION_DENIED: somente master pode excluir GC';
  end if;
  if nullif(btrim(p_reason),'') is null then
    raise exception 'REASON_REQUIRED';
  end if;

  select name into v_name
  from app.growth_groups
  where id = p_growth_group_id and church_id = p_church_id
  for update;
  if not found then raise exception 'GC_NOT_FOUND'; end if;

  begin
    delete from app.growth_groups
    where id = p_growth_group_id and church_id = p_church_id;
  exception when foreign_key_violation then
    raise exception 'GC_HAS_DEPENDENCIES: inative o GC para preservar historico';
  end;

  return jsonb_build_object('ok',true,'id',p_growth_group_id,'name',v_name,'reason',p_reason);
end;
$function$;
commit;
