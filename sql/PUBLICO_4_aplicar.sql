-- PUBLICO_4 · "Quero ser membro": pedido pela pagina publica para a secretaria/pastor/Master; o cadastro usa o mesmo v39_save_person do app.
-- APLICADO em 22/12/2026 (migration publico_4); Edge "publico" v3 publicada.

alter table app.public_requests add column if not exists kind text not null default 'gc' check (kind in ('gc','membro'));
alter table app.public_requests add column if not exists birth_date date;
alter table app.public_requests add column if not exists person_id uuid references app.people(id);
alter table app.public_requests alter column growth_group_id drop not null;
alter table app.public_requests drop constraint if exists public_requests_gc_chk;
alter table app.public_requests add constraint public_requests_gc_chk check (kind = 'membro' or growth_group_id is not null);
alter table app.public_requests drop constraint if exists public_requests_status_check;
alter table app.public_requests add constraint public_requests_status_check check (status in ('novo','contatado','cadastrado','encerrado'));

create or replace function app.edge_public_member_request(p_slug text, p_nome text, p_fone text, p_nasc date, p_bairro text, p_aceite boolean, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  c app.churches; v jsonb; v_id uuid;
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_fone text := regexp_replace(coalesce(p_fone, ''), '\D', '', 'g');
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'membro')::boolean, true) is not true then
    return jsonb_build_object('ok', false, 'erro', 'Esta página não está recebendo pedidos.');
  end if;
  if length(v_nome) not between 2 and 80 or position(' ' in v_nome) = 0 then return jsonb_build_object('ok', false, 'erro', 'Informe nome e sobrenome.'); end if;
  if length(v_fone) not between 10 and 13 then return jsonb_build_object('ok', false, 'erro', 'Informe o celular com DDD.'); end if;
  if p_nasc is null or p_nasc < date '1900-01-01' or p_nasc > current_date then return jsonb_build_object('ok', false, 'erro', 'Informe a data de nascimento.'); end if;
  if p_nasc > current_date - interval '18 years' then return jsonb_build_object('ok', false, 'erro', 'Para menores de 18 anos, o responsável deve falar com a secretaria.'); end if;
  if p_aceite is not true then return jsonb_build_object('ok', false, 'erro', 'Marque a autorização para continuar.'); end if;
  perform pg_advisory_xact_lock(hashtext('public_request:' || c.id::text));
  if exists (select 1 from app.public_requests where church_id = c.id and phone = v_fone and kind = 'membro' and lower(name) = lower(v_nome) and created_at > now() - interval '30 days') then
    return jsonb_build_object('ok', true);
  end if;
  if (select count(*) from app.public_requests where church_id = c.id and phone = v_fone and created_at > now() - interval '24 hours') >= 3
     or (select count(*) from app.public_requests where church_id = c.id and created_at > now() - interval '24 hours') >= 60
     or (p_ip_hash is not null and (select count(*) from app.public_requests where church_id = c.id and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 15) then
    return jsonb_build_object('ok', false, 'erro', 'Muitos pedidos agora. Tente mais tarde ou fale com alguém da igreja.');
  end if;
  insert into app.public_requests (church_id, kind, name, phone, birth_date, district, ip_hash, consent_version)
  values (c.id, 'membro', v_nome, v_fone, p_nasc, nullif(left(btrim(coalesce(p_bairro, '')), 80), ''), left(p_ip_hash, 64), 'membro-1') returning id into v_id;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
  select distinct c.id, cua.user_account_id, 'membro_pedido', 'Quer fazer parte da igreja', v_nome || ' pediu para fazer parte. Abra o aviso no app para ver o contato.', 'public_request', v_id, 'high', 'unread', '{}'::jsonb
    from app.church_user_access cua
    join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments a on a.church_user_access_id = cua.id and a.valid_from <= now() and (a.valid_until is null or a.valid_until > now())
    join app.access_profiles p on p.id = a.profile_id and p.code in ('secretary','pastor','master')
   where cua.church_id = c.id and cua.status = 'active';
  return jsonb_build_object('ok', true);
end $f$;

create or replace function private.v39_pub_ve(p_church_id uuid, p_kind text, p_gc uuid, p_me uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case when p_kind = 'membro' then private.has_active_profile_in_church(p_church_id, array['master','pastor','secretary'])
              else private.v39_pub_ve_pedido(p_church_id, p_gc, p_me) end
$f$;

create or replace function app.v39_public_requests_list(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('ok', true, 'itens', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'tipo', r.kind, 'gc', g.name, 'nome', r.name, 'celular', r.phone, 'nasc', r.birth_date, 'bairro', r.district, 'situacao', r.status, 'nota', r.note, 'em', r.created_at)
             order by (r.status = 'novo') desc, r.created_at desc)
      from (select * from app.public_requests where church_id = p_church_id and private.v39_pub_ve(p_church_id, kind, growth_group_id, v_me)
             order by (status = 'novo') desc, created_at desc limit 100) r
      left join app.growth_groups g on g.id = r.growth_group_id), '[]'::jsonb));
end $f$;

create or replace function app.v39_public_request_update(p_church_id uuid, p_id uuid, p_status text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); r app.public_requests;
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  select * into r from app.public_requests where id = p_id and church_id = p_church_id;
  if r.id is null or not private.v39_pub_ve(p_church_id, r.kind, r.growth_group_id, v_me) then perform app.raise_domain_error('PERMISSION_DENIED', 'Seu perfil nao permite esta acao'); end if;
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
  with alvo as (
    update app.public_requests
       set name = 'Removido', phone = '0000000000', district = null, birth_date = null, ip_hash = null, note = null
     where created_at < now() - interval '6 months' and phone <> '0000000000'
    returning id)
  select array_agg(id) into v_ids from alvo;
  if v_ids is null then return 0; end if;
  update app.notifications set body = 'Pedido antigo: os dados foram removidos.'
   where source_type = 'public_request' and source_id = any(v_ids);
  return cardinality(v_ids);
end $f$;

do $p$
declare r record; d text; n text;
begin
  for r in select * from (values
    ('app.v39_public_page_save(uuid,jsonb)', $a$'ocultos', v_oc,$a$, $b$'ocultos', v_oc, 'membro', coalesce((p->>'membro')::boolean, true),$b$, $m$'membro'$m$),
    ('app.edge_public_page(text)', $a$'primeiraVez', v->>'primeiraVez',$a$, $b$'primeiraVez', v->>'primeiraVez', 'temMembro', coalesce((v->>'membro')::boolean, true),$b$, $m$'temMembro'$m$)
  ) x(fn, de, para, marca) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position(r.marca in d) > 0 then continue; end if;
    n := replace(d, r.de, r.para);
    if n = d then raise exception 'PUBLICO_4: trecho nao encontrado em %', r.fn; end if;
    execute n;
  end loop;
end $p$;

revoke all on function private.v39_pub_ve(uuid, text, uuid, uuid), private.v39_pub_limpar() from public, anon, authenticated;
revoke all on function app.edge_public_member_request(text, text, text, date, text, boolean, text) from public, anon, authenticated;
grant execute on function app.edge_public_member_request(text, text, text, date, text, boolean, text) to service_role;
notify pgrst, 'reload schema';
