-- MIN_PERM_1_reverter: volta Ministérios + Kids para a regra de antes (nível fixo em cada função).
-- Recria as 30 funções a partir de private.min_perm1_backup e tira o que o MIN_PERM_1 criou.
-- Para por segurança se o master já tiver mudado o padrão (histórico) ou dado exceção por pessoa num ministério:
-- nesses casos, desfaça na tela antes, para não perder o registro.

begin;

do $r$
declare b record;
begin
  if to_regclass('private.min_perm1_backup') is null then raise exception 'MIN_PERM_1 não está aplicado (private.min_perm1_backup não existe)'; end if;
  if exists (select 1 from app.min_role_defaults_history) then
    raise exception 'MIN_PERM_1_reverter: o padrão Líder × Voluntário já foi alterado pelo master (há histórico). Reverter apagaria esse registro.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where (p.module_code = 'kids' or p.code like 'ministries.%') and o.scope_type = 'specific_record' and o.revoked_at is null) then
    raise exception 'MIN_PERM_1_reverter: há exceção por pessoa num ministério. Volte essas pessoas para "Padrão" antes.';
  end if;

  for b in select fname, def from private.min_perm1_backup loop
    execute b.def;
  end loop;

  drop function app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text);
  drop function app.v39_min_member_access_get(uuid, uuid);
  drop function app.v39_min_role_defaults_set(uuid, text, text, boolean, text);
  drop function app.v39_min_role_defaults_get(uuid);
  drop function private.v39_min_pode(uuid, uuid, text);
  drop function private.v39_min_padrao(uuid, text, uuid);
  drop table app.min_role_defaults_history;
  drop table app.min_role_defaults;

  delete from app.profile_permissions pp using app.permissions p
   where p.id = pp.permission_id
     and p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage');
  -- permissão referenciada em outro lugar (exceção revogada, log) fica inativa; sem referência, sai
  update app.permissions set is_active = false, updated_at = now()
   where code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and exists (select 1 from app.user_permission_overrides o where o.permission_id = app.permissions.id);
  delete from app.permissions p
   where p.code in ('kids.checkin','kids.register','kids.child_profile','kids.consent','kids.graduate','kids.families.manage','ministries.events.manage')
     and not exists (select 1 from app.user_permission_overrides o where o.permission_id = p.id);

  drop table private.min_perm1_backup;
end $r$;

commit;

-- VERIFICACAO (deve dar true)
select to_regclass('app.min_role_defaults') is null as tabela_removida,
       pg_get_functiondef('app.v39_kids_checkin'::regproc) like '%''volunteer''%' as checkin_volta_ao_nivel;
