-- MIN_PERM_2_reverter: volta o cadastro do ministério para "detalhes só master e pastor" (como no MIN_PERM_1).
-- Recria v39_min_list e v39_min_role_defaults_get a partir de private.min_perm2_backup, tira a RPC do líder e a permissão.
-- O que o líder já gravou nos ministérios e o histórico (ministry_history) ficam como estão.
-- Para por segurança se o master já tiver mudado o padrão desta função (histórico ou padrão da igreja) ou dado exceção
-- por pessoa: nesses casos, desfaça na tela antes, para não perder o registro.

begin;

do $r$
declare b record; v_pid uuid;
begin
  if to_regclass('private.min_perm2_backup') is null then raise exception 'MIN_PERM_2 não está aplicado (private.min_perm2_backup não existe)'; end if;
  select id into v_pid from app.permissions where code = 'ministries.details.manage';
  if exists (select 1 from app.min_role_defaults_history where permission_id = v_pid)
     or exists (select 1 from app.min_role_defaults where permission_id = v_pid and church_id is not null) then
    raise exception 'MIN_PERM_2_reverter: o padrão de "Editar detalhes do ministério" já foi alterado pelo master. Reverter apagaria esse registro.';
  end if;
  if exists (select 1 from app.user_permission_overrides where permission_id = v_pid and revoked_at is null) then
    raise exception 'MIN_PERM_2_reverter: há exceção por pessoa em "Editar detalhes do ministério". Volte essas pessoas para "Padrão" antes.';
  end if;

  for b in select fname, def from private.min_perm2_backup loop
    execute b.def;
  end loop;

  drop function app.v39_min_details_save(uuid, uuid, jsonb);
  delete from app.min_role_defaults where permission_id = v_pid and church_id is null;
  delete from app.profile_permissions where permission_id = v_pid;
  -- referenciada em exceção revogada fica inativa; sem referência, sai
  update app.permissions set is_active = false, updated_at = now()
   where id = v_pid and exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);
  delete from app.permissions p where p.id = v_pid and not exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);

  drop table private.min_perm2_backup;
end $r$;

commit;

-- VERIFICACAO (deve dar true)
select to_regprocedure('app.v39_min_details_save(uuid,uuid,jsonb)') is null as rpc_removida,
       pg_get_functiondef('app.v39_min_list(uuid)'::regprocedure) not like '%podeDetalhes%' as lista_como_antes;
