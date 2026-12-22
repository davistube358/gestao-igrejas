-- AJUSTES_1 · atalhos escolhidos por cada usuario, guardados na conta.
-- APLICADO em 22/12/2026.

create table if not exists app.user_shortcuts (
  user_account_id uuid primary key references app.user_accounts(id),
  ids text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table app.user_shortcuts enable row level security;
revoke all on app.user_shortcuts from anon, authenticated;

create or replace function app.v39_my_shortcuts(p_ids text[] default null)
returns text[] language plpgsql security definer set search_path = pg_catalog, app as $f$
  declare v_ua uuid := app.current_user_account_id();
  begin
    if v_ua is null or not exists (select 1 from app.user_accounts u join app.church_user_access c on c.user_account_id = u.id
        where u.id = v_ua and u.status = 'active' and c.status = 'active') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if p_ids is not null then
      if cardinality(p_ids) > 7 or exists (select 1 from unnest(p_ids) x where x is null or x !~ '^[a-z0-9_-]{1,30}$') then
        perform app.raise_domain_error('INVALID_INPUT', 'Escolha no maximo 7 atalhos');
      end if;
      insert into app.user_shortcuts (user_account_id, ids) values (v_ua, p_ids)
      on conflict (user_account_id) do update set ids = excluded.ids, updated_at = now();
    end if;
    return (select ids from app.user_shortcuts where user_account_id = v_ua);
  end $f$;
revoke all on function app.v39_my_shortcuts(text[]) from public, anon;
grant execute on function app.v39_my_shortcuts(text[]) to authenticated;
