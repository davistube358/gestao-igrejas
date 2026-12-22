-- Teste de rollback do PUBLICO_5: termina sempre em erro proposital; nada fica gravado.
-- PUBLICO_5 · Ficha completa no "Quero ser membro" + aprovação pela secretaria (aviso só para a secretaria; sem secretaria, pastor/Master).
-- A aprovação grava com o MESMO cadastro do app (app.v39_save_person) e registra a autorização LGPD.

alter table app.public_requests add column if not exists details jsonb;

create or replace function app.edge_public_member_full(p_slug text, p jsonb, p_aceite boolean, p_ip_hash text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  c app.churches; v jsonb; v_id uuid; v_nasc date; v_d jsonb; v_to text[];
  v_nome text := btrim(regexp_replace(coalesce(p->>'nome', ''), '\s+', ' ', 'g'));
  v_fone text := regexp_replace(coalesce(p->>'fone', ''), '\D', '', 'g');
  v_cep text := regexp_replace(coalesce(p->>'cep', ''), '\D', '', 'g');
  t jsonb;
begin
  select * into c from app.churches where slug = lower(btrim(coalesce(p_slug, ''))) and status = 'active';
  v := case when c.id is null then '{}'::jsonb else private.v39_pub_cfg(c.id) end;
  if c.id is null or coalesce((v->>'ativa')::boolean, false) is not true or coalesce((v->>'membro')::boolean, true) is not true then
    return jsonb_build_object('ok', false, 'erro', 'Esta página não está recebendo pedidos.');
  end if;
  -- só os campos da ficha, todos como texto e com limite
  select coalesce(jsonb_object_agg(k, left(btrim(p->>k), m)) filter (where btrim(coalesce(p->>k, '')) <> ''), '{}'::jsonb) into t
    from (values ('apelido',60),('nasc',10),('sexo',10),('endereco',120),('numero',12),('complemento',60),('bairro',80),('cidade',80),
                 ('canal',30),('canalOutro',80),('frequentaIgreja',3),('igrejaQual',80),('aceitaVisita',3),('conv',80),('obs',500)) x(k, m);
  begin
    if coalesce(t->>'nasc', '') ~ '^\d{4}-\d{2}-\d{2}$' then v_nasc := (t->>'nasc')::date; end if;
  exception when others then v_nasc := null; end;
  if length(v_nome) not between 2 and 80 or position(' ' in v_nome) = 0 then return jsonb_build_object('ok', false, 'erro', 'Informe nome e sobrenome.'); end if;
  if length(v_fone) not between 10 and 13 then return jsonb_build_object('ok', false, 'erro', 'Informe o celular com DDD.'); end if;
  if v_nasc is null or v_nasc < date '1900-01-01' or v_nasc > current_date then return jsonb_build_object('ok', false, 'erro', 'Informe a data de nascimento.'); end if;
  if v_nasc > current_date - interval '18 years' then return jsonb_build_object('ok', false, 'erro', 'Para menores de 18 anos, o responsável deve falar com a secretaria.'); end if;
  if coalesce(t->>'sexo', '') not in ('Masculino', 'Feminino') then return jsonb_build_object('ok', false, 'erro', 'Informe o sexo.'); end if;
  if coalesce(t->>'bairro', '') = '' or coalesce(t->>'cidade', '') = '' then return jsonb_build_object('ok', false, 'erro', 'Informe o bairro e a cidade.'); end if;
  if v_cep <> '' and length(v_cep) <> 8 then return jsonb_build_object('ok', false, 'erro', 'Confira o CEP.'); end if;
  if t->>'aceitaVisita' = 'Sim' and (coalesce(t->>'endereco', '') = '' or coalesce(t->>'numero', '') = '') then
    return jsonb_build_object('ok', false, 'erro', 'Para receber visita, informe a rua e o número (sem número, escreva S/N).');
  end if;
  if p_aceite is not true then return jsonb_build_object('ok', false, 'erro', 'Marque a autorização para continuar.'); end if;
  if v_cep <> '' then t := t || jsonb_build_object('cep', left(v_cep, 5) || '-' || right(v_cep, 3)); end if;
  v_d := t;

  perform pg_advisory_xact_lock(hashtext('public_request:' || c.id::text));
  if exists (select 1 from app.public_requests where church_id = c.id and phone = v_fone and kind = 'membro' and lower(name) = lower(v_nome)
              and status in ('novo', 'contatado') and created_at > now() - interval '30 days') then
    return jsonb_build_object('ok', true);
  end if;
  if (select count(*) from app.public_requests where church_id = c.id and phone = v_fone and created_at > now() - interval '24 hours') >= 3
     or (select count(*) from app.public_requests where church_id = c.id and created_at > now() - interval '24 hours') >= 60
     or (p_ip_hash is not null and (select count(*) from app.public_requests where church_id = c.id and ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 15) then
    return jsonb_build_object('ok', false, 'erro', 'Muitos pedidos agora. Tente mais tarde ou fale com alguém da igreja.');
  end if;
  insert into app.public_requests (church_id, kind, name, phone, birth_date, district, details, ip_hash, consent_version)
  values (c.id, 'membro', v_nome, v_fone, v_nasc, t->>'bairro', v_d, left(p_ip_hash, 64), 'membro-2') returning id into v_id;

  -- aviso para a secretaria; se a igreja não tiver, pastor e Master
  foreach v_to slice 1 in array array[array['secretary', ''], array['pastor', 'master']] loop
    insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
    select distinct c.id, cua.user_account_id, 'membro_pedido', 'Cadastro para aprovar', v_nome || ' preencheu a ficha para ser membro. Abra o aviso no app para conferir e aprovar.', 'public_request', v_id, 'high', 'unread', '{}'::jsonb
      from app.church_user_access cua
      join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
      join app.user_profile_assignments a on a.church_user_access_id = cua.id and a.valid_from <= now() and (a.valid_until is null or a.valid_until > now())
      join app.access_profiles pf on pf.id = a.profile_id and pf.code = any (v_to)
     where cua.church_id = c.id and cua.status = 'active';
    exit when found;
  end loop;
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.v39_public_requests_list(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id();
begin
  if v_me is null or app.current_church_user_access_id(p_church_id) is null then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object('ok', true, 'itens', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'tipo', r.kind, 'gc', g.name, 'nome', r.name, 'celular', r.phone, 'nasc', r.birth_date, 'bairro', r.district, 'ficha', r.details, 'situacao', r.status, 'nota', r.note, 'em', r.created_at)
             order by (r.status = 'novo') desc, r.created_at desc)
      from (select * from app.public_requests where church_id = p_church_id and private.v39_pub_ve(p_church_id, kind, growth_group_id, v_me)
             order by (status = 'novo') desc, created_at desc limit 100) r
      left join app.growth_groups g on g.id = r.growth_group_id), '[]'::jsonb));
end $f$;

create or replace function app.v39_public_member_approve(p_church_id uuid, p_id uuid, p_tipo text default 'Membro', p_confirma boolean default false) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_pub_need(p_church_id, array['master','pastor','secretary']); r app.public_requests; v_p jsonb; v_r jsonb; v_pid uuid;
begin
  select * into r from app.public_requests where id = p_id and church_id = p_church_id and kind = 'membro' for update;
  if r.id is null or r.status not in ('novo', 'contatado') then perform app.raise_domain_error('PEDIDO_SITUACAO', 'Este pedido nao esta aguardando aprovacao'); end if;
  if p_tipo not in ('Membro', 'Visitante') then perform app.raise_domain_error('PEDIDO_SITUACAO', 'Situacao invalida'); end if;
  v_p := coalesce(r.details, '{}'::jsonb) || jsonb_build_object('nome', r.name, 'fone', r.phone, 'nasc', coalesce(r.birth_date::text, ''),
         'bairro', coalesce(r.details->>'bairro', r.district, ''), 'tipo', p_tipo, 'status', case when p_tipo = 'Membro' then 'Ativo' else 'Em visita' end,
         'confirmaNovaPessoa', case when p_confirma then 'true' else '' end);
  v_r := app.v39_save_person(p_church_id, v_p);
  v_pid := (v_r->>'id')::uuid;
  perform app.v39_person_consent_set(p_church_id, v_pid, 'Sim');
  -- os dados agora estão no cadastro da pessoa: o pedido não guarda a ficha em duplicidade
  update app.public_requests set status = 'cadastrado', person_id = v_pid, details = null, handled_at = now(), handled_by_user_account_id = v_me where id = r.id;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source)
  values (p_church_id, v_me, 'public_member_approved', 'app', 'public_requests', r.id::text, 'status_change', 'personal', 'success', 'rpc');
  return jsonb_build_object('ok', true, 'pessoaId', v_pid);
end $f$;

create or replace function private.v39_pub_limpar() returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_ids uuid[];
begin
  with alvo as (
    update app.public_requests
       set name = 'Removido', phone = '0000000000', district = null, birth_date = null, details = null, ip_hash = null, note = null
     where created_at < now() - interval '6 months' and phone <> '0000000000'
    returning id)
  select array_agg(id) into v_ids from alvo;
  if v_ids is null then return 0; end if;
  update app.notifications set body = 'Pedido antigo: os dados foram removidos.'
   where source_type = 'public_request' and source_id = any(v_ids);
  return cardinality(v_ids);
end $f$;

revoke all on function private.v39_pub_limpar() from public, anon, authenticated;
revoke all on function app.edge_public_member_full(text, jsonb, boolean, text), app.v39_public_member_approve(uuid, uuid, text, boolean), app.v39_public_requests_list(uuid) from public, anon, authenticated;
grant execute on function app.edge_public_member_full(text, jsonb, boolean, text) to service_role;
grant execute on function app.v39_public_member_approve(uuid, uuid, text, boolean), app.v39_public_requests_list(uuid) to authenticated;

do $t$
declare
  v_ch uuid := gen_random_uuid(); v_s text; a uuid[] := array[gen_random_uuid(), gen_random_uuid()]; u uuid[] := '{}'; v_p uuid; v_u uuid; v_c uuid; i int; v_req uuid; r jsonb; v_res text := '';
  f jsonb := '{"nome":"Maria Teste","fone":"(16) 99999-0000","nasc":"1990-01-01","sexo":"Feminino","cep":"15990000","endereco":"Rua A","numero":"10","bairro":"Centro","cidade":"Matao/SP","canal":"Convite de membros","aceitaVisita":"Sim","frequentaIgreja":"Sim","igrejaQual":"Outra","conv":"Joao","obs":"teste","tipo":"Master","gcId":"x"}';
begin
  v_s := 'teste-mf-' || left(v_ch::text, 8);
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste MF', v_s);
  for i in 1..2 loop
    insert into auth.users (id, email) values (a[i], 'mf' || i || '-' || left(a[i]::text, 8) || '@teste.invalid');
    insert into app.people (full_name) values ('Ficticio MF ' || i) returning id into v_p;
    insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (a[i], v_p, 'active', now(), 'mf' || i || left(a[i]::text, 8)) returning id into v_u;
    u := u || v_u;
    insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u, 'active', now() - interval '1 day', now() - interval '1 day', u[1]) returning id into v_c;
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from)
    select v_c, p.id, true, now() - interval '1 day' from app.access_profiles p where p.code = (array['secretary','pastor'])[i] and p.is_active;
  end loop;
  insert into app.church_settings (church_id, setting_key, setting_value) values (v_ch, 'public.page', '{"ativa":true}');
  if (app.edge_public_member_full(v_s, f - 'sexo', true)->>'ok')::boolean
     or (app.edge_public_member_full(v_s, f - 'numero', true)->>'ok')::boolean
     or (app.edge_public_member_full(v_s, f || '{"nasc":"2020-01-01"}', true)->>'ok')::boolean
     or (app.edge_public_member_full(v_s, f || '{"nasc":"1990-13-45"}', true)->>'ok')::boolean
     or (app.edge_public_member_full(v_s, f, false)->>'ok')::boolean then raise exception 'FALHOU T1'; end if;
  v_res := v_res || 'T1 validacoes; ';
  r := app.edge_public_member_full(v_s, f, true, 'x');
  perform app.edge_public_member_full(v_s, f, true, 'x');
  if not (r->>'ok')::boolean or (select count(*) from app.public_requests where church_id = v_ch) <> 1
     or (select count(*) from app.notifications where church_id = v_ch) <> 1
     or (select user_account_id from app.notifications where church_id = v_ch) <> u[1]
     or (select body from app.notifications where church_id = v_ch) like '%999990000%'
     or (select details ? 'gcId' or details ? 'tipo' from app.public_requests where church_id = v_ch) then raise exception 'FALHOU T2: %', r; end if;
  v_res := v_res || 'T2 so campos da ficha, avisa so a secretaria; ';
  select id into v_req from app.public_requests where church_id = v_ch;
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a[1]::text, true);
  if app.v39_public_requests_list(v_ch)->'itens'->0->'ficha'->>'endereco' <> 'Rua A' then raise exception 'FALHOU T3'; end if;
  r := app.v39_public_member_approve(v_ch, v_req, 'Membro');
  if not exists (select 1 from app.public_requests where id = v_req and status = 'cadastrado' and person_id = (r->>'pessoaId')::uuid and details is null)
     or not exists (select 1 from app.church_people where church_id = v_ch and person_id = (r->>'pessoaId')::uuid and status = 'active' and accepts_home_visit and invited_by_text = 'Joao')
     or not exists (select 1 from app.people where id = (r->>'pessoaId')::uuid and full_name = 'Maria Teste' and birth_date = '1990-01-01')
     or not exists (select 1 from app.person_addresses where person_id = (r->>'pessoaId')::uuid and street = 'Rua A' and district = 'Centro')
     or not exists (select 1 from app.person_consents where person_id = (r->>'pessoaId')::uuid and status = 'granted') then raise exception 'FALHOU T4'; end if;
  v_res := v_res || 'T3-4 secretaria aprova e a ficha vai para Pessoas com LGPD; ';
  begin perform app.v39_public_member_approve(v_ch, v_req, 'Membro'); raise exception 'FALHOU T5';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  -- ja cadastrada (mesmo nome e nascimento): o banco recusa a aprovacao; sem nascimento na base: pede confirmacao
  perform app.edge_public_member_full(v_s, f || '{"fone":"16988887777"}', true, 'y');
  select id into v_req from app.public_requests where church_id = v_ch and status = 'novo';
  begin perform app.v39_public_member_approve(v_ch, v_req, 'Membro'); raise exception 'FALHOU T6';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_res := v_res || 'T5 nao aprova duas vezes; T6 ja cadastrada: ' || sqlerrm || '; '; end;
  update app.people set birth_date = null where full_name = 'Maria Teste' and id in (select person_id from app.church_people where church_id = v_ch);
  update app.person_contacts set normalized_value = '16911112222', contact_value = '16911112222' where person_id in (select person_id from app.church_people where church_id = v_ch);
  begin perform app.v39_public_member_approve(v_ch, v_req, 'Membro'); raise exception 'FALHOU T6b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_res := v_res || 'T6b nome igual: ' || sqlerrm || '; '; end;
  perform app.v39_public_member_approve(v_ch, v_req, 'Visitante', true);
  update app.public_requests set created_at = now() - interval '7 months' where id = v_req;
  perform private.v39_pub_limpar();
  if not exists (select 1 from app.public_requests where id = v_req and details is null and phone = '0000000000') then raise exception 'FALHOU T7'; end if;
  if has_function_privilege('anon', 'app.edge_public_member_full(text,jsonb,boolean,text)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_public_member_full(text,jsonb,boolean,text)', 'execute')
     or has_function_privilege('anon', 'app.v39_public_member_approve(uuid,uuid,text,boolean)', 'execute') then raise exception 'FALHOU T8'; end if;
  v_res := v_res || 'T7-8 limpeza e grants';
  raise exception 'TESTE PUBLICO_5 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
