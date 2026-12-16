-- ATEND_FILA_1_aplicar: público "pessoas escolhidas" (comunicado e mensagem do culto/evento), cancelar comunicado com mensagens
-- esperando mesmo depois de "Enviado", app.atend_queue_cancel_all (Cancelar todos os envios na fila) e andamento do envio na lista.
-- Corpo idêntico ao do teste. Rode só depois do ATEND_FILA_1_teste_rollback passar.
begin;
do $a$
begin
  if to_regprocedure('app.atend_broadcast_cancel(uuid,uuid,text)') is null or to_regclass('app.church_event_messages') is null then raise exception 'ATEND_FILA_1: falta a ATEND_WA_4'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'audience_people') then raise exception 'ATEND_FILA_1 já está aplicado'; end if;
end $a$;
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

commit;

select (select count(*) from information_schema.columns where table_schema = 'app' and column_name = 'audience_people') as colunas_pessoas,
       to_regprocedure('app.atend_queue_cancel_all(uuid,text)') is not null as limpar_fila,
       position('aEnfileirar' in pg_get_functiondef('app.atend_broadcast_list(uuid)'::regprocedure)) > 0 as andamento_ok,
       position('audience_people' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) > 0 as evento_ok;
