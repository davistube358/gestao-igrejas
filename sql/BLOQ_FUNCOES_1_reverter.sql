-- BLOQ_FUNCOES_1: volta ao LV_DEVOLVE_1 (só o Lar de Vida). Funções já retiradas continuam retiradas; a lista fica em app.v39_block_releases.
drop function if exists app.v39_block_preview(uuid, uuid, text);
create or replace function private.v39_lv_tg_bloqueio()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare r record;
begin
  /* o bloqueio nunca pode falhar por causa da devolução das casas */
  begin
    if tg_table_name = 'user_permission_overrides' then
      if not exists (select 1 from app.permissions p where p.id = new.permission_id and p.module_code = 'life_home') then return new; end if;
      for r in select cua.church_id, ua.person_id from app.church_user_access cua
                 join app.user_accounts ua on ua.id = cua.user_account_id
                where cua.id = new.church_user_access_id and ua.person_id is not null loop
        perform private.v39_lv_devolver(r.church_id, r.person_id, 'Responsável bloqueado no Lar de Vida');
      end loop;
    elsif tg_table_name = 'church_user_access' then
      for r in select ua.person_id from app.user_accounts ua where ua.id = new.user_account_id and ua.person_id is not null loop
        perform private.v39_lv_devolver(new.church_id, r.person_id, 'Responsável com acesso bloqueado');
      end loop;
    else
      for r in select cua.church_id from app.church_user_access cua where cua.user_account_id = new.id loop
        if new.person_id is not null then
          perform private.v39_lv_devolver(r.church_id, new.person_id, 'Responsável com conta bloqueada');
        end if;
      end loop;
    end if;
  exception when others then
    raise warning '[LV_DEVOLVE_1] %: %', tg_table_name, sqlerrm;
  end;
  return new;
end $f$;
revoke all on function private.v39_lv_tg_bloqueio() from public, anon, authenticated;
drop function if exists private.v39_devolver_funcoes(uuid, uuid, text, text);
drop function if exists private.v39_funcoes_da_pessoa(uuid, uuid);
