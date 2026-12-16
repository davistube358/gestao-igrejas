-- ATEND_FILA_1_teste_rollback: público "pessoas escolhidas" (comunicado e mensagem do culto/evento), cancelar comunicado que já
-- enfileirou tudo mas tem mensagens esperando, "Cancelar todos os envios na fila" (com motivo, nada apagado) e andamento do envio
-- (pendentes / canceladas / ainda a enfileirar, para a barra de % concluído). Testa dentro de uma transação e desfaz tudo.
--   T1 comunicado para pessoas escolhidas (gravar, prévia, lista, andamento); T2 lista inválida/outra igreja; T3 público e disparo usam a lista;
--   T4 mensagem do evento com pessoas escolhidas; T5 cancelar "Enviado" com pendentes + andamento; T6 limpar a fila (equipe fica); T7 permissões;
--   T8 o reverter volta as funções como eram.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_FILA_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_k uuid; v_k2 uuid; v_cv uuid; v_ua uuid; v_b uuid; v_b2 uuid; v_ev uuid; v_hm uuid; v_fora uuid; v_pp uuid[];
  v_r text; v_j jsonb; v_res text := ''; v_antes text; v_depois text;
begin
  if to_regprocedure('app.atend_broadcast_cancel(uuid,uuid,text)') is null or to_regclass('app.church_event_messages') is null then raise exception 'TESTE ATEND_FILA_1: falta a ATEND_WA_4'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'audience_people') then raise exception 'ATEND_FILA_1 já está aplicado'; end if;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['private.atend_broadcast_run()', 'app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_broadcast_save(uuid,jsonb)', 'app.atend_broadcast_list(uuid)', 'app.event_message_save(uuid,jsonb)', 'app.event_message_recipients(uuid,text,uuid)', 'app.event_message_send_now(uuid,text,uuid)', 'private.evmsg_json(app.church_event_messages)', 'private.atend_broadcast_people(uuid,text,uuid)', 'private.atend_broadcast_check_audience(uuid,text,uuid)', 'app.atend_broadcast_preview(uuid,text,uuid)']) x into v_antes;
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
  if v_master is null then raise exception 'TESTE ATEND_FILA_1: ninguém com atend.manage'; end if;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE ATEND_FILA_1: igreja de teste sem canal'; end if;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;

  execute $corpo$
-- ===== ATEND_FILA_1 (corpo) =====
-- 1. Público "pessoas escolhidas" (lista de pessoas, 1 a 500) no comunicado e na mensagem do culto/evento.
alter table app.atend_broadcasts add column audience_people uuid[];
alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check check (audience in ('all','members','visitors','gc','ministry','people'));
alter table app.atend_broadcasts add constraint atend_broadcasts_people_check
  check ((audience = 'people') = (audience_people is not null and cardinality(audience_people) between 1 and 500));
alter table app.church_event_messages add column audience_people uuid[];
alter table app.church_event_messages drop constraint church_event_messages_audience_check;
alter table app.church_event_messages add constraint church_event_messages_audience_check check (audience in ('all','members','visitors','gc','ministry','people'));
alter table app.church_event_messages add constraint church_event_messages_people_check
  check ((audience = 'people') = (audience_people is not null and cardinality(audience_people) between 1 and 500));

-- lista de pessoas vinda da tela (jsonb) -> uuid[] sem repetição; o que não for uuid é ignorado
create function private.atend_people_arr(p jsonb) returns uuid[] language sql immutable set search_path to 'pg_catalog' as $f$
  select case when jsonb_typeof(p) = 'array' then
    nullif(array(select distinct x::uuid from jsonb_array_elements_text(p) x
                  where x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'), '{}'::uuid[]) end
$f$;
revoke all on function private.atend_people_arr(jsonb) from public, anon, authenticated;

create function private.atend_broadcast_check_audience(p_church_id uuid, p_audience text, p_ref uuid, p_people uuid[])
 returns void language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  begin
    if p_audience is null or p_audience not in ('all','members','visitors','gc','ministry','people') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Publico invalido'); end if;
    if p_audience = 'gc' and not exists (select 1 from app.growth_groups where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'GC nao encontrado'); end if;
    if p_audience = 'ministry' and not exists (select 1 from app.ministries where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Ministerio nao encontrado'); end if;
    if p_audience = 'people' then
      if p_people is null or cardinality(p_people) not between 1 and 500 then
        perform app.raise_domain_error('PEOPLE_INVALID', 'Escolha de 1 a 500 pessoas'); end if;
      if exists (select 1 from unnest(p_people) x where not exists (
                   select 1 from app.church_people cp where cp.person_id = x and cp.church_id = p_church_id and cp.ended_at is null)) then
        perform app.raise_domain_error('PEOPLE_INVALID', 'Pessoa fora desta igreja'); end if;
    end if;
  end $function$;
create or replace function private.atend_broadcast_check_audience(p_church_id uuid, p_audience text, p_ref uuid)
 returns void language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$ select private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref, null::uuid[]) $function$;

create function private.atend_broadcast_people(p_church_id uuid, p_audience text, p_ref uuid, p_people uuid[])
 returns setof uuid language sql stable security definer set search_path to 'pg_catalog', 'app'
as $function$
    select distinct p.id
      from app.people p
      join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id and cp.ended_at is null
     where p.status = 'active' and p.anonymized_at is null
       and case p_audience
             when 'all' then cp.status in ('visiting','active','integrated','member')
             when 'members' then cp.status in ('active','integrated','member')
             when 'visitors' then cp.status = 'visiting'
             when 'gc' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                where m.person_id = p.id and m.growth_group_id = p_ref and g.church_id = p_church_id and m.status = 'active' and m.ended_at is null)
             when 'ministry' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.ministry_memberships mm
                where mm.person_id = p.id and mm.ministry_id = p_ref and mm.church_id = p_church_id and mm.status = 'active' and mm.ended_at is null)
             when 'people' then cp.status not in ('closed','transferred','inactive') and p.id = any(p_people)
             else false end
  $function$;
create or replace function private.atend_broadcast_people(p_church_id uuid, p_audience text, p_ref uuid)
 returns setof uuid language sql stable security definer set search_path to 'pg_catalog', 'app'
as $function$ select private.atend_broadcast_people(p_church_id, p_audience, p_ref, null::uuid[]) $function$;
revoke all on function private.atend_broadcast_check_audience(uuid, text, uuid, uuid[]) from public, anon, authenticated;
revoke all on function private.atend_broadcast_people(uuid, text, uuid, uuid[]) from public, anon, authenticated;

create function app.atend_broadcast_preview(p_church_id uuid, p_audience text, p_ref uuid, p_people uuid[])
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_lim integer; j jsonb;
  begin
    perform private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref, p_people);
    select daily_auto_limit into v_lim from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    with g as (select x.pid, f.digits, f.allowed from private.atend_broadcast_people(p_church_id, p_audience, p_ref, p_people) x(pid) left join lateral private.atend_person_phone(x.pid) f on true),
         r as (select g.*, exists (select 1 from app.atend_contacts ct where ct.church_id = p_church_id and ct.opted_out_at is not null
                                     and g.digits is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(g.digits)) recusou from g)
    select jsonb_build_object('pessoas', count(*), 'semTelefone', count(*) filter (where digits is null),
             'semPermissao', count(*) filter (where digits is not null and not allowed),
             'recusaram', count(*) filter (where digits is not null and allowed and recusou),
             'alcancaveis', count(*) filter (where digits is not null and allowed and not recusou))
      into j from r;
    return j || jsonb_build_object('limiteDiario', v_lim,
      'dias', case when coalesce(v_lim, 0) > 0 then ceil(((j ->> 'alcancaveis')::numeric) / v_lim) else null end);
  end $function$;
create or replace function app.atend_broadcast_preview(p_church_id uuid, p_audience text, p_ref uuid)
 returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$ select app.atend_broadcast_preview(p_church_id, p_audience, p_ref, null::uuid[]) $function$;
revoke all on function app.atend_broadcast_preview(uuid, text, uuid, uuid[]) from public, anon;
grant execute on function app.atend_broadcast_preview(uuid, text, uuid, uuid[]) to authenticated;

-- 2. Funções que já existem: trocas pontuais (cada trecho tem de aparecer o número de vezes esperado, senão para tudo)
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'ATEND_FILA_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_run()'::regprocedure, array[
  'private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref)', 'private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people)', '2']);

-- cancelar também o comunicado que já enfileirou tudo ("Enviado") mas ainda tem mensagens esperando
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'') then',
  'if b.status not in (''scheduled'',''sending'') and not (b.status = ''sent'' and exists (select 1 from app.atend_messages x where x.church_id = p_church_id and x.direction = ''out'' and x.delivery_status = ''pending'' and x.metadata ->> ''comunicado'' = b.id::text)) then', '1']);

select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz;', 'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz; v_people uuid[] := private.atend_people_arr(p -> ''pessoas'');', '1',
  'perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);', 'if v_aud <> ''people'' then v_people := null; end if; perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);', '1',
  'audience, audience_ref, scheduled_at, created_by_user_account_id', 'audience, audience_ref, audience_people, scheduled_at, created_by_user_account_id', '1',
  'v_aud, v_ref, v_when, v_me, v_me)', 'v_aud, v_ref, v_people, v_when, v_me, v_me)', '1',
  'audience_ref = v_ref,', 'audience_ref = v_ref, audience_people = v_people,', '1',
  'jsonb_build_object(''publico'', b.audience, ''quando'', b.scheduled_at)', 'jsonb_build_object(''publico'', b.audience, ''quando'', b.scheduled_at, ''pessoas'', cardinality(b.audience_people))', '1']);

select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''publicoNome'', case b.audience when ''gc''',
  '''pessoas'', (select jsonb_agg(jsonb_build_object(''id'', pp.id, ''nome'', pp.full_name) order by pp.full_name) from app.people pp where pp.id = any(b.audience_people)), ''publicoNome'', case b.audience when ''people'' then cardinality(b.audience_people) || case when cardinality(b.audience_people) = 1 then '' pessoa escolhida'' else '' pessoas escolhidas'' end when ''gc''', '1']);

-- andamento do envio: o que já saiu, o que espera na fila e o que ainda não entrou (para a barra de % concluído)
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''enfileiradas'', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = ''enfileirada''),',
  '''pendentes'', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = ''pending''), ''canceladas'', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = ''cancelled''), ''aEnfileirar'', case when b.status in (''scheduled'',''sending'') then greatest(0, (select count(*) from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people)) - (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id)) else 0 end, ''enfileiradas'', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = ''enfileirada''),', '1']);

select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz;', 'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz; v_people uuid[] := private.atend_people_arr(p -> ''pessoas'');', '1',
  'perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);', 'if v_aud <> ''people'' then v_people := null; end if; perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);', '1',
  'body, image_path, audience, audience_ref,', 'body, image_path, audience, audience_ref, audience_people,', '1',
  'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_me, v_me)', 'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, v_me, v_me)', '1',
  'image_path = v_img, audience = v_aud, audience_ref = v_ref,', 'image_path = v_img, audience = v_aud, audience_ref = v_ref, audience_people = v_people,', '2',
  'audience, audience_ref, scheduled_at, source_type', 'audience, audience_ref, audience_people, scheduled_at, source_type', '1',
  'v_aud, v_ref, v_when, v_type, v_src, v_img, v_me, v_me)', 'v_aud, v_ref, v_people, v_when, v_type, v_src, v_img, v_me, v_me)', '1']);

select pg_temp.troca('app.event_message_recipients(uuid,text,uuid)'::regprocedure, array[
  'private.atend_broadcast_people(p_church_id, m.audience, m.audience_ref)', 'private.atend_broadcast_people(p_church_id, m.audience, m.audience_ref, m.audience_people)', '1']);

select pg_temp.troca('app.event_message_send_now(uuid,text,uuid)'::regprocedure, array[
  '''publico'', m.audience, ''publicoRef'', m.audience_ref,', '''publico'', m.audience, ''publicoRef'', m.audience_ref, ''pessoas'', to_jsonb(m.audience_people),', '1']);

select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  '''publico'', m.audience, ''publicoRef'', m.audience_ref,',
  '''publico'', m.audience, ''publicoRef'', m.audience_ref, ''pessoas'', (select jsonb_agg(jsonb_build_object(''id'', pp.id, ''nome'', pp.full_name) order by pp.full_name) from app.people pp where pp.id = any(m.audience_people)),', '1',
  'case m.audience when ''gc''', 'case m.audience when ''people'' then cardinality(m.audience_people) || case when cardinality(m.audience_people) = 1 then '' pessoa escolhida'' else '' pessoas escolhidas'' end when ''gc''', '1']);

-- 3. Cancelar todos os envios na fila: mensagens automáticas e de comunicados que ainda não saíram + comunicados agendados/enviando.
--    Nada é apagado: fica "cancelada" com o motivo. As respostas da equipe (author human) não entram.
create function app.atend_queue_cancel_all(p_church_id uuid, p_reason text)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_r text := left(btrim(coalesce(p_reason, '')), 300); v_msgs integer; v_bcs integer;
  begin
    if length(v_r) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    with b as (
      update app.atend_broadcasts set status = 'cancelled', cancelled_at = now(), cancel_reason = v_r, cancelled_by_user_account_id = v_me,
             updated_at = now(), updated_by_user_account_id = v_me
       where church_id = p_church_id and (status in ('scheduled','sending') or (status = 'sent' and exists (
               select 1 from app.atend_messages x where x.church_id = p_church_id and x.direction = 'out' and x.delivery_status = 'pending'
                  and x.metadata ->> 'comunicado' = atend_broadcasts.id::text)))
      returning id)
    select count(*) into v_bcs from b;
    update app.atend_messages set delivery_status = 'cancelled', error = left('fila limpa: ' || v_r, 300)
     where church_id = p_church_id and direction = 'out' and author = 'system' and delivery_status = 'pending';
    get diagnostics v_msgs = row_count;
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'queue_cleared', v_r, jsonb_build_object('mensagens', v_msgs, 'comunicados', v_bcs));
    return jsonb_build_object('ok', true, 'mensagens', v_msgs, 'comunicados', v_bcs);
  end $function$;
revoke all on function app.atend_queue_cancel_all(uuid, text) from public, anon;
grant execute on function app.atend_queue_cancel_all(uuid, text) to authenticated;

  $corpo$;

  select ua.id into v_ua from app.user_accounts ua where ua.auth_user_id::text = v_master;
  select array_agg(x) into v_pp from (select cp.person_id x from app.church_people cp join app.people p on p.id = cp.person_id
     cross join lateral private.atend_person_phone(cp.person_id) f
     where cp.church_id = v_ch and cp.ended_at is null and cp.status in ('active','integrated','member') and p.status = 'active' and p.anonymized_at is null
       and f.digits is not null and f.allowed
       and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(f.digits))
     order by cp.person_id limit 2) z;
  select cp.person_id into v_fora from app.church_people cp where cp.church_id <> v_ch and cp.ended_at is null
     and not exists (select 1 from app.church_people c2 where c2.person_id = cp.person_id and c2.church_id = v_ch) limit 1;
  if cardinality(v_pp) < 2 then raise exception 'TESTE ATEND_FILA_1: faltam pessoas na igreja de teste'; end if;

  -- T1 comunicado para pessoas escolhidas: grava, prévia conta só elas, lista mostra os nomes
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('titulo', 'Teste FILA_1', 'mensagem', 'Oi {nome}', 'publico', 'people',
             'pessoas', jsonb_build_array(v_pp[1], v_pp[2], v_pp[1], 'lixo'), 'quando', now() + interval '1 day')))::jsonb;
  v_b := (v_j ->> 'id')::uuid;
  if v_b is null or (select cardinality(audience_people) from app.atend_broadcasts where id = v_b) <> 2 then raise exception 'T1 gravar: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, null, %L::uuid[])::text', v_ch, 'people', v_pp))::jsonb;
  if (v_j ->> 'pessoas')::integer <> 2 then raise exception 'T1 prévia: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_b::text and jsonb_array_length(x -> 'pessoas') = 2
                   and x ->> 'publicoNome' = '2 pessoas escolhidas' and (x ->> 'aEnfileirar')::integer = 2 and (x ->> 'pendentes')::integer = 0) then raise exception 'T1 lista: %', v_j; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, null)::text', v_ch, 'members'));
  if v_r like 'X:%' then raise exception 'T1 prévia antiga: %', v_r; end if;
  v_res := v_res || 'T1 ';

  -- T2 lista inválida: vazia, pessoa de outra igreja; o público de antes continua valendo sem lista
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('titulo', 'x', 'mensagem', 'x', 'publico', 'people', 'pessoas', '[]'::jsonb, 'quando', now() + interval '1 day')));
  if v_r not like 'X:%PEOPLE_INVALID%' then raise exception 'T2 vazia: %', v_r; end if;
  if v_fora is not null then
    v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
             jsonb_build_object('titulo', 'x', 'mensagem', 'x', 'publico', 'people', 'pessoas', jsonb_build_array(v_fora), 'quando', now() + interval '1 day')));
    if v_r not like 'X:%PEOPLE_INVALID%' then raise exception 'T2 outra igreja: %', v_r; end if;
  end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('titulo', 'x', 'mensagem', 'x', 'publico', 'members', 'pessoas', jsonb_build_array(v_pp[1]), 'quando', now() + interval '1 day')))::jsonb;
  if (select audience_people from app.atend_broadcasts where id = (v_j ->> 'id')::uuid) is not null then raise exception 'T2 membros com lista'; end if;
  v_res := v_res || 'T2 ';

  -- T3 o envio pega só as pessoas escolhidas
  -- (o disparo real respeita a janela de horário; aqui conferimos o público e que o disparo usa a lista)
  if (select count(*) from private.atend_broadcast_people(v_ch, 'people', null, v_pp)) <> 2
     or exists (select 1 from private.atend_broadcast_people(v_ch, 'people', null, v_pp) x where not (x = any(v_pp)))
     or position('b.audience_people' in pg_get_functiondef('private.atend_broadcast_run()'::regprocedure)) = 0 then
    raise exception 'T3 destinatários';
  end if;
  v_res := v_res || 'T3 ';

  -- T4 mensagem do evento com pessoas escolhidas
  select id into v_ev from app.church_events where church_id = v_ch and parent_event_id is null order by starts_at desc limit 1;
  if v_ev is not null then
    v_j := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
             jsonb_build_object('origem', 'church_event', 'id', v_ev, 'texto', 'Teste FILA_1 evento', 'publico', 'people', 'pessoas', jsonb_build_array(v_pp[2]))))::jsonb;
    if v_j ->> 'mensagem' is null or v_j -> 'mensagem' ->> 'publico' <> 'people' or jsonb_array_length(v_j -> 'mensagem' -> 'pessoas') <> 1 then raise exception 'T4 salvar: %', v_j; end if;
    v_j := pg_temp.g_como(v_master, format('select app.event_message_recipients(%L, %L, %L)::text', v_ch, 'church_event', v_ev))::jsonb;
    if (v_j ->> 'pessoasNoPublico')::integer <> 1 then raise exception 'T4 destinatários: %', v_j; end if;
    v_j := pg_temp.g_como(v_master, format('select app.event_message_save(%L, %L::jsonb)::text', v_ch,
             jsonb_build_object('origem', 'church_event', 'id', v_ev, 'texto', 'Teste FILA_1 evento', 'publico', 'people', 'pessoas', jsonb_build_array(v_pp[2]),
                                'programar', true, 'quando', now() + interval '2 days')))::jsonb;
    if (select cardinality(b.audience_people) from app.atend_broadcasts b join app.church_event_messages m on m.broadcast_id = b.id
         where m.source_id = v_ev and m.source_type = 'church_event') <> 1 then raise exception 'T4 programar: %', v_j; end if;
  end if;
  v_res := v_res || 'T4 ';

  -- T5 cancelar comunicado "Enviado" que ainda tem mensagens esperando
  update app.atend_broadcasts set status = 'sent', started_at = now(), finished_at = now() where id = v_b;
  select c.id, c.channel_id into v_cv, v_k2 from app.atend_conversations c where c.church_id = v_ch order by c.created_at desc limit 1;
  if v_cv is null then raise exception 'TESTE ATEND_FILA_1: sem conversa para testar'; end if;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (v_ch, v_k2, v_cv, 'out', 'system', 'text', 'comunicado teste', 'pending', now(), jsonb_build_object('comunicado', v_b));
  if not exists (select 1 from app.atend_messages where metadata ->> 'comunicado' = v_b::text and delivery_status = 'pending') then
    raise exception 'T5: sem mensagem pendente para testar'; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b, 'teste cancelar enviado'))::jsonb;
  if v_j is null or exists (select 1 from app.atend_messages where metadata ->> 'comunicado' = v_b::text and delivery_status = 'pending') then
    raise exception 'T5: %', v_j; end if;
  -- andamento: depois de mandar 1 mensagem do comunicado para a fila, a lista mostra 1 esperando
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (v_ch, v_k2, v_cv, 'out', 'system', 'text', 'comunicado teste 2', 'pending', now(), jsonb_build_object('comunicado', v_b)) returning id into v_hm;
  insert into app.atend_broadcast_recipients (broadcast_id, church_id, person_id, result, message_id) values (v_b, v_ch, v_pp[1], 'enfileirada', v_hm);
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_b::text and (x ->> 'pendentes')::integer = 1 and (x ->> 'aEnfileirar')::integer = 0) then
    raise exception 'T5 andamento: %', (select x from jsonb_array_elements(v_j) x where x ->> 'id' = v_b::text); end if;
  v_res := v_res || 'T5 ';

  -- T6 cancelar todos os envios na fila: automáticas e comunicados saem; resposta da equipe fica
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch,
           jsonb_build_object('titulo', 'Teste FILA_1 b', 'mensagem', 'x', 'publico', 'members', 'quando', now() + interval '1 day')))::jsonb;
  v_b2 := (v_j ->> 'id')::uuid;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after)
  values (v_ch, v_k2, v_cv, 'out', 'system', 'text', 'auto teste', 'pending', now());
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, author_user_account_id, msg_type, body, delivery_status, send_after)
  values (v_ch, v_k2, v_cv, 'out', 'human', v_ua, 'text', 'equipe teste', 'pending', now()) returning id into v_hm;
  v_r := pg_temp.g_como(v_master, format('select app.atend_queue_cancel_all(%L, %L)::text', v_ch, 'x'));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T6 motivo: %', v_r; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_queue_cancel_all(%L, %L)::text', v_ch, 'teste limpar fila'))::jsonb;
  if (v_j ->> 'mensagens')::integer < 1 or (v_j ->> 'comunicados')::integer < 1
     or exists (select 1 from app.atend_messages where church_id = v_ch and author = 'system' and delivery_status = 'pending')
     or (select status from app.atend_broadcasts where id = v_b2) <> 'cancelled'
     or (select delivery_status from app.atend_messages where id = v_hm) <> 'pending' then
    raise exception 'T6: %', v_j;
  end if;
  v_res := v_res || 'T6 ';

  -- T7 sem permissão
  if v_sem is not null then
    v_r := pg_temp.g_como(v_sem, format('select app.atend_queue_cancel_all(%L, %L)::text', v_ch, 'tentativa'));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T7: %', v_r; end if;
  end if;
  if has_function_privilege('anon', 'app.atend_queue_cancel_all(uuid,text)', 'execute')
     or has_function_privilege('authenticated', 'private.atend_broadcast_people(uuid,text,uuid,uuid[])', 'execute')
     or not has_function_privilege('authenticated', 'app.atend_broadcast_preview(uuid,text,uuid,uuid[])', 'execute') then
    raise exception 'T7: privilégios'; end if;
  v_res := v_res || 'T7 ';

  -- T8 reverter (o reverter recusa se houver "pessoas escolhidas": troca as do teste antes)
  update app.church_event_messages set audience = 'members', audience_people = null where audience = 'people';
  update app.atend_broadcasts set audience = 'members', audience_people = null where audience = 'people';
  execute $rev$
-- ===== ATEND_FILA_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_broadcasts where audience = 'people') or exists (select 1 from app.church_event_messages where audience = 'people') then
    raise exception 'ATEND_FILA_1 reverter: há comunicados ou mensagens de evento com "pessoas escolhidas"; troque o público deles antes de reverter';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'ATEND_FILA_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_run()'::regprocedure, array[
  'private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people)', 'private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref)', '2']);
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'') and not (b.status = ''sent'' and exists (select 1 from app.atend_messages x where x.church_id = p_church_id and x.direction = ''out'' and x.delivery_status = ''pending'' and x.metadata ->> ''comunicado'' = b.id::text)) then',
  'if b.status not in (''scheduled'',''sending'') then', '1']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz; v_people uuid[] := private.atend_people_arr(p -> ''pessoas'');', 'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz;', '1',
  'if v_aud <> ''people'' then v_people := null; end if; perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);', 'perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);', '1',
  'audience, audience_ref, audience_people, scheduled_at, created_by_user_account_id', 'audience, audience_ref, scheduled_at, created_by_user_account_id', '1',
  'v_aud, v_ref, v_people, v_when, v_me, v_me)', 'v_aud, v_ref, v_when, v_me, v_me)', '1',
  'audience_ref = v_ref, audience_people = v_people,', 'audience_ref = v_ref,', '1',
  'jsonb_build_object(''publico'', b.audience, ''quando'', b.scheduled_at, ''pessoas'', cardinality(b.audience_people))', 'jsonb_build_object(''publico'', b.audience, ''quando'', b.scheduled_at)', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''pessoas'', (select jsonb_agg(jsonb_build_object(''id'', pp.id, ''nome'', pp.full_name) order by pp.full_name) from app.people pp where pp.id = any(b.audience_people)), ''publicoNome'', case b.audience when ''people'' then cardinality(b.audience_people) || case when cardinality(b.audience_people) = 1 then '' pessoa escolhida'' else '' pessoas escolhidas'' end when ''gc''',
  '''publicoNome'', case b.audience when ''gc''', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''pendentes'', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = ''pending''), ''canceladas'', (select count(*) from app.atend_broadcast_recipients r join app.atend_messages m on m.id = r.message_id where r.broadcast_id = b.id and m.delivery_status = ''cancelled''), ''aEnfileirar'', case when b.status in (''scheduled'',''sending'') then greatest(0, (select count(*) from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people)) - (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id)) else 0 end, ''enfileiradas'', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = ''enfileirada''),',
  '''enfileiradas'', (select count(*) from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.result = ''enfileirada''),', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz; v_people uuid[] := private.atend_people_arr(p -> ''pessoas'');', 'v_when timestamptz := nullif(p ->> ''quando'', '''')::timestamptz;', '1',
  'if v_aud <> ''people'' then v_people := null; end if; perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);', 'perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref);', '1',
  'body, image_path, audience, audience_ref, audience_people,', 'body, image_path, audience, audience_ref,', '1',
  'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, v_me, v_me)', 'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_me, v_me)', '1',
  'image_path = v_img, audience = v_aud, audience_ref = v_ref, audience_people = v_people,', 'image_path = v_img, audience = v_aud, audience_ref = v_ref,', '2',
  'audience, audience_ref, audience_people, scheduled_at, source_type', 'audience, audience_ref, scheduled_at, source_type', '1',
  'v_aud, v_ref, v_people, v_when, v_type, v_src, v_img, v_me, v_me)', 'v_aud, v_ref, v_when, v_type, v_src, v_img, v_me, v_me)', '1']);
select pg_temp.troca('app.event_message_recipients(uuid,text,uuid)'::regprocedure, array[
  'private.atend_broadcast_people(p_church_id, m.audience, m.audience_ref, m.audience_people)', 'private.atend_broadcast_people(p_church_id, m.audience, m.audience_ref)', '1']);
select pg_temp.troca('app.event_message_send_now(uuid,text,uuid)'::regprocedure, array[
  '''publico'', m.audience, ''publicoRef'', m.audience_ref, ''pessoas'', to_jsonb(m.audience_people),', '''publico'', m.audience, ''publicoRef'', m.audience_ref,', '1']);
select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  '''publico'', m.audience, ''publicoRef'', m.audience_ref, ''pessoas'', (select jsonb_agg(jsonb_build_object(''id'', pp.id, ''nome'', pp.full_name) order by pp.full_name) from app.people pp where pp.id = any(m.audience_people)),',
  '''publico'', m.audience, ''publicoRef'', m.audience_ref,', '1',
  'case m.audience when ''people'' then cardinality(m.audience_people) || case when cardinality(m.audience_people) = 1 then '' pessoa escolhida'' else '' pessoas escolhidas'' end when ''gc''', 'case m.audience when ''gc''', '1']);

drop function app.atend_queue_cancel_all(uuid, text);
drop function app.atend_broadcast_preview(uuid, text, uuid, uuid[]);

create or replace function app.atend_broadcast_preview(p_church_id uuid, p_audience text, p_ref uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_lim integer; j jsonb;
  begin
    perform private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref);
    select daily_auto_limit into v_lim from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    with g as (select x.pid, f.digits, f.allowed from private.atend_broadcast_people(p_church_id, p_audience, p_ref) x(pid) left join lateral private.atend_person_phone(x.pid) f on true),
         r as (select g.*, exists (select 1 from app.atend_contacts ct where ct.church_id = p_church_id and ct.opted_out_at is not null
                                     and g.digits is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(g.digits)) recusou from g)
    select jsonb_build_object('pessoas', count(*), 'semTelefone', count(*) filter (where digits is null),
             'semPermissao', count(*) filter (where digits is not null and not allowed),
             'recusaram', count(*) filter (where digits is not null and allowed and recusou),
             'alcancaveis', count(*) filter (where digits is not null and allowed and not recusou))
      into j from r;
    return j || jsonb_build_object('limiteDiario', v_lim,
      'dias', case when coalesce(v_lim, 0) > 0 then ceil(((j ->> 'alcancaveis')::numeric) / v_lim) else null end);
  end $function$;

create or replace function private.atend_broadcast_people(p_church_id uuid, p_audience text, p_ref uuid)
 returns setof uuid language sql stable security definer set search_path to 'pg_catalog', 'app'
as $function$
    select distinct p.id
      from app.people p
      join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id and cp.ended_at is null
     where p.status = 'active' and p.anonymized_at is null
       and case p_audience
             when 'all' then cp.status in ('visiting','active','integrated','member')
             when 'members' then cp.status in ('active','integrated','member')
             when 'visitors' then cp.status = 'visiting'
             when 'gc' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                where m.person_id = p.id and m.growth_group_id = p_ref and g.church_id = p_church_id and m.status = 'active' and m.ended_at is null)
             when 'ministry' then cp.status not in ('closed','transferred','inactive') and exists (
               select 1 from app.ministry_memberships mm
                where mm.person_id = p.id and mm.ministry_id = p_ref and mm.church_id = p_church_id and mm.status = 'active' and mm.ended_at is null)
             else false end
  $function$;
drop function private.atend_broadcast_people(uuid, text, uuid, uuid[]);

create or replace function private.atend_broadcast_check_audience(p_church_id uuid, p_audience text, p_ref uuid)
 returns void language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  begin
    if p_audience is null or p_audience not in ('all','members','visitors','gc','ministry') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Publico invalido'); end if;
    if p_audience = 'gc' and not exists (select 1 from app.growth_groups where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'GC nao encontrado'); end if;
    if p_audience = 'ministry' and not exists (select 1 from app.ministries where id = p_ref and church_id = p_church_id and status = 'active') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Ministerio nao encontrado'); end if;
  end $function$;
drop function private.atend_broadcast_check_audience(uuid, text, uuid, uuid[]);
drop function private.atend_people_arr(jsonb);

alter table app.church_event_messages drop constraint church_event_messages_people_check;
alter table app.church_event_messages drop constraint church_event_messages_audience_check;
alter table app.church_event_messages add constraint church_event_messages_audience_check check (audience in ('all','members','visitors','gc','ministry'));
alter table app.church_event_messages drop column audience_people;
alter table app.atend_broadcasts drop constraint atend_broadcasts_people_check;
alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check check (audience in ('all','members','visitors','gc','ministry'));
alter table app.atend_broadcasts drop column audience_people;

  $rev$;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['private.atend_broadcast_run()', 'app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_broadcast_save(uuid,jsonb)', 'app.atend_broadcast_list(uuid)', 'app.event_message_save(uuid,jsonb)', 'app.event_message_recipients(uuid,text,uuid)', 'app.event_message_send_now(uuid,text,uuid)', 'private.evmsg_json(app.church_event_messages)', 'private.atend_broadcast_people(uuid,text,uuid)', 'private.atend_broadcast_check_audience(uuid,text,uuid)', 'app.atend_broadcast_preview(uuid,text,uuid)']) x into v_depois;
  if v_depois <> v_antes then raise exception 'T8: funções diferentes depois do reverter'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'audience_people') then raise exception 'T8: coluna ficou'; end if;
  v_res := v_res || 'T8 ';

  raise exception 'TESTE ATEND_FILA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
