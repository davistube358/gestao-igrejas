-- PUBLICO_3 - TESTE COM ROLLBACK (nada e gravado; o agendamento nao entra no teste)
-- TESTADO em 22/12/2026 (MCP execute_sql, banco real).
create or replace function private.v39_pub_limpar() returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_ids uuid[];
begin
  with alvo as (
    update app.public_requests
       set name = 'Removido', phone = '0000000000', district = null, ip_hash = null, note = null
     where created_at < now() - interval '6 months' and phone <> '0000000000'
    returning id)
  select array_agg(id) into v_ids from alvo;
  if v_ids is null then return 0; end if;
  update app.notifications set body = 'Pedido antigo: os dados foram removidos.'
   where source_type = 'public_request' and source_id = any(v_ids);
  return cardinality(v_ids);
end $f$;

revoke all on function private.v39_pub_limpar() from public, anon, authenticated;

do $t$
declare v_ch uuid := gen_random_uuid(); v_g uuid; v_old uuid; v_new uuid; v_au uuid := gen_random_uuid(); v_u uuid; v_p uuid;
begin
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste Ret', 'teste-ret-' || left(v_ch::text, 8));
  insert into auth.users (id, email) values (v_au, 'r-' || left(v_au::text, 8) || '@teste.invalid');
  insert into app.people (full_name) values ('Pessoa Ficticia Ret') returning id into v_p;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 'ret' || left(v_au::text, 8)) returning id into v_u;
  insert into app.growth_groups (church_id, name, status) values (v_ch, 'GC Ret', 'active') returning id into v_g;
  insert into app.public_requests (church_id, growth_group_id, name, phone, district, ip_hash, note, created_at)
  values (v_ch, v_g, 'Antigo Ficticio', '16999990000', 'Centro', 'abc', 'obs', now() - interval '7 months') returning id into v_old;
  insert into app.public_requests (church_id, growth_group_id, name, phone, created_at)
  values (v_ch, v_g, 'Recente Ficticio', '16988880000', now() - interval '5 months') returning id into v_new;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
  select v_ch, v_u, 'gc_conhecer', 'Quer conhecer o GC Ret', x.n || ' pediu', 'public_request', x.i, 'high', 'unread', '{}'::jsonb from (values (v_old, 'Antigo Ficticio'), (v_new, 'Recente Ficticio')) x(i, n);
  if private.v39_pub_limpar() < 1 then raise exception 'FALHOU T1'; end if;
  if not exists (select 1 from app.public_requests where id = v_old and name = 'Removido' and phone = '0000000000' and district is null and ip_hash is null and note is null) then raise exception 'FALHOU T2'; end if;
  if (select body from app.notifications where source_id = v_old) like '%Antigo%' then raise exception 'FALHOU T3'; end if;
  if not exists (select 1 from app.public_requests where id = v_new and name = 'Recente Ficticio' and phone = '16988880000')
     or (select body from app.notifications where source_id = v_new) not like '%Recente%' then raise exception 'FALHOU T4'; end if;
  if private.v39_pub_limpar() <> 0 then raise exception 'FALHOU T5'; end if;
  if has_function_privilege('authenticated', 'private.v39_pub_limpar()', 'execute') then raise exception 'FALHOU T6'; end if;
  raise exception 'TESTE PUBLICO_3 CONCLUIDO (nada foi gravado): T1-T6 ok; pg_cron=%', (select count(*) from pg_extension where extname = 'pg_cron');
end $t$;
