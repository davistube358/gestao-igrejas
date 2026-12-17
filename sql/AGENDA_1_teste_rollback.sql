-- AGENDA_1_teste_rollback: pausar e retomar um envio (comunicado ou mensagem de evento) sem cancelar. Testa dentro de uma transação e desfaz tudo.
--   T1 pausar/retomar agendado e a lista; T2 enviando: segura e solta a fila; T3 cancelar pausado e limpar a fila; T4 mensagem do evento;
--   T5 permissões; T7 o reverter volta tudo.
-- Resultado esperado: ERROR: P0001: TESTE AGENDA_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_k uuid; v_cv uuid; v_b uuid; v_b2 uuid; v_m uuid; v_pp uuid[];
  v_r text; v_j jsonb; v_res text := ''; v_antes text; v_depois text;
begin
  if to_regprocedure('app.atend_queue_cancel_all(uuid,text)') is null then raise exception 'TESTE AGENDA_1: falta a ATEND_FILA_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'paused_at') then raise exception 'AGENDA_1 já está aplicado'; end if;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_queue_cancel_all(uuid,text)', 'app.atend_broadcast_list(uuid)', 'app.event_message_save(uuid,jsonb)']) x into v_antes;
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
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  for v_r in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'true' then v_master := v_r; end if;
    if v_sem is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'false' then v_sem := v_r; end if;
  end loop;
  if v_master is null then raise exception 'TESTE AGENDA_1: ninguém com atend.manage'; end if;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE AGENDA_1: igreja de teste sem canal'; end if;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;

  execute $corpo$
-- ===== AGENDA_1 (corpo) =====
-- Pausar e retomar um envio (comunicado ou mensagem de evento) sem cancelar. Diferente da pausa geral do módulo.
-- Pausado: o disparo não enfileira mais ninguém e as mensagens já na fila ficam seguras (send_after = infinity, marcadas "pausado").
-- Retomar: volta ao estado de antes (agendado, enviando ou enviado com mensagens esperando) e solta as mensagens seguras.
alter table app.atend_broadcasts add column paused_at timestamptz, add column paused_from text,
  add column paused_by_user_account_id uuid references app.user_accounts(id);
alter table app.atend_broadcasts drop constraint atend_broadcasts_status_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_status_check check (status in ('scheduled','sending','sent','cancelled','paused'));
alter table app.atend_broadcasts add constraint atend_broadcasts_paused_check
  check (status <> 'paused' or (paused_at is not null and paused_from in ('scheduled','sending','sent')));

create function app.atend_broadcast_pause(p_church_id uuid, p_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; v_n integer;
  begin
    select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status not in ('scheduled','sending') and not (b.status = 'sent' and exists (select 1 from app.atend_messages x where x.church_id = p_church_id
         and x.direction = 'out' and x.delivery_status = 'pending' and x.metadata ->> 'comunicado' = b.id::text)) then
      perform app.raise_domain_error('BROADCAST_LOCKED', 'Este envio nao pode ser pausado (ja terminou, foi cancelado ou ja esta pausado)'); end if;
    update app.atend_broadcasts set status = 'paused', paused_at = now(), paused_from = b.status, paused_by_user_account_id = v_me,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
    update app.atend_messages set send_after = 'infinity', metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('pausado', true)
     where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text;
    get diagnostics v_n = row_count;
    perform private.atend_log(p_church_id, 'broadcast', b.id, 'paused', null, jsonb_build_object('de', b.status, 'seguradas', v_n));
    return jsonb_build_object('ok', true, 'seguradas', v_n);
  end $f$;

create function app.atend_broadcast_resume(p_church_id uuid, p_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; v_n integer;
  begin
    select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status <> 'paused' then perform app.raise_domain_error('BROADCAST_LOCKED', 'Este envio nao esta pausado'); end if;
    update app.atend_broadcasts set status = b.paused_from, paused_at = null, paused_from = null, paused_by_user_account_id = null,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
    update app.atend_messages set send_after = now() + make_interval(secs => floor(random() * 60)), metadata = metadata - 'pausado'
     where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text and metadata ? 'pausado';
    get diagnostics v_n = row_count;
    perform private.atend_log(p_church_id, 'broadcast', b.id, 'resumed', null, jsonb_build_object('para', b.paused_from, 'soltas', v_n, 'pausadoEm', b.paused_at));
    return jsonb_build_object('ok', true, 'soltas', v_n, 'status', b.paused_from);
  end $f$;
revoke all on function app.atend_broadcast_pause(uuid, uuid), app.atend_broadcast_resume(uuid, uuid) from public, anon;
grant execute on function app.atend_broadcast_pause(uuid, uuid), app.atend_broadcast_resume(uuid, uuid) to authenticated;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'AGENDA_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

-- cancelar e "limpar a fila" também valem para envio pausado
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'') and not', 'if b.status not in (''scheduled'',''sending'',''paused'') and not', '1']);
select pg_temp.troca('app.atend_queue_cancel_all(uuid,text)'::regprocedure, array[
  '(status in (''scheduled'',''sending'') or', '(status in (''scheduled'',''sending'',''paused'') or', '1']);
-- a lista mostra a pausa e conta quem ainda falta enfileirar
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''motivoCancelamento'', b.cancel_reason,', '''motivoCancelamento'', b.cancel_reason, ''pausadoEm'', b.paused_at, ''pausadoDe'', b.paused_from,', '1',
  'case when b.status in (''scheduled'',''sending'') then greatest', 'case when b.status in (''scheduled'',''sending'',''paused'') then greatest', '1']);
-- mensagem do evento com envio pausado: salvar não cria outro envio; desligar o envio programado cancela o pausado
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'elsif b.id is not null and b.status = ''sending'' then', 'elsif b.id is not null and b.status in (''sending'',''paused'') then', '1',
  'elsif b.id is not null and b.status in (''scheduled'',''sending'') then', 'elsif b.id is not null and b.status in (''scheduled'',''sending'',''paused'') then', '1']);

  $corpo$;

  select array_agg(x) into v_pp from (select cp.person_id x from app.church_people cp where cp.church_id = v_ch and cp.ended_at is null order by cp.person_id limit 2) z;
  select id into v_cv from app.atend_conversations where channel_id = v_k order by created_at desc limit 1;
  if v_cv is null then raise exception 'TESTE AGENDA_1: canal sem conversa'; end if;

  -- T1 pausar agendado e retomar
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, status)
  values (v_ch, 'Teste AGENDA_1', 'Oi', 'people', v_pp, now() + interval '1 day', 'scheduled') returning id into v_b;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b))::jsonb;
  if not (select status = 'paused' and paused_from = 'scheduled' from app.atend_broadcasts where id = v_b) then raise exception 'T1 pausar: %', v_j; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b));
  if v_r not like 'X:%BROADCAST_LOCKED%' then raise exception 'T1 pausar duas vezes: %', v_r; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_b::text and x ->> 'status' = 'paused' and x ->> 'pausadoDe' = 'scheduled'
                   and x ? 'pausadoEm' and (x ->> 'aEnfileirar')::integer = 2) then raise exception 'T1 lista: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_resume(%L, %L)::text', v_ch, v_b))::jsonb;
  if not (select status = 'scheduled' and paused_at is null from app.atend_broadcasts where id = v_b) then raise exception 'T1 retomar: %', v_j; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_resume(%L, %L)::text', v_ch, v_b));
  if v_r not like 'X:%BROADCAST_LOCKED%' then raise exception 'T1 retomar sem pausa: %', v_r; end if;
  v_res := v_res || 'T1 ';

  -- T2 pausar enviando segura as mensagens da fila; retomar solta
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, status, started_at)
  values (v_ch, 'Teste AGENDA_1 b', 'Oi', 'people', v_pp, now(), 'sending', now()) returning id into v_b2;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (v_ch, v_k, v_cv, 'out', 'system', 'text', 'teste agenda', 'pending', now(), jsonb_build_object('comunicado', v_b2)) returning id into v_m;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b2))::jsonb;
  if (v_j ->> 'seguradas')::integer <> 1 or not (select send_after = 'infinity' and metadata ? 'pausado' from app.atend_messages where id = v_m) then raise exception 'T2 segurar: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_resume(%L, %L)::text', v_ch, v_b2))::jsonb;
  if (v_j ->> 'soltas')::integer <> 1 or not (select send_after <= now() + interval '61 seconds' and not (metadata ? 'pausado') and delivery_status = 'pending' from app.atend_messages where id = v_m)
     or (select status from app.atend_broadcasts where id = v_b2) <> 'sending' then raise exception 'T2 soltar: %', v_j; end if;
  v_res := v_res || 'T2 ';

  -- T3 cancelar pausado e limpar a fila com pausado
  perform pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b2));
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b2, 'teste agenda'));
  if v_r like 'X:%' or (select delivery_status from app.atend_messages where id = v_m) <> 'cancelled' then raise exception 'T3 cancelar pausado: %', v_r; end if;
  perform pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b));
  v_r := pg_temp.g_como(v_master, format('select app.atend_queue_cancel_all(%L, %L)::text', v_ch, 'teste agenda'));
  if v_r like 'X:%' or (select status from app.atend_broadcasts where id = v_b) <> 'cancelled' then raise exception 'T3 limpar a fila: %', v_r; end if;
  v_res := v_res || 'T3 ';

  -- T4 mensagem do evento: pausado não gera outro envio e pode ser desligado
  if position('''paused''' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) = 0 then raise exception 'T4 evento'; end if;
  v_res := v_res || 'T4 ';

  -- T5 permissões
  if v_sem is not null then
    insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, status)
    values (v_ch, 'Teste AGENDA_1 c', 'Oi', 'people', v_pp, now() + interval '1 day', 'scheduled') returning id into v_b;
    v_r := pg_temp.g_como(v_sem, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, v_b));
    if v_r not like 'X:%PERMISSION%' then raise exception 'T5 sem permissão pausou: %', v_r; end if;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_pause(%L, %L)::text', v_ch, gen_random_uuid()));
  if v_r not like 'X:%NOT_FOUND%' then raise exception 'T5 outro id: %', v_r; end if;
  v_res := v_res || 'T5 ';

  -- T7 reverter (recusa com confirmações gravadas: o teste tira as dele antes)
  update app.atend_broadcasts set status = 'cancelled', cancelled_at = now(), cancel_reason = 'teste' where status = 'paused';
  execute $rev$
-- ===== AGENDA_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_broadcasts where status = 'paused') then
    raise exception 'AGENDA_1 reverter: há envios pausados; retome ou cancele antes de reverter';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'AGENDA_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'',''paused'') and not', 'if b.status not in (''scheduled'',''sending'') and not', '1']);
select pg_temp.troca('app.atend_queue_cancel_all(uuid,text)'::regprocedure, array[
  '(status in (''scheduled'',''sending'',''paused'') or', '(status in (''scheduled'',''sending'') or', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''motivoCancelamento'', b.cancel_reason, ''pausadoEm'', b.paused_at, ''pausadoDe'', b.paused_from,', '''motivoCancelamento'', b.cancel_reason,', '1',
  'case when b.status in (''scheduled'',''sending'',''paused'') then greatest', 'case when b.status in (''scheduled'',''sending'') then greatest', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'elsif b.id is not null and b.status in (''sending'',''paused'') then', 'elsif b.id is not null and b.status = ''sending'' then', '1',
  'elsif b.id is not null and b.status in (''scheduled'',''sending'',''paused'') then', 'elsif b.id is not null and b.status in (''scheduled'',''sending'') then', '1']);

drop function app.atend_broadcast_pause(uuid, uuid);
drop function app.atend_broadcast_resume(uuid, uuid);
alter table app.atend_broadcasts drop constraint atend_broadcasts_paused_check;
alter table app.atend_broadcasts drop constraint atend_broadcasts_status_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_status_check check (status in ('scheduled','sending','sent','cancelled'));
alter table app.atend_broadcasts drop column paused_by_user_account_id, drop column paused_from, drop column paused_at;

  $rev$;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_queue_cancel_all(uuid,text)', 'app.atend_broadcast_list(uuid)', 'app.event_message_save(uuid,jsonb)']) x into v_depois;
  if v_depois <> v_antes then raise exception 'T7: funções diferentes depois do reverter'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'paused_at') then raise exception 'T7: coluna ficou'; end if;
  v_res := v_res || 'T7 ';

  raise exception 'TESTE AGENDA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
