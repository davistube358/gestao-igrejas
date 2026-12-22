-- PUBLICO_2 - TESTE COM ROLLBACK (nada e gravado)
-- TESTADO em 22/12/2026 (MCP execute_sql, banco real): T1 a T8 ok, nada gravado.
-- =====================================================================
-- PUBLICO_2 · GCs proximos + "Quero conhecer" (pagina publica)
-- Cria app.public_requests e as RPCs; acrescenta a chave 'gcs' na pagina.
-- Publica: so nome do GC, bairro, dia/hora, publico e distancia aproximada (coordenada arredondada a ~1 km).
-- Nada e apagado. Exige PUBLICO_1.
-- =====================================================================
create table if not exists app.public_requests (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  growth_group_id uuid not null references app.growth_groups(id),
  name text not null check (length(btrim(name)) between 2 and 80),
  phone text not null check (phone ~ '^[0-9]{10,13}$'),
  district text check (length(district) <= 80),
  consent_at timestamptz not null default now(),
  consent_version text not null default 'gc-1',
  ip_hash text,
  status text not null default 'novo' check (status in ('novo','contatado','encerrado')),
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  handled_at timestamptz,
  handled_by_user_account_id uuid references app.user_accounts(id)
);
create index if not exists public_requests_church_idx on app.public_requests (church_id, created_at desc);
create index if not exists public_requests_phone_idx on app.public_requests (church_id, phone, created_at desc);
alter table app.public_requests enable row level security;
revoke all on app.public_requests from public, anon, authenticated;

-- GCs que podem aparecer: ativos e nao escondidos pela igreja
create or replace function private.v39_pub_gcs(p_church_id uuid) returns table (id uuid, nome text, bairro text, tipo text, idade_min smallint, idade_max smallint, lat numeric, lng numeric)
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select g.id, g.name, nullif(btrim(g.district), ''), nullif(g.group_type, ''), g.age_range_min, g.age_range_max, round(g.latitude, 2), round(g.longitude, 2)
    from app.growth_groups g
   where g.church_id = p_church_id and g.status = 'active'
     and not coalesce(private.v39_pub_cfg(p_church_id)->'ocultos', '[]'::jsonb) ? g.id::text
$f$;

create or replace function app.edge_public_gcs(p_slug text, p_lat numeric default null, p_lng numeric default null) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare c app.churches; v jsonb; v_pos boolean;
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  if c.id is null then return jsonb_build_object('ok', true, 'gcs', '[]'::jsonb); end if;
  v := private.v39_pub_cfg(c.id);
  if coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'gcs')::boolean, true) is not true then
    return jsonb_build_object('ok', true, 'gcs', '[]'::jsonb);
  end if;
  v_pos := p_lat is not null and p_lng is not null and p_lat between -90 and 90 and p_lng between -180 and 180;
  return jsonb_build_object('ok', true, 'gcs', coalesce((
    select jsonb_agg(jsonb_build_object('id', x.id, 'nome', x.nome, 'bairro', x.bairro, 'tipo', x.tipo, 'idadeMin', x.idade_min, 'idadeMax', x.idade_max,
             'dia', x.dia, 'hora', x.hora, 'km', case when x.km is not null then greatest(1, ceil(x.km))::int end) order by x.km nulls last, x.bairro, x.nome)
      from (
        select g.*, s.weekday as dia, to_char(s.start_time, 'HH24:MI') as hora,
               case when v_pos and g.lat is not null and g.lng is not null then
                 12742 * asin(least(1, sqrt(power(sin(radians((g.lat - p_lat) / 2)), 2) + cos(radians(p_lat)) * cos(radians(g.lat)) * power(sin(radians((g.lng - p_lng) / 2)), 2)))) end as km
          from private.v39_pub_gcs(c.id) g
          left join lateral (select weekday, start_time from app.growth_group_schedules s
                              where s.growth_group_id = g.id and s.is_active and (s.valid_until is null or s.valid_until >= current_date)
                              order by weekday limit 1) s on true
      ) x), '[]'::jsonb));
end $f$;

-- quem recebe o aviso: lider do GC; sem lider com acesso, supervisor e pastor do setor; sem eles, pastor/master
create or replace function private.v39_pub_avisar(p_church_id uuid, p_gc uuid, p_req uuid, p_titulo text, p_texto text) returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_pessoas uuid[]; v_n integer := 0;
begin
  select array_agg(distinct m.person_id) into v_pessoas from app.growth_group_memberships m
   where m.growth_group_id = p_gc and m.role_type = 'leader' and m.status = 'active';
  if v_pessoas is not null then
    select coalesce(sum(private.v39_notify(p_church_id, x, 'gc_conhecer', p_titulo, p_texto, 'public_request', p_req, '{}'::jsonb, 'high')), 0) into v_n from unnest(v_pessoas) x;
  end if;
  if v_n = 0 then
    select coalesce(sum(private.v39_notify(p_church_id, q.pid, 'gc_conhecer', p_titulo, p_texto, 'public_request', p_req, '{}'::jsonb, 'high')), 0) into v_n from (
      select s.person_id as pid from app.growth_groups g join app.growth_group_sector_supervisors s on s.sector_id = g.sector_id and s.ended_at is null where g.id = p_gc
      union select t.pastor_person_id from app.growth_groups g join app.growth_group_sectors t on t.id = g.sector_id where g.id = p_gc and t.pastor_person_id is not null) q;
  end if;
  if v_n = 0 then
    insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
    select distinct p_church_id, cua.user_account_id, 'gc_conhecer', left(p_titulo, 200), left(p_texto, 1000), 'public_request', p_req, 'high', 'unread', '{}'::jsonb
      from app.church_user_access cua
      join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
      join app.user_profile_assignments a on a.church_user_access_id = cua.id and a.valid_from <= now() and (a.valid_until is null or a.valid_until > now())
      join app.access_profiles p on p.id = a.profile_id and p.code in ('pastor','master')
     where cua.church_id = p_church_id and cua.status = 'active';
    get diagnostics v_n = row_count;
  end if;
  return v_n;
end $f$;

create or replace function app.edge_public_gc_request(p_slug text, p_gc uuid, p_nome text, p_fone text, p_bairro text, p_aceite boolean, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  c app.churches; v jsonb; v_gc text; v_id uuid;
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_fone text := regexp_replace(coalesce(p_fone, ''), '\D', '', 'g');
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'gcs')::boolean, true) is not true then
    return jsonb_build_object('ok', false, 'erro', 'Esta página não está recebendo pedidos.');
  end if;
  select nome into v_gc from private.v39_pub_gcs(c.id) where id = p_gc;
  if v_gc is null then return jsonb_build_object('ok', false, 'erro', 'Este GC não está disponível.'); end if;
  if length(v_nome) not between 2 and 80 then return jsonb_build_object('ok', false, 'erro', 'Informe seu nome.'); end if;
  if length(v_fone) not between 10 and 13 then return jsonb_build_object('ok', false, 'erro', 'Informe o celular com DDD.'); end if;
  if p_aceite is not true then return jsonb_build_object('ok', false, 'erro', 'Marque a autorização para continuar.'); end if;
  perform pg_advisory_xact_lock(hashtext('public_request:' || c.id::text));
  -- mesmo celular no mesmo GC: responde ok sem novo aviso
  if exists (select 1 from app.public_requests where church_id = c.id and phone = v_fone and growth_group_id = p_gc and created_at > now() - interval '30 days') then
    return jsonb_build_object('ok', true);
  end if;
  if (select count(*) from app.public_requests where church_id = c.id and phone = v_fone and created_at > now() - interval '24 hours') >= 3
     or (select count(*) from app.public_requests where church_id = c.id and created_at > now() - interval '24 hours') >= 60
     or (p_ip_hash is not null and (select count(*) from app.public_requests where church_id = c.id and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 15) then
    return jsonb_build_object('ok', false, 'erro', 'Muitos pedidos agora. Tente mais tarde ou fale com alguém da igreja.');
  end if;
  insert into app.public_requests (church_id, growth_group_id, name, phone, district, ip_hash)
  values (c.id, p_gc, v_nome, v_fone, nullif(left(btrim(coalesce(p_bairro, '')), 80), ''), left(p_ip_hash, 64)) returning id into v_id;
  -- o aviso vai tambem por push/e-mail: sem o celular no texto
  perform private.v39_pub_avisar(c.id, p_gc, v_id, 'Quer conhecer o ' || v_gc, v_nome || ' pediu para conhecer o GC. Abra o aviso no app para ver o contato.');
  return jsonb_build_object('ok', true);
end $f$;

-- quem ve um pedido: pastor/master, lider do GC, supervisor ou pastor do setor
create or replace function private.v39_pub_ve_pedido(p_church_id uuid, p_gc uuid, p_me uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select private.has_active_profile_in_church(p_church_id, array['master','pastor'])
      or exists (select 1 from app.user_accounts u where u.id = p_me and u.person_id is not null and (
           exists (select 1 from app.growth_group_memberships m where m.growth_group_id = p_gc and m.person_id = u.person_id and m.role_type = 'leader' and m.status = 'active')
        or exists (select 1 from app.growth_groups g join app.growth_group_sector_supervisors s on s.sector_id = g.sector_id and s.ended_at is null where g.id = p_gc and s.person_id = u.person_id)
        or exists (select 1 from app.growth_groups g join app.growth_group_sectors t on t.id = g.sector_id where g.id = p_gc and t.pastor_person_id = u.person_id)))
$f$;

create or replace function app.v39_public_requests_list(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('ok', true, 'itens', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'gc', g.name, 'nome', r.name, 'celular', r.phone, 'bairro', r.district, 'situacao', r.status, 'nota', r.note, 'em', r.created_at)
             order by (r.status = 'novo') desc, r.created_at desc)
      from (select * from app.public_requests where church_id = p_church_id and private.v39_pub_ve_pedido(p_church_id, growth_group_id, v_me)
             order by (status = 'novo') desc, created_at desc limit 100) r
      join app.growth_groups g on g.id = r.growth_group_id), '[]'::jsonb));
end $f$;

create or replace function app.v39_public_request_update(p_church_id uuid, p_id uuid, p_status text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); v_gc uuid;
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  select growth_group_id into v_gc from app.public_requests where id = p_id and church_id = p_church_id;
  if v_gc is null or not private.v39_pub_ve_pedido(p_church_id, v_gc, v_me) then perform app.raise_domain_error('PERMISSION_DENIED', 'Seu perfil nao permite esta acao'); end if;
  if p_status not in ('contatado','encerrado') then perform app.raise_domain_error('PEDIDO_SITUACAO', 'Situacao invalida'); end if;
  if p_status = 'encerrado' and btrim(coalesce(p_note, '')) = '' then perform app.raise_domain_error('MOTIVO_OBRIGATORIO', 'Informe o motivo'); end if;
  update app.public_requests set status = p_status, note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 500), ''), note), handled_at = now(), handled_by_user_account_id = v_me where id = p_id;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_request_' || p_status, 'app', 'public_requests', p_id::text, 'status_change', 'standard', 'success', 'rpc');
  return jsonb_build_object('ok', true);
end $f$;

-- campos novos nas funcoes do PUBLICO_1 (grupos, gcs, temGcs): altera a definicao que esta no banco
do $p$
declare r record; d text; n text;
begin
  for r in select * from (values
    ('app.v39_public_page_get(uuid)', $a$'ministerios', coalesce((select$a$,
     $b$'grupos', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'nome', g.name, 'bairro', g.district) order by g.name) from app.growth_groups g where g.church_id = p_church_id and g.status = 'active'), '[]'::jsonb),
    'ministerios', coalesce((select$b$, $m$'grupos'$m$),
    ('app.v39_public_page_save(uuid,jsonb)', $a$'ocultos', v_oc,$a$, $b$'ocultos', v_oc, 'gcs', coalesce((p->>'gcs')::boolean, true),$b$, $m$'gcs'$m$),
    ('app.edge_public_page(text)', $a$'primeiraVez', v->>'primeiraVez',$a$,
     $b$'primeiraVez', v->>'primeiraVez', 'temGcs', coalesce((v->>'gcs')::boolean, true) and exists (select 1 from private.v39_pub_gcs(c.id)),$b$, $m$'temGcs'$m$)
  ) x(fn, de, para, marca) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position(r.marca in d) > 0 then continue; end if;
    n := replace(d, r.de, r.para);
    if n = d then raise exception 'PUBLICO_2: trecho nao encontrado em %', r.fn; end if;
    execute n;
  end loop;
end $p$;

revoke all on function private.v39_pub_gcs(uuid), private.v39_pub_avisar(uuid, uuid, uuid, text, text), private.v39_pub_ve_pedido(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function app.edge_public_gcs(text, numeric, numeric), app.edge_public_gc_request(text, uuid, text, text, text, boolean, text),
  app.v39_public_requests_list(uuid), app.v39_public_request_update(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function app.v39_public_requests_list(uuid), app.v39_public_request_update(uuid, uuid, text, text) to authenticated;
grant execute on function app.edge_public_gcs(text, numeric, numeric), app.edge_public_gc_request(text, uuid, text, text, text, boolean, text) to service_role;
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_s text; v_au uuid := gen_random_uuid(); v_au2 uuid := gen_random_uuid(); v_au3 uuid := gen_random_uuid();
  v_p1 uuid; v_p2 uuid; v_p3 uuid; v_u1 uuid; v_u2 uuid; v_u3 uuid; v_c1 uuid; v_c2 uuid; v_c3 uuid; v_g1 uuid; v_g2 uuid; v_req uuid; r jsonb; v_res text := '';
begin
  v_s := 'teste-gc-' || left(v_ch::text, 8);
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste GC', v_s);
  insert into auth.users (id, email) values (v_au, 'g1-' || left(v_au::text, 8) || '@teste.invalid'), (v_au2, 'g2-' || left(v_au2::text, 8) || '@teste.invalid'), (v_au3, 'g3-' || left(v_au3::text, 8) || '@teste.invalid');
  insert into app.people (full_name) values ('Master Ficticio GC') returning id into v_p1;
  insert into app.people (full_name) values ('Lider Ficticio GC') returning id into v_p2;
  insert into app.people (full_name) values ('Outro Ficticio GC') returning id into v_p3;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p1, 'active', now(), 'gcm' || left(v_au::text, 8)) returning id into v_u1;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au2, v_p2, 'active', now(), 'gcl' || left(v_au2::text, 8)) returning id into v_u2;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au3, v_p3, 'active', now(), 'gco' || left(v_au3::text, 8)) returning id into v_u3;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u1, 'active', now() - interval '1 day', now() - interval '1 day', v_u1) returning id into v_c1;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u2, 'active', now() - interval '1 day', now() - interval '1 day', v_u1) returning id into v_c2;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u3, 'active', now() - interval '1 day', now() - interval '1 day', v_u1) returning id into v_c3;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from)
  select x.c, p.id, true, now() - interval '1 day' from (values (v_c1, 'master'), (v_c2, 'disciple'), (v_c3, 'disciple')) x(c, code) join app.access_profiles p on p.code = x.code and p.is_active;
  insert into app.growth_groups (church_id, name, status, district, street, latitude, longitude) values (v_ch, 'GC Perto', 'active', 'Centro', 'Rua Secreta 9', -21.603412, -48.366587) returning id into v_g1;
  insert into app.growth_groups (church_id, name, status, district, latitude, longitude) values (v_ch, 'GC Longe', 'active', 'Longe', -21.70, -48.50) returning id into v_g2;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_g1, v_p2, 'leader', 'active', current_date);

  if jsonb_array_length(app.edge_public_gcs(v_s, -21.60, -48.37)->'gcs') <> 0 then raise exception 'FALHOU T1'; end if;
  if (app.edge_public_gc_request(v_s, v_g1, 'Visitante', '16999990000', null, true)->>'ok')::boolean then raise exception 'FALHOU T1b'; end if;
  v_res := v_res || 'T1 pagina desligada nao mostra nem recebe; ';
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  perform app.v39_public_page_save(v_ch, '{"ativa":true}');
  r := app.edge_public_gcs(v_s, -21.60, -48.37);
  if r->'gcs'->0->>'nome' <> 'GC Perto' or (r->'gcs'->0->>'km')::int <> 1 or (r->'gcs'->1->>'km')::int < 10 or r::text ~ '(Secreta|603412|366587|"lat"|"lng")' then raise exception 'FALHOU T2: %', r; end if;
  if (app.edge_public_page(v_s)->>'temGcs')::boolean is not true then raise exception 'FALHOU T2b'; end if;
  v_res := v_res || 'T2 ordena por distancia sem expor endereco; ';
  if (app.edge_public_gc_request(v_s, v_g1, 'V', '16999990000', null, true)->>'ok')::boolean
     or (app.edge_public_gc_request(v_s, v_g1, 'Visitante', '123', null, true)->>'ok')::boolean
     or (app.edge_public_gc_request(v_s, v_g1, 'Visitante', '16999990000', null, false)->>'ok')::boolean then raise exception 'FALHOU T3'; end if;
  v_res := v_res || 'T3 valida nome, celular e aceite; ';
  r := app.edge_public_gc_request(v_s, v_g1, 'Visitante Ficticio', '(16) 99999-0000', 'Centro', true, 'abc');
  perform app.edge_public_gc_request(v_s, v_g1, 'Visitante Ficticio', '16999990000', null, true, 'abc');
  if not (r->>'ok')::boolean or (select count(*) from app.public_requests where church_id = v_ch) <> 1
     or (select count(*) from app.notifications where church_id = v_ch and notification_type = 'gc_conhecer') <> 1
     or (select user_account_id from app.notifications where church_id = v_ch) <> v_u2
     or (select body from app.notifications where church_id = v_ch) like '%999990000%' then raise exception 'FALHOU T4'; end if;
  v_res := v_res || 'T4 avisa so o lider, sem celular no texto, sem repetir; ';
  perform app.edge_public_gc_request(v_s, v_g2, 'Visitante Dois', '16988880000', null, true);
  if (select count(*) from app.notifications where church_id = v_ch and user_account_id = v_u1) <> 1 then raise exception 'FALHOU T5'; end if;
  v_res := v_res || 'T5 GC sem lider avisa o master; ';
  select id into v_req from app.public_requests where church_id = v_ch and growth_group_id = v_g1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_au3, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au3::text, true);
  if jsonb_array_length(app.v39_public_requests_list(v_ch)->'itens') <> 0 then raise exception 'FALHOU T6'; end if;
  begin perform app.v39_public_request_update(v_ch, v_req, 'contatado'); raise exception 'FALHOU T6b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_au2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au2::text, true);
  if jsonb_array_length(app.v39_public_requests_list(v_ch)->'itens') <> 1 then raise exception 'FALHOU T7'; end if;
  perform app.v39_public_request_update(v_ch, v_req, 'contatado');
  begin perform app.v39_public_request_update(v_ch, v_req, 'encerrado', ' '); raise exception 'FALHOU T7b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_res := v_res || 'T6-7 lider ve so o seu, outro nao ve; ';
  if has_function_privilege('anon', 'app.edge_public_gc_request(text,uuid,text,text,text,boolean,text)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_public_gcs(text,numeric,numeric)', 'execute')
     or has_table_privilege('authenticated', 'app.public_requests', 'select') then raise exception 'FALHOU T8'; end if;
  v_res := v_res || 'T8 grants ok';
  raise exception 'TESTE PUBLICO_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
