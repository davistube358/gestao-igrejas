-- PUBLICO_6 · teste com rollback: cria uma igreja ficticia e desfaz tudo no final (raise exception).
-- PUBLICO_6 · o que faltava do mockup aprovado (publico-2.html): "Eu vou", "Amém", pedido de oração e "Quero servir".
-- (copia do aplicar) NAO APLICADO. Aplicar so depois do teste (PUBLICO_6_teste_rollback.sql) e da aprovacao do Diogo.

alter table app.public_requests add column if not exists ministry_id uuid references app.ministries(id);
alter table app.public_requests drop constraint if exists public_requests_kind_check;
alter table app.public_requests add constraint public_requests_kind_check check (kind in ('gc','membro','oracao','servir'));
alter table app.public_requests drop constraint if exists public_requests_gc_chk;
alter table app.public_requests add constraint public_requests_gc_chk check (kind <> 'gc' or growth_group_id is not null);

-- "Eu vou" e "Amém": sem dado pessoal (codigo aleatorio do aparelho). Desmarcar inativa; nada e apagado.
create table if not exists app.public_reactions (
  church_id uuid not null references app.churches(id),
  kind text not null check (kind in ('vou','amem')),
  target_id uuid not null,
  device text not null check (length(device) between 16 and 64),
  active boolean not null default true,
  ip_hash text,
  created_at timestamptz not null default now(),
  primary key (church_id, kind, target_id, device)
);
alter table app.public_reactions enable row level security;
revoke all on app.public_reactions from public, anon, authenticated;

create or replace function app.edge_public_react(p_slug text, p_kind text, p_target uuid, p_device text, p_on boolean, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare c app.churches; v jsonb;
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce(p_device, '') !~ '^[a-z0-9-]{16,64}$' then
    return jsonb_build_object('ok', false, 'erro', 'Não foi possível registrar.');
  end if;
  if not (case p_kind
       when 'vou' then exists (select 1 from private.v39_pub_events(c.id) e where e.id = p_target and not coalesce(v->'ocultos', '[]'::jsonb) ? e.id::text)
       when 'amem' then exists (select 1 from app.public_words w where w.id = p_target and w.church_id = c.id and w.status = 'published')
       else false end) then
    return jsonb_build_object('ok', false, 'erro', 'Este item não está mais disponível.');
  end if;
  if p_ip_hash is not null and (select count(*) from app.public_reactions where church_id = c.id and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 200 then
    return jsonb_build_object('ok', false, 'erro', 'Muitos toques agora. Tente mais tarde.');
  end if;
  insert into app.public_reactions (church_id, kind, target_id, device, active, ip_hash)
  values (c.id, p_kind, p_target, p_device, coalesce(p_on, true), left(p_ip_hash, 64))
  on conflict (church_id, kind, target_id, device) do update set active = excluded.active;
  return jsonb_build_object('ok', true, 'total', (select count(*) from app.public_reactions where church_id = c.id and kind = p_kind and target_id = p_target and active));
end $f$;

-- aviso para pastor e Master (pedido de oracao, ou ministerio sem lider com acesso)
create or replace function private.v39_pub_avisar_pastor(p_church_id uuid, p_tipo text, p_titulo text, p_texto text, p_req uuid) returns void
language sql security definer set search_path = pg_catalog, app as $f$
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
  select distinct p_church_id, cua.user_account_id, p_tipo, left(p_titulo, 200), left(p_texto, 1000), 'public_request', p_req, 'high', 'unread', '{}'::jsonb
    from app.church_user_access cua
    join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments a on a.church_user_access_id = cua.id and a.valid_from <= now() and (a.valid_until is null or a.valid_until > now())
    join app.access_profiles p on p.id = a.profile_id and p.code in ('pastor','master')
   where cua.church_id = p_church_id and cua.status = 'active'
$f$;

create or replace function app.edge_public_prayer(p_slug text, p_texto text, p_nome text, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  c app.churches; v jsonb; v_id uuid;
  v_texto text := btrim(coalesce(p_texto, ''));
  v_nome text := left(btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g')), 80);
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'oracao')::boolean, true) is not true then
    return jsonb_build_object('ok', false, 'erro', 'Esta página não está recebendo pedidos.');
  end if;
  if length(v_texto) not between 5 and 600 then return jsonb_build_object('ok', false, 'erro', 'Escreva seu pedido (até 600 letras).'); end if;
  if length(v_nome) < 2 then v_nome := 'Anônimo'; end if;
  perform pg_advisory_xact_lock(hashtext('public_request:' || c.id::text));
  if (select count(*) from app.public_requests where church_id = c.id and created_at > now() - interval '24 hours') >= 60
     or (p_ip_hash is not null and (select count(*) from app.public_requests where church_id = c.id and kind = 'oracao' and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 5) then
    return jsonb_build_object('ok', false, 'erro', 'Muitos pedidos agora. Tente mais tarde ou fale com alguém da igreja.');
  end if;
  insert into app.public_requests (church_id, kind, name, phone, details, ip_hash, consent_version)
  values (c.id, 'oracao', v_nome, '0000000000', jsonb_build_object('texto', v_texto), left(p_ip_hash, 64), 'oracao-1') returning id into v_id;
  -- o texto do pedido nao vai no aviso (push, e-mail e WhatsApp)
  perform private.v39_pub_avisar_pastor(c.id, 'oracao_pedido', 'Pedido de oração', 'Chegou um pedido de oração. Abra o aviso no app para ler.', v_id);
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.edge_public_serve(p_slug text, p_ministry uuid, p_nome text, p_fone text, p_aceite boolean, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  c app.churches; v jsonb; m app.ministries; v_id uuid; v_n integer := 0; x uuid;
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_fone text := regexp_replace(coalesce(p_fone, ''), '\D', '', 'g');
  v_tit text; v_txt text;
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'servir')::boolean, true) is not true then
    return jsonb_build_object('ok', false, 'erro', 'Esta página não está recebendo pedidos.');
  end if;
  select * into m from app.ministries where id = p_ministry and church_id = c.id and status = 'active' and not coalesce(v->'ocultos', '[]'::jsonb) ? id::text;
  if m.id is null then return jsonb_build_object('ok', false, 'erro', 'Este ministério não está disponível.'); end if;
  if length(v_nome) not between 2 and 80 then return jsonb_build_object('ok', false, 'erro', 'Informe seu nome.'); end if;
  if length(v_fone) not between 10 and 13 then return jsonb_build_object('ok', false, 'erro', 'Informe o celular com DDD.'); end if;
  if p_aceite is not true then return jsonb_build_object('ok', false, 'erro', 'Marque a autorização para continuar.'); end if;
  perform pg_advisory_xact_lock(hashtext('public_request:' || c.id::text));
  if exists (select 1 from app.public_requests where church_id = c.id and kind = 'servir' and ministry_id = m.id and phone = v_fone and created_at > now() - interval '30 days') then
    return jsonb_build_object('ok', true);
  end if;
  if (select count(*) from app.public_requests where church_id = c.id and phone = v_fone and created_at > now() - interval '24 hours') >= 3
     or (select count(*) from app.public_requests where church_id = c.id and created_at > now() - interval '24 hours') >= 60
     or (p_ip_hash is not null and (select count(*) from app.public_requests where church_id = c.id and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 15) then
    return jsonb_build_object('ok', false, 'erro', 'Muitos pedidos agora. Tente mais tarde ou fale com alguém da igreja.');
  end if;
  insert into app.public_requests (church_id, kind, ministry_id, name, phone, ip_hash, consent_version)
  values (c.id, 'servir', m.id, v_nome, v_fone, left(p_ip_hash, 64), 'servir-1') returning id into v_id;
  v_tit := 'Quer servir: ' || m.name;
  v_txt := v_nome || ' quer servir no ministério. Abra o aviso no app para ver o contato.';
  foreach x in array array_remove(array[m.leader_person_id, m.assistant_person_id], null) loop
    v_n := v_n + private.v39_notify(c.id, x, 'servir_pedido', v_tit, v_txt, 'public_request', v_id, '{}'::jsonb, 'high');
  end loop;
  if v_n = 0 then perform private.v39_pub_avisar_pastor(c.id, 'servir_pedido', v_tit, v_txt, v_id); end if;
  return jsonb_build_object('ok', true);
end $f$;

-- quem ve cada pedido. p_gc = GC (pedido "conhecer") ou ministerio (pedido "servir")
create or replace function private.v39_pub_ve(p_church_id uuid, p_kind text, p_gc uuid, p_me uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case p_kind
    when 'membro' then private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])
    when 'oracao' then private.has_active_profile_in_church(p_church_id, array['master','pastor'])
    when 'servir' then private.has_active_profile_in_church(p_church_id, array['master','pastor'])
      or exists (select 1 from app.ministries m join app.user_accounts u on u.person_id in (m.leader_person_id, m.assistant_person_id)
                  where m.id = p_gc and m.church_id = p_church_id and u.id = p_me)
    else private.v39_pub_ve_pedido(p_church_id, p_gc, p_me) end
$f$;

create or replace function app.v39_public_requests_list(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('ok', true, 'itens', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'tipo', r.kind, 'gc', g.name, 'ministerio', m.name, 'nome', r.name, 'celular', r.phone, 'nasc', r.birth_date, 'bairro', r.district, 'ficha', r.details, 'situacao', r.status, 'nota', r.note, 'em', r.created_at)
             order by (r.status = 'novo') desc, r.created_at desc)
      from (select * from app.public_requests where church_id = p_church_id and private.v39_pub_ve(p_church_id, kind, coalesce(growth_group_id, ministry_id), v_me)
             order by (status = 'novo') desc, created_at desc limit 100) r
      left join app.growth_groups g on g.id = r.growth_group_id
      left join app.ministries m on m.id = r.ministry_id), '[]'::jsonb));
end $f$;

create or replace function app.v39_public_request_update(p_church_id uuid, p_id uuid, p_status text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); r app.public_requests;
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  select * into r from app.public_requests where id = p_id and church_id = p_church_id;
  if r.id is null or not private.v39_pub_ve(p_church_id, r.kind, coalesce(r.growth_group_id, r.ministry_id), v_me) then perform app.raise_domain_error('PERMISSION_DENIED', 'Seu perfil nao permite esta acao'); end if;
  if p_status not in ('contatado','cadastrado','encerrado') or (p_status = 'cadastrado' and r.kind <> 'membro') then perform app.raise_domain_error('PEDIDO_SITUACAO', 'Situacao invalida'); end if;
  if p_status = 'encerrado' and btrim(coalesce(p_note, '')) = '' then perform app.raise_domain_error('MOTIVO_OBRIGATORIO', 'Informe o motivo'); end if;
  update app.public_requests set status = p_status, note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 500), ''), note), handled_at = now(), handled_by_user_account_id = v_me where id = p_id;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_request_' || p_status, 'app', 'public_requests', p_id::text, 'status_change', 'standard', 'success', 'rpc');
  return jsonb_build_object('ok', true);
end $f$;

create or replace function private.v39_pub_limpar() returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_ids uuid[];
begin
  update app.public_reactions set ip_hash = null where ip_hash is not null and created_at < now() - interval '6 months';
  with alvo as (
    update app.public_requests
       set name = 'Removido', phone = '0000000000', district = null, birth_date = null, details = null, ip_hash = null, note = null
     where created_at < now() - interval '6 months' and name <> 'Removido'
    returning id)
  select array_agg(id) into v_ids from alvo;
  if v_ids is null then return 0; end if;
  update app.notifications set body = 'Pedido antigo: os dados foram removidos.'
   where source_type = 'public_request' and source_id = any(v_ids);
  return cardinality(v_ids);
end $f$;

-- ids e contagens na pagina publica e na configuracao: altera a definicao que esta no banco
do $p$
declare r record; d text; n text;
begin
  for r in select * from (values
    ('app.edge_public_page(text)', $a$jsonb_build_object('nome', x.nome, 'tipo', x.tipo,$a$, $b$jsonb_build_object('id', x.id, 'nome', x.nome, 'tipo', x.tipo,$b$, $m$'id', x.id$m$),
    ('app.edge_public_page(text)', $a$jsonb_build_object('nome', m.name,$a$, $b$jsonb_build_object('id', m.id, 'nome', m.name,$b$, $m$'id', m.id, 'nome'$m$),
    ('app.edge_public_page(text)', $a$jsonb_build_object('titulo', w.title,$a$,
     $b$jsonb_build_object('id', w.id, 'amens', (select count(*) from app.public_reactions z where z.church_id = c.id and z.kind = 'amem' and z.target_id = w.id and z.active), 'titulo', w.title,$b$, $m$'amens'$m$),
    ('app.edge_public_page(text)', $a$'primeiraVez', v->>'primeiraVez',$a$,
     $b$'primeiraVez', v->>'primeiraVez', 'temOracao', coalesce((v->>'oracao')::boolean, true), 'temServir', coalesce((v->>'servir')::boolean, true),$b$, $m$'temOracao'$m$),
    ('app.v39_public_page_get(uuid)', $a$jsonb_agg(to_jsonb(x) order by x.inicio)$a$,
     $b$jsonb_agg(to_jsonb(x) || jsonb_build_object('vao', (select count(*) from app.public_reactions z where z.church_id = p_church_id and z.kind = 'vou' and z.target_id = x.id and z.active)) order by x.inicio)$b$, $m$'vao'$m$),
    ('app.v39_public_page_save(uuid,jsonb)', $a$'ocultos', v_oc,$a$, $b$'ocultos', v_oc, 'oracao', coalesce((p->>'oracao')::boolean, true), 'servir', coalesce((p->>'servir')::boolean, true),$b$, $m$'oracao'$m$)
  ) x(fn, de, para, marca) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position(r.marca in d) > 0 then continue; end if;
    n := replace(d, r.de, r.para);
    if n = d then raise exception 'PUBLICO_6: trecho nao encontrado em %', r.fn; end if;
    execute n;
  end loop;
end $p$;

revoke all on function private.v39_pub_ve(uuid, text, uuid, uuid), private.v39_pub_limpar(), private.v39_pub_avisar_pastor(uuid, text, text, text, uuid) from public, anon, authenticated;
revoke all on function app.edge_public_react(text, text, uuid, text, boolean, text), app.edge_public_prayer(text, text, text, text), app.edge_public_serve(text, uuid, text, text, boolean, text),
  app.v39_public_requests_list(uuid), app.v39_public_request_update(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function app.edge_public_react(text, text, uuid, text, boolean, text), app.edge_public_prayer(text, text, text, text), app.edge_public_serve(text, uuid, text, text, boolean, text) to service_role;
grant execute on function app.v39_public_requests_list(uuid), app.v39_public_request_update(uuid, uuid, text, text) to authenticated;
notify pgrst, 'reload schema';

do $t$
declare
  v_ch uuid := gen_random_uuid(); v_s text; a uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()]; u uuid[] := '{}'; pe uuid[] := '{}'; v_p uuid; v_u uuid; v_c uuid; v_m uuid; v_w uuid; v_req uuid; i int; r jsonb; res text := '';
begin
  v_s := 'teste-p6-' || left(v_ch::text, 8);
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste P6', v_s);
  for i in 1..3 loop
    insert into auth.users (id, email) values (a[i], 'p6' || i || '-' || left(a[i]::text, 8) || '@teste.invalid');
    insert into app.people (full_name) values ('Ficticio PSeis ' || i) returning id into v_p;
    insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (a[i], v_p, 'active', now(), 'p6' || i || left(a[i]::text, 8)) returning id into v_u;
    u := u || v_u; pe := pe || v_p;
    insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u, 'active', now() - interval '1 day', now() - interval '1 day', u[1]) returning id into v_c;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from)
    select v_c, p.id, true, now() - interval '1 day' from app.access_profiles p where p.code = (array['pastor','disciple','secretary'])[i] and p.is_active;
  end loop;
  insert into app.church_settings (church_id, setting_key, setting_value) values (v_ch, 'public.page', '{"ativa":true}');
  insert into app.ministries (church_id, code, name, status, leader_person_id, created_by_user_account_id, updated_by_user_account_id) values (v_ch, 'T6', 'Louvor Teste', 'active', pe[2], u[1], u[1]) returning id into v_m;
  insert into app.public_words (church_id, title, body, author_name, created_by_user_account_id, updated_by_user_account_id) values (v_ch, 'T', 'B', 'A', u[1], u[1]) returning id into v_w;
  r := app.edge_public_page(v_s);
  if r->'palavras'->0->>'id' <> v_w::text or (r->'palavras'->0->>'amens')::int <> 0 or r->'ministerios'->0->>'id' <> v_m::text or (r->>'temOracao')::boolean is not true then raise exception 'FALHOU T1: %', r; end if;
  res := 'T1 pagina com ids; ';
  perform app.edge_public_react(v_s, 'amem', v_w, 'aparelho-teste-000001', true);
  r := app.edge_public_react(v_s, 'amem', v_w, 'aparelho-teste-000001', true);
  if (r->>'total')::int <> 1 then raise exception 'FALHOU T2: %', r; end if;
  r := app.edge_public_react(v_s, 'amem', v_w, 'aparelho-teste-000001', false);
  if (r->>'total')::int <> 0 or (app.edge_public_react(v_s, 'vou', v_w, 'aparelho-teste-000001', true)->>'ok')::boolean then raise exception 'FALHOU T2b'; end if;
  res := res || 'T2 amem conta uma vez por aparelho e desmarca; ';
  if (app.edge_public_prayer(v_s, 'oi', null)->>'ok')::boolean then raise exception 'FALHOU T3'; end if;
  r := app.edge_public_prayer(v_s, 'Orem pela minha familia', '', 'x');
  if not (r->>'ok')::boolean or (select user_account_id from app.notifications where church_id = v_ch and notification_type = 'oracao_pedido') <> u[1]
     or exists (select 1 from app.notifications where church_id = v_ch and body like '%familia%') then raise exception 'FALHOU T3b'; end if;
  res := res || 'T3 oracao avisa so o pastor, sem o texto; ';
  r := app.edge_public_serve(v_s, v_m, 'Joao Teste', '16999990000', true, 'x');
  if not (r->>'ok')::boolean or (select user_account_id from app.notifications where church_id = v_ch and notification_type = 'servir_pedido') <> u[2] then raise exception 'FALHOU T4: %', r; end if;
  res := res || 'T4 servir avisa o lider; ';
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a[2]::text, true);
  r := app.v39_public_requests_list(v_ch)->'itens';
  if jsonb_array_length(r) <> 1 or r->0->>'tipo' <> 'servir' or r->0->>'ministerio' <> 'Louvor Teste' then raise exception 'FALHOU T5: %', r; end if;
  perform app.v39_public_request_update(v_ch, (r->0->>'id')::uuid, 'contatado');
  select id into v_req from app.public_requests where church_id = v_ch and kind = 'oracao';
  begin perform app.v39_public_request_update(v_ch, v_req, 'contatado'); raise exception 'FALHOU T5b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', a[3], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a[3]::text, true);
  if jsonb_array_length(app.v39_public_requests_list(v_ch)->'itens') <> 0 then raise exception 'FALHOU T6'; end if;
  res := res || 'T5-6 lider ve so o seu, secretaria nao ve oracao; ';
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a[1]::text, true);
  if jsonb_array_length(app.v39_public_requests_list(v_ch)->'itens') <> 2 then raise exception 'FALHOU T7'; end if;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from)
  select c.id, p.id, false, now() - interval '1 day' from app.church_user_access c, app.access_profiles p where c.church_id = v_ch and c.user_account_id = u[1] and p.code = 'master' and p.is_active;
  r := app.v39_public_page_get(v_ch);
  r := app.v39_public_page_save(v_ch, (r->'config') || '{"oracao":false}');
  if r->'config'->>'oracao' <> 'false' then raise exception 'FALHOU T7b: %', r; end if;
  res := res || 'T7 pastor ve oracao e servir, config salva; ';
  update app.public_requests set created_at = now() - interval '7 months' where church_id = v_ch;
  i := private.v39_pub_limpar();
  if i < 2 or exists (select 1 from app.public_requests where church_id = v_ch and (details is not null or name <> 'Removido')) then raise exception 'FALHOU T8'; end if;
  res := res || 'T8 limpeza de 6 meses';
  raise exception 'TESTE PUBLICO_6 CONCLUIDO (nada foi gravado): %', res;
end $t$;
