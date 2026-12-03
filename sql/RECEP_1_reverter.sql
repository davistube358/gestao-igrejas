-- RECEP_1_reverter: volta a Recepção como estava antes do RECEP_1, a partir de private.recep1_backup.
-- Reabre as atribuições encerradas pelo RECEP_1, o padrão das equipes, as opções do cadastro, o módulo e o perfil,
-- e tira events.view do Voluntário base (só se foi o RECEP_1 que pôs).
-- updated_at não volta: o gatilho set_updated_at grava a hora do reverter (registro de quando mudou).

begin;

do $r$
begin
  if to_regclass('private.recep1_backup') is null then raise exception 'RECEP_1 não está aplicado (private.recep1_backup não existe)'; end if;

  update app.access_profiles ap set is_active = (b.antes->>'is_active')::boolean, description = b.antes->>'description'
    from private.recep1_backup b where b.tabela = 'access_profiles' and b.id = ap.id;

  update app.access_modules am set is_active = (b.antes->>'is_active')::boolean
    from private.recep1_backup b where b.tabela = 'access_modules' and am.code = b.antes->>'code';

  update app.access_profile_signup s set show_in_signup = (b.antes->>'show_in_signup')::boolean
    from private.recep1_backup b where b.tabela = 'access_profile_signup' and b.id = s.id;

  update app.ministry_default_profiles m set is_active = (b.antes->>'is_active')::boolean
    from private.recep1_backup b where b.tabela = 'ministry_default_profiles' and b.id = m.id;

  update app.user_profile_assignments u set valid_until = (b.antes->>'valid_until')::timestamptz
    from private.recep1_backup b where b.tabela = 'user_profile_assignments' and b.id = u.id;

  delete from app.profile_permissions pp using private.recep1_backup b
   where b.tabela = 'profile_permissions' and b.criado and b.id = pp.id;

  drop table private.recep1_backup;
end $r$;

commit;

-- VERIFICACAO (deve dar true)
select (select is_active from app.access_profiles where code = 'reception' and church_id is null) as perfil_ativo_de_novo,
       to_regclass('private.recep1_backup') is null as backup_removido;
