-- TESTE AJUSTES_1 (nada e gravado: o bloco termina em erro de proposito).
do $t$
declare u uuid; au uuid; r text[];
begin
  execute $ddl$
create table app.user_shortcuts (user_account_id uuid primary key references app.user_accounts(id), ids text[] not null default '{}', updated_at timestamptz not null default now())
$ddl$;
  execute $ddl$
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
  end $f$
$ddl$;
  select a.id, a.auth_user_id into u, au from app.user_accounts a join app.church_user_access c on c.user_account_id = a.id
   where a.status = 'active' and c.status = 'active' and a.auth_user_id is not null limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true);
  if app.v39_my_shortcuts() is not null then raise exception 'FALHOU T1'; end if;
  r := app.v39_my_shortcuts(array['financeiro','cultos']);
  if r <> array['financeiro','cultos'] or app.v39_my_shortcuts() <> r then raise exception 'FALHOU T2: %', r; end if;
  if app.v39_my_shortcuts(array[]::text[]) <> array[]::text[] then raise exception 'FALHOU T3'; end if;
  begin perform app.v39_my_shortcuts(array['a','b','c','d','e','f','g','h']); raise exception 'FALHOU T4';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin perform app.v39_my_shortcuts(array['<x>']); raise exception 'FALHOU T5';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', '{}', true);
  begin perform app.v39_my_shortcuts(); raise exception 'FALHOU T6';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  raise exception 'TESTE AJUSTES_1 CONCLUIDO (nada foi gravado): T1 a T6 ok';
end $t$;
