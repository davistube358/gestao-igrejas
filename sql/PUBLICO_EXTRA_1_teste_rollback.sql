-- PUBLICO_EXTRA_1_teste_rollback: pessoas além do público. Testa numa transação e desfaz tudo.
-- Resultado esperado: ERROR: P0001: TESTE PUBLICO_EXTRA_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_au text; v_g uuid; v_ev uuid; v_in uuid; v_extra uuid; v_fora uuid; v_r text; v_res text := '';
  v_antes text; v_depois text; v_b uuid; v_sql text;
begin
  if position('/* extras */' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) > 0 then raise exception 'PUBLICO_EXTRA_1 já está aplicado'; end if;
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
    if v_master is null and pg_temp.g_sub(v_au, format('select (private.v39_pode(%L, %L) and private.v39_pode(%L, %L))::text', v_ch, 'worship.create', v_ch, 'atend.manage')) = 'true' then v_master := v_au; end if;
  end loop;
  if v_master is null then raise exception 'TESTE PUBLICO_EXTRA_1: falta usuário com worship.create e atend.manage'; end if;

  select string_agg(md5(x), ',' order by x) into v_antes from private.atend_broadcast_people(v_ch, 'members', null, null::uuid[]) y, lateral (select y::text x) z;

  select cp.person_id into v_in from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null and cp.status in ('active','integrated','member') limit 1;
  select cp.person_id into v_extra from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null and cp.status not in ('closed','transferred','inactive') and cp.person_id <> v_in limit 1;
  select cp.person_id into v_fora from app.church_people cp where cp.church_id <> v_ch and cp.ended_at is null
     and not exists (select 1 from app.church_people c2 where c2.person_id = cp.person_id and c2.church_id = v_ch) limit 1;
  insert into app.msg_groups (church_id, name, kind, people) values (v_ch, 'TESTE PUBLICO_EXTRA_1', 'pessoas', array[v_in]) returning id into v_g;
  insert into app.church_events (church_id, name, event_type, starts_at, status) values (v_ch, 'TESTE PUBLICO_EXTRA_1', 'Retiro', now() + interval '3 days', 'planned') returning id into v_ev;

  execute $corpo$
-- "+ Pessoa": audience_people passa a valer também como pessoas ALÉM do público (grupo, GC, ministério etc.) no comunicado
-- e na mensagem do culto/evento. No público "Pessoas escolhidas" nada muda. Todos os envios já passam b.audience_people.
alter table app.atend_broadcasts drop constraint atend_broadcasts_people_check, add constraint atend_broadcasts_people_check check ((audience <> 'people' or audience_people is not null) and (audience_people is null or cardinality(audience_people) between 1 and 500));
alter table app.church_event_messages drop constraint church_event_messages_people_check, add constraint church_event_messages_people_check check ((audience <> 'people' or audience_people is not null) and (audience_people is null or cardinality(audience_people) between 1 and 500));
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 2 loop
      n := (length(d) - length(replace(d, p_pares[i*2-1], ''))) / length(p_pares[i*2-1]);
      if n <> 1 then raise exception 'PUBLICO_EXTRA_1: % trecho % aparece % vez(es), esperado 1', p_fn, i, n; end if;
      d := replace(d, p_pares[i*2-1], p_pares[i*2]);
    end loop;
    execute d;
  end $tr$;
select pg_temp.troca('private.atend_broadcast_people(uuid,text,uuid,uuid[])'::regprocedure, array[
  'and case p_audience',
  'and (case p_audience',
  'else false end',
  'else false end or (p_audience <> ''people'' and cp.status not in (''closed'',''transferred'',''inactive'') and p.id = any(p_people)))']);
select pg_temp.troca('private.atend_broadcast_check_audience(uuid,text,uuid,uuid[])'::regprocedure, array[
  'if p_audience = ''people'' then',
  'if p_audience = ''people'' or p_people is not null then']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud <> ''people'' then v_people := null; end if; ',
  '/* extras */ ']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud <> ''people'' then v_people := null; end if; ',
  '/* extras */ ']);
  $corpo$;

  select string_agg(md5(x), ',' order by x) into v_depois from private.atend_broadcast_people(v_ch, 'members', null, null::uuid[]) y, lateral (select y::text x) z;
  if v_antes is distinct from v_depois then raise exception 'T1: público sem extras mudou'; end if;
  if (select count(*) from private.atend_broadcast_people(v_ch, 'group', v_g, null::uuid[])) <> 1
     or (select count(*) from private.atend_broadcast_people(v_ch, 'group', v_g, array[v_extra])) <> 2
     or (select count(*) from private.atend_broadcast_people(v_ch, 'group', v_g, array[v_in])) <> 1 then raise exception 'T1: soma do grupo'; end if;
  v_res := v_res || 'T1 ';

  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb) ->> %L', v_ch,
    jsonb_build_object('titulo','TESTE','mensagem','Teste','publico','group','publicoRef',v_g,'pessoas',jsonb_build_array(v_extra),'quando',now() + interval '2 days'), 'id'));
  if v_r like 'X:%' then raise exception 'T2: %', v_r; end if; v_b := v_r::uuid;
  if not exists (select 1 from app.atend_broadcasts where id = v_b and audience = 'group' and audience_people = array[v_extra]) then raise exception 'T2: extras não gravados'; end if;
  v_res := v_res || 'T2 ';

  v_r := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
    jsonb_build_object('origem','church_event','id',v_ev,'texto','Teste','publico','group','publicoRef',v_g,'pessoas',jsonb_build_array(v_extra),'programar',true,'quando',now() + interval '2 days')));
  if v_r like 'X:%' then raise exception 'T3: %', v_r; end if;
  if not exists (select 1 from app.church_event_messages m join app.atend_broadcasts b on b.id = m.broadcast_id
                  where m.source_id = v_ev and m.audience_people = array[v_extra] and b.audience_people = array[v_extra]) then raise exception 'T3: extras não gravados'; end if;
  v_res := v_res || 'T3 ';

  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, %L, %L::uuid[]) ->> %L', v_ch, 'group', v_g, array[v_extra], 'pessoas'));
  if v_r <> '2' then raise exception 'T4 prévia: %', v_r; end if;
  v_res := v_res || 'T4 ';

  if v_fora is not null then
    v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, %L, %L::uuid[])::text', v_ch, 'group', v_g, array[v_fora]));
    if v_r not like 'X:%' then raise exception 'T5 outra igreja: %', v_r; end if;
  end if;
  v_res := v_res || 'T5 ';

  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, null, null)::text', v_ch, 'people'));
  if v_r not like 'X:%' then raise exception 'T6 pessoas vazio: %', v_r; end if;
  v_res := v_res || 'T6 ';

  raise exception 'TESTE PUBLICO_EXTRA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
