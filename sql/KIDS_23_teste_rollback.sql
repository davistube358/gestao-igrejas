-- KIDS_23 TESTE COM ROLLBACK: cole inteiro; termina em excecao e nada fica gravado.
-- KIDS_23: o responsavel confirma autorizacao e foto por um link pessoal (QR code ou WhatsApp).
-- Do codigo so fica o hash. A foto enviada fica em area temporaria ate a equipe conferir.
create table if not exists app.kids_confirm_links (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  guardian_person_id uuid not null references app.people(id),
  token_hash text not null unique,
  channel text not null check (channel in ('presencial','whatsapp')),
  status text not null default 'open' check (status in ('open','sent','approved','rejected','canceled','blocked')),
  items jsonb not null,
  photos jsonb,
  attempts int not null default 0,
  expires_at timestamptz not null,
  created_by_user_account_id uuid not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  closed_by_user_account_id uuid,
  closed_at timestamptz
);
create index if not exists kids_confirm_links_resp on app.kids_confirm_links (church_id, guardian_person_id, created_at desc);
alter table app.kids_confirm_links enable row level security;
revoke all on app.kids_confirm_links from public, anon, authenticated;

-- o que falta para o adulto e, se for responsavel, para as criancas dele
create or replace function private.v39_kids_link_items(p_church uuid, p_guardian uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  with fam as (
    select m.family_id, m.role from app.family_members m join app.families f on f.id = m.family_id and f.status = 'active'
     where m.church_id = p_church and m.person_id = p_guardian and m.status = 'active' and m.role <> 'crianca'),
  alvo as (
    select p_guardian as pid, 'voce'::text as quem where exists (select 1 from fam)
    union
    select c.person_id, 'crianca' from fam join app.family_members c on c.family_id = fam.family_id and c.status = 'active' and c.role = 'crianca'
     where fam.role = 'responsavel'),
  falta as (
    select a.pid, a.quem, coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) as nome,
           not private.v39_kids_has_consent(p_church, a.pid) as aut,
           not coalesce(private.v39_kids_foto_em(a.pid) > now() - interval '12 months', false) as foto
      from alvo a join app.people p on p.id = a.pid)
  select jsonb_agg(jsonb_build_object('pessoa', pid, 'nome', nome, 'quem', quem, 'autorizacao', aut, 'foto', foto) order by quem, nome)
    from falta where aut or foto
$f$;
revoke all on function private.v39_kids_link_items(uuid, uuid) from public, anon, authenticated;

create or replace function private.v39_kids_link_nasc(p_church uuid, p_guardian uuid, p_nasc date)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app' as $f$
  select exists (select 1 from app.family_members m
                   join app.families f on f.id = m.family_id and f.status = 'active'
                   join app.family_members c on c.family_id = m.family_id and c.status = 'active' and c.role = 'crianca'
                   join app.people p on p.id = c.person_id
                  where m.church_id = p_church and m.person_id = p_guardian and m.status = 'active' and m.role <> 'crianca'
                    and p.birth_date is not null and (p_nasc is null or p.birth_date = p_nasc))
$f$;
revoke all on function private.v39_kids_link_nasc(uuid, uuid, date) from public, anon, authenticated;

create or replace function app.v39_kids_link_create(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId', '')::uuid; m app.ministries;
  v_g uuid := nullif(p->>'responsavelId', '')::uuid; v_canal text := case when p->>'canal' = 'whatsapp' then 'whatsapp' else 'presencial' end;
  v_items jsonb; v_tok text; v_id uuid; v_exp timestamptz;
begin
  m := private.v39_kids_need(p_church_id, v_min, 'kids.consent');
  if v_g is null or not exists (select 1 from app.family_members a join app.families f on f.id = a.family_id and f.status = 'active'
                                 where a.church_id = p_church_id and a.person_id = v_g and a.status = 'active' and a.role <> 'crianca') then
    perform app.raise_domain_error('KIDS_PERSON_NOT_IN_FAMILY', 'Pessoa nao esta em familia do Kids'); end if;
  if not private.v39_kids_link_nasc(p_church_id, v_g, null) then
    perform app.raise_domain_error('KIDS_BIRTH_REQUIRED', 'Informe a data de nascimento da crianca'); end if;
  v_items := private.v39_kids_link_items(p_church_id, v_g);
  if v_items is null then perform app.raise_domain_error('KIDS_LINK_NOTHING', 'Nao ha nada para atualizar'); end if;
  update app.kids_confirm_links set status = 'canceled', photos = null, closed_at = now(), closed_by_user_account_id = v_me
   where church_id = p_church_id and guardian_person_id = v_g and status in ('open','sent');
  v_tok := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  v_exp := now() + case when v_canal = 'whatsapp' then interval '7 days' else interval '15 minutes' end;
  insert into app.kids_confirm_links (church_id, ministry_id, guardian_person_id, token_hash, channel, items, expires_at, created_by_user_account_id)
  values (p_church_id, v_min, v_g, encode(sha256(convert_to(v_tok, 'UTF8')), 'hex'), v_canal, v_items, v_exp, v_me) returning id into v_id;
  perform private.v39_kids_audit(p_church_id, 'privacy', 'kids_link_created', 'kids_confirm_links', v_id, v_g, 'personal', null, jsonb_build_object('canal', v_canal));
  return jsonb_build_object('ok', true, 'id', v_id, 'token', v_tok, 'expiraEm', v_exp);
end $f$;

-- links em aberto ou aguardando conferencia dos adultos pedidos (a foto so vem quando ja foi enviada)
create or replace function app.v39_kids_link_list(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare m app.ministries; r jsonb;
begin
  m := private.v39_kids_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'kids.consent');
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', l.id, 'responsavelId', l.guardian_person_id, 'nome', coalesce(nullif(btrim(g.preferred_name), ''), split_part(g.full_name, ' ', 1)),
           'status', l.status, 'expiraEm', l.expires_at, 'enviadoEm', l.sent_at,
           'itens', (select jsonb_agg(jsonb_build_object('nome', t.v->>'nome', 'quem', t.v->>'quem', 'autorizacao', (t.v->>'autorizacao')::boolean,
                                        'foto', (t.v->>'foto')::boolean, 'pessoaId', t.v->>'pessoa', 'imagem', l.photos->>((t.n - 1)::text)) order by t.n)
                       from jsonb_array_elements(l.items) with ordinality t(v, n))) order by l.created_at desc), '[]'::jsonb)
    into r
    from app.kids_confirm_links l join app.people g on g.id = l.guardian_person_id
   where l.church_id = p_church_id
     and l.guardian_person_id in (select x::uuid from jsonb_array_elements_text(coalesce(p->'pessoas', '[]'::jsonb)) x)
     and (l.status = 'sent' or (l.status = 'open' and l.expires_at > now()));
  return r;
end $f$;

create or replace function app.v39_kids_link_close(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId', '')::uuid; m app.ministries;
  v_acao text := p->>'acao'; l app.kids_confirm_links; it jsonb; n int := 0; r jsonb; v_fotos jsonb := '[]'::jsonb; v_pes uuid;
begin
  m := private.v39_kids_need(p_church_id, v_min, 'kids.consent');
  select * into l from app.kids_confirm_links where id = nullif(p->>'id', '')::uuid and church_id = p_church_id for update;
  if l.id is null or l.status not in ('open','sent') then perform app.raise_domain_error('KIDS_LINK_CLOSED', 'Este link ja foi encerrado'); end if;
  if v_acao = 'cancelar' or (v_acao = 'recusar' and l.status = 'sent') then
    update app.kids_confirm_links set status = case when v_acao = 'recusar' then 'rejected' else 'canceled' end, photos = null, closed_at = now(), closed_by_user_account_id = v_me where id = l.id;
  elsif v_acao = 'autorizar' and l.status = 'sent' then
    for it in select value from jsonb_array_elements(l.items) loop
      v_pes := (it->>'pessoa')::uuid;
      if (it->>'autorizacao')::boolean and not private.v39_kids_has_consent(p_church_id, v_pes) then
        r := app.v39_kids_consent_set(p_church_id, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_pes,
               'autorizadoPorId', case when it->>'quem' = 'crianca' then l.guardian_person_id end));
        update app.person_consents set collection_channel = 'qr_code', evidence_reference = 'kids_confirm_link:' || l.id where id = (r->>'id')::uuid;
      end if;
      if (it->>'foto')::boolean then v_fotos := v_fotos || jsonb_build_array(jsonb_build_object('pessoaId', v_pes, 'imagem', l.photos->>(n::text))); end if;
      n := n + 1;
    end loop;
  elsif v_acao = 'concluir' and l.status = 'sent' then
    if exists (select 1 from jsonb_array_elements(l.items) x
                where ((x->>'foto')::boolean and not coalesce(private.v39_kids_foto_em((x->>'pessoa')::uuid) >= l.sent_at, false))
                   or ((x->>'autorizacao')::boolean and not private.v39_kids_has_consent(p_church_id, (x->>'pessoa')::uuid))) then
      perform app.raise_domain_error('KIDS_LINK_PENDING', 'Ainda falta salvar a foto ou a autorizacao'); end if;
    update app.kids_confirm_links set status = 'approved', photos = null, closed_at = now(), closed_by_user_account_id = v_me where id = l.id;
  else
    perform app.raise_domain_error('KIDS_LINK_STATE', 'Acao nao permitida neste momento');
  end if;
  perform private.v39_kids_audit(p_church_id, 'privacy', 'kids_link_' || v_acao, 'kids_confirm_links', l.id, l.guardian_person_id, 'personal', null, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'fotos', v_fotos);
end $f$;

revoke all on function app.v39_kids_link_create(uuid, jsonb), app.v39_kids_link_list(uuid, jsonb), app.v39_kids_link_close(uuid, jsonb) from public, anon;
grant execute on function app.v39_kids_link_create(uuid, jsonb), app.v39_kids_link_list(uuid, jsonb), app.v39_kids_link_close(uuid, jsonb) to authenticated;

-- pagina publica (so a Edge, com service_role). Erro vira retorno: excecao desfaria a contagem de tentativas.
create or replace function app.edge_kids_link_open(p_token text, p_nasc date)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare l app.kids_confirm_links;
begin
  select * into l from app.kids_confirm_links where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') for update;
  if l.id is null or l.status <> 'open' or l.expires_at <= now() then return jsonb_build_object('ok', false, 'motivo', 'invalido'); end if;
  if p_nasc is null or not private.v39_kids_link_nasc(l.church_id, l.guardian_person_id, p_nasc) then
    update app.kids_confirm_links set attempts = attempts + 1, status = case when attempts + 1 >= 5 then 'blocked' else status end where id = l.id;
    return jsonb_build_object('ok', false, 'motivo', case when l.attempts + 1 >= 5 then 'invalido' else 'data' end, 'restam', greatest(0, 4 - l.attempts));
  end if;
  return jsonb_build_object('ok', true,
    'igreja', (select c.name from app.churches c where c.id = l.church_id),
    'nome', (select coalesce(nullif(btrim(g.preferred_name), ''), split_part(g.full_name, ' ', 1)) from app.people g where g.id = l.guardian_person_id),
    'itens', (select jsonb_agg(t.v - 'pessoa' order by t.n) from jsonb_array_elements(l.items) with ordinality t(v, n)));
end $f$;

create or replace function app.edge_kids_link_send(p_token text, p_nasc date, p_aceite boolean, p_fotos jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare r jsonb; l app.kids_confirm_links; it jsonb; n int := 0; v text; v_fotos jsonb := '{}'::jsonb;
begin
  r := app.edge_kids_link_open(p_token, p_nasc);
  if not (r->>'ok')::boolean then return r; end if;
  select * into l from app.kids_confirm_links where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') for update;
  for it in select value from jsonb_array_elements(l.items) loop
    if (it->>'autorizacao')::boolean and not coalesce(p_aceite, false) then return jsonb_build_object('ok', false, 'motivo', 'aceite'); end if;
    if (it->>'foto')::boolean then
      v := p_fotos->>(n::text);
      if v is null or v !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' or length(v) > 1500000 then return jsonb_build_object('ok', false, 'motivo', 'foto'); end if;
      v_fotos := v_fotos || jsonb_build_object(n::text, v);
    end if;
    n := n + 1;
  end loop;
  update app.kids_confirm_links set status = 'sent', sent_at = now(), photos = v_fotos where id = l.id;
  return jsonb_build_object('ok', true);
end $f$;

revoke all on function app.edge_kids_link_open(text, date), app.edge_kids_link_send(text, date, boolean, jsonb) from public, anon, authenticated;
grant execute on function app.edge_kids_link_open(text, date), app.edge_kids_link_send(text, date, boolean, jsonb) to service_role;

do $t$
declare c uuid := 'dec0de00-0000-4000-8000-000000000001'; v_adm uuid; v_sub text; u record; v_min uuid; v_fam uuid; v_kid uuid; v_dad uuid; r jsonb; tok text; v_id uuid; v_repo uuid; f1 uuid; img text := 'data:image/jpeg;base64,AAAA'; i int;
begin
  for u in select ua.id, ua.auth_user_id from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active' where ua.status = 'active' and ua.auth_user_id is not null loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.auth_user_id, 'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u.auth_user_id::text, true);
    if app.has_permission('ministries.manage', c) then v_adm := u.id; v_sub := u.auth_user_id::text; exit; end if;
  end loop;
  select id into v_min from app.ministries where church_id = c and kind = 'kids' and status = 'active' limit 1;
  insert into app.people (full_name, birth_date) values ('TESTE Ana QR', date '2021-03-10') returning id into v_kid;
  insert into app.people (full_name) values ('TESTE Carla QR') returning id into v_dad;
  insert into app.families (church_id, name) values (c, 'TESTE qr') returning id into v_fam;
  insert into app.family_members (church_id, family_id, person_id, role) values (c, v_fam, v_kid, 'crianca'), (c, v_fam, v_dad, 'responsavel');

  r := app.v39_kids_link_create(c, jsonb_build_object('ministerioId', v_min, 'responsavelId', v_dad));
  tok := r->>'token'; v_id := (r->>'id')::uuid;
  if length(tok) <> 64 or exists (select 1 from app.kids_confirm_links where token_hash = tok) then raise exception 'T1 codigo gravado em claro'; end if;
  r := app.edge_kids_link_open(tok, date '2000-01-01');
  if r->>'motivo' <> 'data' or (r->>'restam')::int <> 4 then raise exception 'T2 %', r; end if;
  r := app.edge_kids_link_open(tok, date '2021-03-10');
  if not (r->>'ok')::boolean or jsonb_array_length(r->'itens') <> 2 or r::text like '%' || v_kid || '%' then raise exception 'T3 %', r; end if;
  r := app.edge_kids_link_send(tok, date '2021-03-10', false, jsonb_build_object('0', img, '1', img));
  if r->>'motivo' <> 'aceite' then raise exception 'T4 %', r; end if;
  r := app.edge_kids_link_send(tok, date '2021-03-10', true, jsonb_build_object('0', img));
  if r->>'motivo' <> 'foto' then raise exception 'T5 %', r; end if;
  r := app.edge_kids_link_send(tok, date '2021-03-10', true, jsonb_build_object('0', img, '1', img));
  if not (r->>'ok')::boolean then raise exception 'T6 %', r; end if;
  if (app.edge_kids_link_open(tok, date '2021-03-10'))->>'motivo' <> 'invalido' then raise exception 'T7 link reaberto'; end if;
  if private.v39_kids_has_consent(c, v_kid) then raise exception 'T8 autorizou antes da conferencia'; end if;
  r := app.v39_kids_link_list(c, jsonb_build_object('ministerioId', v_min, 'pessoas', jsonb_build_array(v_dad)));
  if r->0->>'status' <> 'sent' or r->0->'itens'->0->>'imagem' is null then raise exception 'T9 %', r; end if;
  r := app.v39_kids_link_close(c, jsonb_build_object('ministerioId', v_min, 'id', v_id, 'acao', 'autorizar'));
  if jsonb_array_length(r->'fotos') <> 2 or not private.v39_kids_has_consent(c, v_kid) or not private.v39_kids_has_consent(c, v_dad) then raise exception 'T10 %', r; end if;
  if (select count(*) from app.person_consents where person_id in (v_kid, v_dad) and collection_channel = 'qr_code' and granted_by_person_id = v_dad) <> 2 then raise exception 'T11 canal/quem autorizou'; end if;
  begin perform app.v39_kids_link_close(c, jsonb_build_object('ministerioId', v_min, 'id', v_id, 'acao', 'concluir')); raise exception 'T12 concluiu sem foto';
  exception when others then if sqlerrm like 'T12%' then raise; end if; if sqlerrm not like '%KIDS_LINK_PENDING%' then raise exception 'T12 erro: %', sqlerrm; end if; end;
  insert into app.file_repositories (church_id, code, name) values (c, 'teste-kids23', 'TESTE') returning id into v_repo;
  for i in 1..2 loop
    insert into app.files (church_id, repository_id, file_category, original_file_name, current_file_name, created_at) values (c, v_repo, 'photo', i || '.jpg', 'q' || i || '.jpg', clock_timestamp()) returning id into f1;
    update app.people set photo_file_id = f1 where id = case when i = 1 then v_kid else v_dad end;
  end loop;
  perform app.v39_kids_link_close(c, jsonb_build_object('ministerioId', v_min, 'id', v_id, 'acao', 'concluir'));
  if exists (select 1 from app.kids_confirm_links where id = v_id and (status <> 'approved' or photos is not null)) then raise exception 'T13 nao encerrou'; end if;
  begin perform app.v39_kids_link_create(c, jsonb_build_object('ministerioId', v_min, 'responsavelId', v_dad)); raise exception 'T14 gerou link sem pendencia';
  exception when others then if sqlerrm like 'T14%' then raise; end if; if sqlerrm not like '%KIDS_LINK_NOTHING%' then raise exception 'T14 erro: %', sqlerrm; end if; end;
  update app.people set photo_file_id = null where id = v_kid;
  r := app.v39_kids_link_create(c, jsonb_build_object('ministerioId', v_min, 'responsavelId', v_dad)); tok := r->>'token';
  for i in 1..5 loop r := app.edge_kids_link_open(tok, date '2000-01-01'); end loop;
  if r->>'motivo' <> 'invalido' or (app.edge_kids_link_open(tok, date '2021-03-10'))->>'motivo' <> 'invalido' then raise exception 'T15 nao bloqueou'; end if;
  r := app.v39_kids_link_create(c, jsonb_build_object('ministerioId', v_min, 'responsavelId', v_dad)); tok := r->>'token';
  update app.kids_confirm_links set expires_at = now() - interval '1 second' where id = (r->>'id')::uuid;
  if (app.edge_kids_link_open(tok, date '2021-03-10'))->>'motivo' <> 'invalido' then raise exception 'T16 vencido abriu'; end if;
  if has_function_privilege('anon', 'app.edge_kids_link_open(text,date)', 'execute') or has_function_privilege('authenticated', 'app.edge_kids_link_send(text,date,boolean,jsonb)', 'execute')
     or has_table_privilege('authenticated', 'app.kids_confirm_links', 'select') then raise exception 'T17 permissao aberta'; end if;
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  begin perform app.v39_kids_link_create(c, jsonb_build_object('ministerioId', v_min, 'responsavelId', v_dad)); raise exception 'T18 sem login gerou link';
  exception when others then if sqlerrm like 'T18%' then raise; end if; end;
  raise exception 'TESTE KIDS_23 CONCLUIDO (nada foi gravado): T1-T18 ok';
end $t$;
