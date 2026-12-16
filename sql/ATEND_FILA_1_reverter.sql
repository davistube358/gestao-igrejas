-- ATEND_FILA_1_reverter: volta as funções como eram e retira "pessoas escolhidas", o "limpar a fila" e o andamento. Conferido no T8 do teste.
-- Recusa se já houver comunicado ou mensagem de evento com pessoas escolhidas.
begin;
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

commit;
