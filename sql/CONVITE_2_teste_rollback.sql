-- CONVITE_2_teste_rollback: convidar por público (app.event_audience_people). Testa numa transação e desfaz tudo.
-- Resultado esperado: ERROR: P0001: TESTE CONVITE_2 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_au text; v_g uuid; v_r text; v_j jsonb; v_n integer; v_m integer; v_res text := '';
begin
  if to_regclass('app.msg_groups') is null or to_regclass('app.event_invitees') is null then raise exception 'TESTE CONVITE_2: faltam GRUPOS_1 ou CONVITE_1'; end if;
  if to_regprocedure('app.event_audience_people(uuid,text,uuid)') is not null then raise exception 'CONVITE_2 já está aplicado'; end if;
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.person_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and ua.auth_user_id is not null;
  for v_au in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_au, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'true' then v_master := v_au; end if;
    if v_sem is null and pg_temp.g_sub(v_au, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'false' then v_sem := v_au; end if;
  end loop;
  if v_master is null or v_sem is null then raise exception 'TESTE CONVITE_2: faltam usuários com e sem worship.create'; end if;

  execute $corpo$
-- Agenda: pessoas de um público (grupo de envio, GC, ministério, membros, todos, visitantes) para incluir como convidados de uma vez.
-- Mesma regra de público dos comunicados (private.atend_broadcast_people). Só leitura; quem usa é quem administra cultos e eventos.
create function app.event_audience_people(p_church_id uuid, p_audience text, p_ref uuid default null) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); v jsonb;
  begin
    if p_audience is null or p_audience not in ('all','members','visitors','gc','ministry','group') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Publico invalido'); end if;
    perform private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref, null::uuid[]);
    select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name)) order by p.full_name), '[]'::jsonb)
      into v from private.atend_broadcast_people(p_church_id, p_audience, p_ref, null::uuid[]) x(pid) join app.people p on p.id = x.pid;
    if jsonb_array_length(v) > 500 then perform app.raise_domain_error('INVITE_TOO_MANY', 'No maximo 500 pessoas por vez'); end if;
    return jsonb_build_object('pessoas', v);
  end $f$;
revoke all on function app.event_audience_people(uuid, text, uuid) from public, anon;
grant execute on function app.event_audience_people(uuid, text, uuid) to authenticated;
  $corpo$;

  if has_function_privilege('anon', 'app.event_audience_people(uuid,text,uuid)', 'execute') then raise exception 'T1: anon executa'; end if;
  if not has_function_privilege('authenticated', 'app.event_audience_people(uuid,text,uuid)', 'execute') then raise exception 'T1: authenticated sem execute'; end if;
  v_res := v_res || 'T1 ';

  insert into app.msg_groups (church_id, name, kind, people)
  select v_ch, 'TESTE CONVITE_2', 'pessoas', array_agg(person_id) from (select cp.person_id from app.church_people cp join app.people p on p.id = cp.person_id
    where cp.church_id = v_ch and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null and cp.status in ('active','integrated','member') limit 3) x
  returning id, cardinality(people) into v_g, v_n;
  v_r := pg_temp.g_como(v_master, format('select app.event_audience_people(%L, %L, %L)::text', v_ch, 'group', v_g));
  if v_r like 'X:%' or jsonb_array_length(v_r::jsonb -> 'pessoas') <> v_n then raise exception 'T2 grupo: %', v_r; end if;
  v_res := v_res || 'T2 ';

  select count(*) into v_m from private.atend_broadcast_people(v_ch, 'members', null, null::uuid[]);
  v_r := pg_temp.g_como(v_master, format('select jsonb_array_length(app.event_audience_people(%L, %L) -> %L)::text', v_ch, 'members', 'pessoas'));
  if v_m <= 500 and v_r <> v_m::text then raise exception 'T3 membros: % x %', v_r, v_m; end if;
  v_res := v_res || 'T3 ';

  v_r := pg_temp.g_como(v_sem, format('select app.event_audience_people(%L, %L)::text', v_ch, 'members'));
  if v_r not like 'X:PERMISSION_DENIED%' then raise exception 'T4: %', v_r; end if;
  v_res := v_res || 'T4 ';

  v_r := pg_temp.g_como(v_master, format('select app.event_audience_people(%L, %L)::text', v_ch, 'people'));
  if v_r not like 'X:%' then raise exception 'T5 people: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_audience_people(%L, %L, %L)::text', v_ch, 'group', gen_random_uuid()));
  if v_r not like 'X:%' then raise exception 'T5 grupo alheio: %', v_r; end if;
  v_res := v_res || 'T5 ';

  raise exception 'TESTE CONVITE_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
