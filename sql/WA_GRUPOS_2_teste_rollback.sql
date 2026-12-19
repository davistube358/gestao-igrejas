-- WA_GRUPOS_2 (teste): aplica tudo e testa na mesma transação; a exceção final desfaz tudo.
-- WA_GRUPOS_2: comunicado para grupos do WhatsApp (só envio), com fila própria. O envio 1:1, a IA e as automações não mudam.
create table private.wa_grupos2_backup (fn text primary key, def text not null);

-- troca um trecho único dentro de uma função existente, guardando a definição original para o reverter
create function pg_temp.troca(p_fn text, p_args int, p_de text, p_para text) returns void language plpgsql as $f$
declare v_oid oid; v_def text; v_n int;
begin
  select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('app','private') and p.proname = p_fn and p.pronargs = p_args;
  insert into private.wa_grupos2_backup values (p_fn, pg_get_functiondef(v_oid)) on conflict do nothing;
  v_def := replace(pg_get_functiondef(v_oid), E'\r', '');
  v_n := (length(v_def) - length(replace(v_def, p_de, ''))) / length(p_de);
  if v_n <> 1 then raise exception 'WA_GRUPOS_2: trecho em % apareceu % vez(es): %', p_fn, v_n, p_de; end if;
  execute replace(v_def, p_de, p_para);
end $f$;

alter table app.atend_broadcasts add column wa_group_ids uuid[];
alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check
  check (audience in ('all','members','visitors','gc','ministry','people','group','wa_group'));
alter table app.atend_broadcasts add constraint atend_broadcasts_wa_group_chk check (
  (audience = 'wa_group') = (wa_group_ids is not null)
  and (wa_group_ids is null or (cardinality(wa_group_ids) between 1 and 20 and channels = array['whatsapp'])));

create table app.atend_wa_group_sends (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  broadcast_id uuid not null references app.atend_broadcasts(id),
  wa_group_id uuid not null references app.atend_wa_groups(id),
  channel_id uuid not null references app.atend_channels(id),
  body text not null,
  media_ref text,
  status text not null default 'pending' check (status in ('pending','sending','sent','failed','cancelled')),
  send_after timestamptz not null default now(),
  attempts integer not null default 0,
  claimed_at timestamptz,
  sent_at timestamptz,
  external_id text,
  error text,
  created_at timestamptz not null default now(),
  unique (broadcast_id, wa_group_id)
);
create index atend_wa_group_sends_fila on app.atend_wa_group_sends (channel_id, send_after) where status = 'pending';
create index atend_wa_group_sends_dia on app.atend_wa_group_sends (church_id, created_at);
create index atend_wa_group_sends_grupo on app.atend_wa_group_sends (wa_group_id);
alter table app.atend_wa_group_sends enable row level security;
revoke all on app.atend_wa_group_sends from public, anon, authenticated;

create function private.atend_wa_group_arr(p_church_id uuid, p jsonb, p_msg text, p_canais text[]) returns uuid[]
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v uuid[];
begin
  select array_agg(distinct x::uuid) into v from jsonb_array_elements_text(coalesce(p -> 'gruposWa', '[]'::jsonb)) x;
  if v is null or cardinality(v) not between 1 and 20 then perform app.raise_domain_error('WA_GROUP_INVALID', 'Escolha de 1 a 20 grupos'); end if;
  if (select count(*) from app.atend_wa_groups g where g.id = any(v) and g.church_id = p_church_id and g.status = 'active') <> cardinality(v) then
    perform app.raise_domain_error('WA_GROUP_INVALID', 'Grupo nao liberado nesta igreja'); end if;
  if p_canais <> array['whatsapp'] then perform app.raise_domain_error('WA_GROUP_INVALID', 'Grupo do WhatsApp so aceita o canal WhatsApp'); end if;
  if p_msg ilike '%{nome}%' then perform app.raise_domain_error('WA_GROUP_INVALID', 'Mensagem para grupo nao aceita {nome}'); end if;
  return v;
end $f$;

create function private.atend_wa_group_used(p_channel_id uuid) returns bigint
language sql stable security definer set search_path = pg_catalog, app as $f$
  select count(*) from app.atend_wa_group_sends where channel_id = p_channel_id and status <> 'cancelled' and created_at > now() - interval '24 hours'
$f$;

create function private.atend_broadcast_enqueue_wa(p_b app.atend_broadcasts, p_k app.atend_channels, p_cap integer) returns integer
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare g app.atend_wa_groups; v_ok boolean; v_n integer := 0;
begin
  for g in select w.* from app.atend_wa_groups w where w.id = any(p_b.wa_group_ids) and w.church_id = p_b.church_id
            and not exists (select 1 from app.atend_wa_group_sends s where s.broadcast_id = p_b.id and s.wa_group_id = w.id)
            order by w.name limit p_cap loop
    v_ok := g.status = 'active' and g.channel_id = p_k.id;
    insert into app.atend_wa_group_sends (church_id, broadcast_id, wa_group_id, channel_id, body, media_ref, status, error, send_after)
    values (p_b.church_id, p_b.id, g.id, p_k.id, p_b.body,
            case when p_b.media_path is not null then 'sto:2gather-comunicados/' || p_b.media_path end,
            case when v_ok then 'pending' else 'cancelled' end,
            case when not v_ok then 'grupo inativo ou de outro numero' end,
            now() + make_interval(secs => floor(random() * 60)));
    if v_ok then v_n := v_n + 1; end if;
  end loop;
  if (select count(*) from app.atend_wa_group_sends where broadcast_id = p_b.id) >= cardinality(p_b.wa_group_ids) then
    update app.atend_broadcasts set status = 'sent', finished_at = now(), updated_at = now() where id = p_b.id;
    perform private.atend_log(p_b.church_id, 'broadcast', p_b.id, 'finished', null, jsonb_build_object('grupos', v_n));
  end if;
  return v_n;
end $f$;

create function private.atend_wa_group_pending(p_broadcast_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (select 1 from app.atend_wa_group_sends where broadcast_id = p_broadcast_id and status = 'pending')
$f$;

-- cancelar, pausar e retomar o que ainda não saiu para os grupos
create function private.atend_wa_group_set(p_broadcast_id uuid, p_acao text) returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_n integer;
begin
  update app.atend_wa_group_sends set
    status = case when p_acao = 'cancel' then 'cancelled' else status end,
    error = case when p_acao = 'cancel' then 'comunicado cancelado' else error end,
    send_after = case p_acao when 'pause' then 'infinity'::timestamptz when 'resume' then now() + make_interval(secs => floor(random() * 60)) else send_after end
  where broadcast_id = p_broadcast_id and status = 'pending';
  get diagnostics v_n = row_count;
  return v_n;
end $f$;

create function private.atend_wa_group_counts(p_b app.atend_broadcasts) returns jsonb
language sql stable security definer set search_path = pg_catalog, app as $f$
  select jsonb_build_object(
    'gruposWa', (select jsonb_agg(jsonb_build_object('id', g.id, 'nome', g.name) order by g.name) from app.atend_wa_groups g where g.id = any(p_b.wa_group_ids)),
    'pendentes', count(*) filter (where s.status in ('pending','sending')),
    'canceladas', count(*) filter (where s.status = 'cancelled'),
    'aEnfileirar', case when p_b.status in ('scheduled','sending','paused') then greatest(0, cardinality(p_b.wa_group_ids) - count(*)) else 0 end,
    'enfileiradas', count(*), 'puladas', 0, 'entregues', 0,
    'enviadas', count(*) filter (where s.status = 'sent'),
    'falhas', count(*) filter (where s.status = 'failed'))
  from app.atend_wa_group_sends s where s.broadcast_id = p_b.id
$f$;

create function app.edge_atend_claim_group_outbound(p_limit integer) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v jsonb := '[]'::jsonb; r record; m record;
begin
  update app.atend_wa_group_sends set status = 'pending' where status = 'sending' and claimed_at < now() - interval '5 minutes';
  for r in select k.* from app.atend_channels k
            where k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())
            order by k.next_send_at nulls first limit greatest(1, least(coalesce(p_limit, 10), 50)) for update skip locked loop
    select s.*, g.external_group_id into m from app.atend_wa_group_sends s join app.atend_wa_groups g on g.id = s.wa_group_id
     where s.channel_id = r.id and s.status = 'pending' and s.send_after <= now() and g.status = 'active'
       and not exists (select 1 from app.atend_settings st where st.church_id = s.church_id and st.auto_paused)
     order by s.send_after, s.created_at limit 1 for update of s skip locked;
    if not found then continue; end if;
    update app.atend_wa_group_sends set status = 'sending', attempts = attempts + 1, claimed_at = now() where id = m.id;
    update app.atend_channels set next_send_at = now() + make_interval(secs => r.send_interval_ms * (1 + random() * 0.5) / 1000.0) where id = r.id;
    v := v || jsonb_build_array(jsonb_build_object('id', m.id, 'canalId', r.id, 'provedor', r.provider, 'instancia', r.external_instance_id,
           'grupo', m.external_group_id, 'texto', m.body, 'midia', m.media_ref, 'tentativas', m.attempts + 1));
  end loop;
  return v;
end $f$;

create function app.edge_atend_mark_group_outbound(p_send_id uuid, p_ok boolean, p_external_id text, p_error text) returns text
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_st text;
begin
  update app.atend_wa_group_sends m set
    status = case when p_ok then 'sent' when m.attempts >= 3 then 'failed' else 'pending' end,
    sent_at = case when p_ok then now() end,
    external_id = case when p_ok then coalesce(nullif(btrim(p_external_id), ''), m.external_id) else m.external_id end,
    send_after = case when p_ok then m.send_after else now() + make_interval(mins => m.attempts) end,
    error = case when p_ok then null else left(coalesce(nullif(btrim(p_error), ''), 'erro'), 500) end
  where m.id = p_send_id and m.status = 'sending' returning m.status into v_st;
  return coalesce(v_st, 'ignorado');
end $f$;

revoke all on function private.atend_wa_group_arr(uuid,jsonb,text,text[]), private.atend_wa_group_used(uuid),
  private.atend_broadcast_enqueue_wa(app.atend_broadcasts,app.atend_channels,integer), private.atend_wa_group_pending(uuid),
  private.atend_wa_group_set(uuid,text), private.atend_wa_group_counts(app.atend_broadcasts),
  app.edge_atend_claim_group_outbound(integer), app.edge_atend_mark_group_outbound(uuid,boolean,text,text) from public, anon, authenticated;
grant execute on function app.edge_atend_claim_group_outbound(integer), app.edge_atend_mark_group_outbound(uuid,boolean,text,text) to service_role;

select pg_temp.troca('atend_broadcast_run', 0, $a$interval '24 hours'));$a$, $b$interval '24 hours') - private.atend_wa_group_used(k.id));$b$);
select pg_temp.troca('atend_broadcast_run', 0, $a$for v_p in select x from$a$, $b$if b.audience = 'wa_group' then v_tot := v_tot + private.atend_broadcast_enqueue_wa(b, k, v_cap); continue; end if;
      for v_p in select x from$b$);

select pg_temp.troca('atend_broadcast_save', 2, $a$v_qtd integer; v_dia_local date;$a$, $b$v_qtd integer; v_dia_local date; v_grp uuid[];$b$);
select pg_temp.troca('atend_broadcast_save', 2, $a$/* extras */ perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);$a$,
  $b$if v_aud = 'wa_group' then v_people := null; v_grp := private.atend_wa_group_arr(p_church_id, p, v_msg, v_canais);
  else perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people); end if;$b$);
select pg_temp.troca('atend_broadcast_save', 2, $a$audience_people, scheduled_at, channels, media_path$a$, $b$audience_people, wa_group_ids, scheduled_at, channels, media_path$b$);
select pg_temp.troca('atend_broadcast_save', 2, $a$v_aud, v_ref, v_people, v_when,$a$, $b$v_aud, v_ref, v_people, v_grp, v_when,$b$);
select pg_temp.troca('atend_broadcast_save', 2, $a$audience_people = v_people, scheduled_at = v_when,$a$, $b$audience_people = v_people, wa_group_ids = v_grp, scheduled_at = v_when,$b$);

select pg_temp.troca('atend_series_extend', 1, $a$audience_ref, audience_people, scheduled_at, channels,$a$, $b$audience_ref, audience_people, wa_group_ids, scheduled_at, channels,$b$);
select pg_temp.troca('atend_series_extend', 1, $a$l.audience_ref, l.audience_people, v_next$a$, $b$l.audience_ref, l.audience_people, l.wa_group_ids, v_next$b$);

select pg_temp.troca('atend_broadcast_list', 1, $a$case b.audience when 'people' then$a$,
  $b$case b.audience when 'wa_group' then (select 'Grupo do WhatsApp: ' || string_agg(name, ', ' order by name) from app.atend_wa_groups where id = any(b.wa_group_ids)) when 'people' then$b$);
select pg_temp.troca('atend_broadcast_list', 1, $a$m.delivery_status = 'failed')) j$a$,
  $b$m.delivery_status = 'failed')) || case when b.audience = 'wa_group' then private.atend_wa_group_counts(b) else '{}'::jsonb end j$b$);

select pg_temp.troca('atend_broadcast_cancel', 3, $a$if b.status not in ('scheduled','sending','paused') and not ($a$,
  $b$if b.status not in ('scheduled','sending','paused') and not (b.status = 'sent' and private.atend_wa_group_pending(b.id)) and not ($b$);
select pg_temp.troca('atend_broadcast_cancel', 3, $a$'canceladas', v_n);$a$, $b$'canceladas', v_n + private.atend_wa_group_set(b.id, 'cancel'));$b$);
select pg_temp.troca('atend_broadcast_pause', 2, $a$if b.status not in ('scheduled','sending') and not ($a$,
  $b$if b.status not in ('scheduled','sending') and not (b.status = 'sent' and private.atend_wa_group_pending(b.id)) and not ($b$);
select pg_temp.troca('atend_broadcast_pause', 2, $a$'seguradas', v_n);
  end$a$, $b$'seguradas', v_n + private.atend_wa_group_set(b.id, 'pause'));
  end$b$);
select pg_temp.troca('atend_broadcast_resume', 2, $a$'soltas', v_n, 'status', b.paused_from);$a$,
  $b$'soltas', v_n + private.atend_wa_group_set(b.id, 'resume'), 'status', b.paused_from);$b$);

select pg_temp.troca('atend_volume', 2, $a$from app.atend_auto_sends s$a$,
  $b$from (select church_id, created_at from app.atend_auto_sends union all select church_id, created_at from app.atend_wa_group_sends where status <> 'cancelled') s$b$);
select pg_temp.troca('atend_volume', 2, $a$interval '24 hours'));$a$,
  $b$interval '24 hours') + (select count(*) from app.atend_wa_group_sends where church_id = p_church_id and status <> 'cancelled' and created_at > now() - interval '24 hours'));$b$);
do $t$
declare v_ch uuid; v_g uuid; v_au text; u record; r jsonb; v_id uuid; v_id2 uuid; v_serie uuid; v_env uuid; v_n int; v_base jsonb; v_msg text;
begin
  select church_id, id into strict v_ch, v_g from app.atend_wa_groups where name = 'teste' and status = 'active';
  for u in select ua.auth_user_id::text au from app.church_user_access c join app.user_accounts ua on ua.id = c.user_account_id
            where c.church_id = v_ch and c.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u.au, true);
    begin perform private.atend_need(v_ch, 'atend.manage'); v_au := u.au; exit; exception when others then null; end;
  end loop;
  if v_au is null then raise exception 'FALHA: nenhum usuario com atend.manage'; end if;
  update app.atend_settings set auto_paused = false, auto_window_start = 6, auto_window_end = 22 where church_id = v_ch;

  v_base := jsonb_build_object('titulo', 'T', 'mensagem', 'Ola grupo', 'publico', 'wa_group', 'gruposWa', jsonb_build_array(v_g),
                               'canais', jsonb_build_array('whatsapp'), 'quando', now() + interval '1 minute');
  foreach r in array array[v_base || '{"mensagem":"Ola {nome}"}', v_base || '{"canais":["whatsapp","app"]}',
                           v_base || jsonb_build_object('gruposWa', jsonb_build_array(gen_random_uuid())), v_base || '{"gruposWa":[]}'] loop
    v_msg := null;
    begin perform app.atend_broadcast_save(v_ch, r); exception when others then v_msg := sqlerrm; end;
    if v_msg is null then raise exception 'FALHA: aceitou %', r; end if;
  end loop;

  v_id := (app.atend_broadcast_save(v_ch, v_base) ->> 'id')::uuid;
  update app.atend_broadcasts set scheduled_at = now() - interval '1 minute' where id = v_id;
  perform private.atend_broadcast_run(); perform private.atend_broadcast_run();
  select count(*) into v_n from app.atend_wa_group_sends where broadcast_id = v_id and status = 'pending';
  if v_n <> 1 then raise exception 'FALHA: fila com % envio(s)', v_n; end if;
  if (select status from app.atend_broadcasts where id = v_id) <> 'sent' then raise exception 'FALHA: comunicado nao marcado'; end if;

  perform app.atend_broadcast_pause(v_ch, v_id);
  if private.atend_wa_group_pending(v_id) is not true or (select send_after from app.atend_wa_group_sends where broadcast_id = v_id) <> 'infinity' then raise exception 'FALHA: pausa'; end if;
  perform app.atend_broadcast_resume(v_ch, v_id);
  update app.atend_wa_group_sends set send_after = now() where broadcast_id = v_id;
  update app.atend_channels set next_send_at = null where church_id = v_ch;
  r := app.edge_atend_claim_group_outbound(10);
  select (x ->> 'id')::uuid into v_env from jsonb_array_elements(r) x
   where x ->> 'grupo' = (select external_group_id from app.atend_wa_groups where id = v_g);
  if v_env is null or jsonb_array_length(r) <> 1 then raise exception 'FALHA: claim %', jsonb_array_length(r); end if;
  if app.edge_atend_mark_group_outbound(v_env, true, 'x1', null) <> 'sent' then raise exception 'FALHA: mark'; end if;
  select x into r from jsonb_array_elements(app.atend_broadcast_list(v_ch)) x where x ->> 'id' = v_id::text;
  if (r ->> 'enviadas')::int <> 1 or (r ->> 'pendentes')::int <> 0 or r ->> 'publicoNome' not like 'Grupo do WhatsApp:%' then raise exception 'FALHA: lista'; end if;
  if (app.atend_volume(v_ch, null) ->> 'usadas24h')::int < 1 then raise exception 'FALHA: volume'; end if;

  v_id2 := (app.atend_broadcast_save(v_ch, v_base) ->> 'id')::uuid;
  update app.atend_broadcasts set scheduled_at = now() - interval '1 minute' where id = v_id2;
  perform private.atend_broadcast_run();
  perform app.atend_broadcast_cancel(v_ch, v_id2, 'teste');
  if (select status from app.atend_wa_group_sends where broadcast_id = v_id2) is distinct from 'cancelled' then raise exception 'FALHA: cancelar'; end if;

  v_serie := (app.atend_broadcast_save(v_ch, v_base || '{"recorrencia":{"freq":"daily","qtd":3}}') ->> 'serie')::uuid;
  select count(*) into v_n from app.atend_broadcasts where series_id = v_serie and wa_group_ids = array[v_g];
  if v_n <> 3 then raise exception 'FALHA: serie com %', v_n; end if;

  perform app.atend_broadcast_save(v_ch, (v_base - 'gruposWa') || '{"publico":"all","mensagem":"Ola {nome}"}');
  if has_function_privilege('authenticated', 'app.edge_atend_claim_group_outbound(integer)', 'execute') then raise exception 'FALHA: claim liberado ao navegador'; end if;

  raise exception 'TESTE WA_GRUPOS_2 CONCLUIDO (nada foi gravado): todas as verificacoes passaram';
end
$t$;
