-- =====================================================================
-- EMAIL_CADASTRO_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   T1 situação do e-mail: master vê o pedido como não confirmado
--   T2 aprovar com e-mail não confirmado -> EMAIL_NOT_CONFIRMED (pela função oficial approve_access_request)
--   T3 e-mail confirmado -> situação muda para confirmado
--   T4 aprovar -> aprovado e 1 e-mail access_approved na fila, com o usuário e o nome no texto
--   T5 aprovar de novo -> ACCESS_REQUEST_NOT_PENDING; continua 1 e-mail (idempotente)
--   T6 permissão: sem login e discípulo não leem a situação dos e-mails
--   T7 fila da Edge: claim pega o e-mail (processing); mark 'sent' grava; marcar de novo não muda
--   T8 grants: claim/mark só service_role; situação só authenticated
--   T9 REVERTER: gatilhos e funções saem
-- =====================================================================
begin;
-- APLICAR (identico ao _aplicar, sem begin/commit)
-- EMAIL1-BODY-BEGIN
do $g$
begin
  if to_regprocedure('app.v39_access_requests_email_status(uuid)') is not null then
    raise exception 'EMAIL_CADASTRO_1 ABORTADO: ja aplicado (app.v39_access_requests_email_status existe). Nada foi alterado.';
  end if;
end $g$;

-- 1) aprovação só com e-mail confirmado
create function private.v39_access_email_guard() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and new.requested_auth_user_id is not null then
    if exists (select 1 from auth.users u where u.id = new.requested_auth_user_id and u.email_confirmed_at is null) then
      perform app.raise_domain_error('EMAIL_NOT_CONFIRMED', 'A pessoa ainda nao confirmou o e-mail do cadastro');
    end if;
  end if;
  return new;
end $f$;
revoke all on function private.v39_access_email_guard() from public, anon, authenticated;

create trigger access_requests_email_guard
  before update of status on app.access_requests
  for each row execute function private.v39_access_email_guard();

-- 2) e-mail de acesso liberado (fila)
create function private.v39_access_approved_mail() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
declare v_mail text; v_nome text; v_igreja text; v_user text;
begin
  if new.status <> 'approved' or old.status = 'approved' then return new; end if;
  begin
    select nullif(lower(btrim(u.email::text)), '') into v_mail from auth.users u where u.id = new.requested_auth_user_id;
    v_mail := coalesce(v_mail, nullif(lower(btrim(new.email)), ''));
    if v_mail is null or v_mail like '%@anonimizado.invalid' then return new; end if;
    select split_part(coalesce(nullif(btrim(p.preferred_name), ''), p.full_name, ''), ' ', 1) into v_nome from app.people p where p.id = new.person_id;
    select c.name into v_igreja from app.churches c where c.id = new.church_id;
    select ua.username into v_user from app.user_accounts ua where ua.id = new.created_user_account_id;
    v_user := coalesce(v_user, new.requested_username, '');
    insert into app.outbound_messages (church_id, channel_type, recipient_person_id, recipient_address, template_code, subject, body,
                                       source_type, source_id, status, idempotency_key, metadata, created_by_user_account_id)
    values (new.church_id, 'email', new.person_id, v_mail, 'access_approved', 'Seu acesso ao 2Gather foi liberado',
            'Olá' || case when coalesce(v_nome, '') <> '' then ', ' || v_nome else '' end || '!' || E'\n\n' ||
            'Seu cadastro' || coalesce(' na ' || v_igreja, '') || ' foi aprovado pela liderança.' || E'\n\n' ||
            'Usuário: ' || v_user || E'\n' ||
            'Entre em https://2gather.app.br/app/ com o usuário e a senha que você criou no cadastro.' || E'\n\n' ||
            'Se você não pediu este acesso, ignore este e-mail.',
            'access_request', new.id, 'queued', 'access_approved:' || new.id::text,
            jsonb_build_object('nome', coalesce(v_nome, ''), 'igreja', coalesce(v_igreja, ''), 'usuario', v_user),
            new.decided_by_user_account_id)
    on conflict (church_id, idempotency_key) do nothing;
  exception when others then
    raise warning 'EMAIL_CADASTRO_1: e-mail de aprovacao nao enfileirado (pedido %): %', new.id, sqlerrm;
  end;
  return new;
end $f$;
revoke all on function private.v39_access_approved_mail() from public, anon, authenticated;

create trigger access_requests_approved_mail
  after update of status on app.access_requests
  for each row execute function private.v39_access_approved_mail();

-- 3) situação do e-mail dos pedidos em aberto (tela de aprovação)
create function app.v39_access_requests_email_status(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
begin
  if not app.has_permission('access.request.view', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((
    select jsonb_object_agg(r.id::text, (u.email_confirmed_at is not null))
    from app.access_requests r join auth.users u on u.id = r.requested_auth_user_id
    where r.church_id = p_church_id and r.status in ('pending', 'under_review', 'correction_requested')), '{}'::jsonb);
end $f$;
revoke all on function app.v39_access_requests_email_status(uuid) from public, anon;
grant execute on function app.v39_access_requests_email_status(uuid) to authenticated;

-- 4) fila para a Edge auth (somente service_role)
create function app.edge_outbound_claim(p_limit integer default 20) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app'
as $f$
declare v jsonb;
begin
  -- presos em 'processing' há mais de 15 minutos voltam para a fila
  update app.outbound_messages set status = 'queued'
   where channel_type = 'email' and status = 'processing' and queued_at < now() - interval '15 minutes'
     and coalesce((metadata ->> 'claimed_at')::timestamptz, queued_at) < now() - interval '15 minutes';
  with alvo as (
    select m.id from app.outbound_messages m
     where m.channel_type = 'email' and m.status = 'queued'
     order by m.queued_at limit greatest(1, least(coalesce(p_limit, 20), 50))
     for update skip locked
  ), upd as (
    update app.outbound_messages m set status = 'processing', metadata = m.metadata || jsonb_build_object('claimed_at', now())
      from alvo where m.id = alvo.id
    returning m.id, m.recipient_address, m.subject, m.body, m.template_code, m.metadata
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'para', recipient_address, 'assunto', subject, 'texto', body,
                                               'modelo', template_code, 'dados', metadata)), '[]'::jsonb) into v from upd;
  return v;
end $f$;
revoke all on function app.edge_outbound_claim(integer) from public, anon, authenticated;
grant execute on function app.edge_outbound_claim(integer) to service_role;

create function app.edge_outbound_mark(p_id uuid, p_status text, p_provider_id text default null, p_error text default null) returns boolean
language plpgsql security definer set search_path to 'pg_catalog', 'app'
as $f$
declare v_n integer;
begin
  if p_status not in ('sent', 'failed', 'queued') then perform app.raise_domain_error('STATUS_INVALID', 'Status invalido'); end if;
  update app.outbound_messages
     set status = p_status,
         sent_at = case when p_status = 'sent' then now() else null end,
         failed_at = case when p_status = 'failed' then now() else null end,
         failure_reason = case when p_status = 'failed' then left(coalesce(nullif(btrim(p_error), ''), 'erro'), 500)
                               when p_status = 'queued' then left(nullif(btrim(p_error), ''), 500) else null end,
         failure_code = case when p_status = 'sent' then null else failure_code end,
         provider_message_id = coalesce(left(nullif(btrim(p_provider_id), ''), 200), provider_message_id)
   where id = p_id and status = 'processing';
  get diagnostics v_n = row_count;
  return v_n = 1;
end $f$;
revoke all on function app.edge_outbound_mark(uuid, text, text, text) from public, anon, authenticated;
grant execute on function app.edge_outbound_mark(uuid, text, text, text) to service_role;
-- EMAIL1-BODY-END
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_m_au uuid; v_au uuid := gen_random_uuid(); v_p uuid; v_r uuid;
  v_cpf text; v_disc uuid; v_mail text; v_user text; v_res text := ''; v_s text; v_j jsonb; v_n int; v_b boolean; v_msg uuid;
begin
  create function pg_temp.e1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.e1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; return 'OK'; exception when others then return sqlerrm; end $x$;
  create function pg_temp.e1_cpf() returns text language plpgsql as $x$
    declare d int[] := array[]::int[]; s int; i int; v int;
    begin
      for i in 1..9 loop d := d || (floor(random() * 10))::int; end loop;
      s := 0; for i in 1..9 loop s := s + d[i] * (11 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      s := 0; for i in 1..10 loop s := s + d[i] * (12 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      return array_to_string(d, '');
    end $x$;

  select ua.auth_user_id into v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  select id into v_disc from app.access_profiles where code = 'disciple' and church_id is null limit 1;
  if v_m_au is null or v_disc is null then raise exception 'FALHOU pre: sem master ou perfil disciple'; end if;

  -- dados de teste (só nesta transação)
  v_mail := 'teste.email1.' || substr(md5(v_au::text), 1, 8) || '@exemplo.invalid';
  v_user := 'teste.e1.' || substr(md5(v_au::text), 1, 6);
  loop v_cpf := pg_temp.e1_cpf(); exit when app.is_valid_cpf(v_cpf) and not exists (select 1 from app.people where cpf = v_cpf); end loop;
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
  values ('00000000-0000-0000-0000-000000000000', v_au, 'authenticated', 'authenticated', v_mail, null, now(), now(), '{}', '{}');
  insert into app.people (full_name, preferred_name) values ('Teste Email Cadastro', 'Testinho') returning id into v_p;
  insert into app.access_requests (church_id, person_id, email, status, requested_username, requested_auth_user_id)
  values (v_ch, v_p, v_mail, 'pending', v_user, v_au) returning id into v_r;

  -- T1
  perform pg_temp.e1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_access_requests_email_status(v_ch);
  if (v_j ->> v_r::text) is distinct from 'false' then raise exception 'FALHOU T1: esperado false, veio %', v_j ->> v_r::text; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2
  v_s := pg_temp.e1_err(format('app.approve_access_request(%L::uuid, %L::uuid, %L, %L::uuid, null, %L, %L)', v_r, v_p, v_cpf, v_disc, 'member', 'teste EMAIL1'));
  if v_s not like '%EMAIL_NOT_CONFIRMED%' and v_s not like '%confirmou o e-mail%' then raise exception 'FALHOU T2: %', v_s; end if;
  if (select status from app.access_requests where id = v_r) <> 'pending' then raise exception 'FALHOU T2: pedido mudou'; end if;
  v_res := v_res || 'T2 ok (' || left(v_s, 40) || '); ';

  -- T3
  execute 'reset role';
  update auth.users set email_confirmed_at = now() where id = v_au;
  perform pg_temp.e1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_access_requests_email_status(v_ch);
  if (v_j ->> v_r::text) is distinct from 'true' then raise exception 'FALHOU T3: esperado true, veio %', v_j ->> v_r::text; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4
  v_s := pg_temp.e1_err(format('app.approve_access_request(%L::uuid, %L::uuid, %L, %L::uuid, null, %L, %L)', v_r, v_p, v_cpf, v_disc, 'member', 'teste EMAIL1'));
  if v_s <> 'OK' then raise exception 'FALHOU T4 aprovar: %', v_s; end if;
  execute 'reset role';
  if (select status from app.access_requests where id = v_r) <> 'approved' then raise exception 'FALHOU T4: nao aprovou'; end if;
  select count(*) into v_n from app.outbound_messages where source_id = v_r and template_code = 'access_approved' and status = 'queued'
     and recipient_address = v_mail and channel_type = 'email' and body like '%' || v_user || '%' and body like '%Testinho%';
  if v_n <> 1 then raise exception 'FALHOU T4: e-mail na fila = %', v_n; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  perform pg_temp.e1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.e1_err(format('app.approve_access_request(%L::uuid, %L::uuid, %L, %L::uuid, null, %L, %L)', v_r, v_p, v_cpf, v_disc, 'member', 'teste EMAIL1'));
  execute 'reset role';
  if v_s not like '%NOT_PENDING%' and v_s not like '%indisponivel%' then raise exception 'FALHOU T5: %', v_s; end if;
  select count(*) into v_n from app.outbound_messages where source_id = v_r;
  if v_n <> 1 then raise exception 'FALHOU T5: e-mails = %', v_n; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6
  perform pg_temp.e1_as(null); execute 'set local role authenticated';
  v_s := pg_temp.e1_err(format('app.v39_access_requests_email_status(%L::uuid)', v_ch));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T6 sem login: %', v_s; end if;
  perform pg_temp.e1_as(v_au);
  v_s := pg_temp.e1_err(format('app.v39_access_requests_email_status(%L::uuid)', v_ch));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T6 discipulo: %', v_s; end if;
  execute 'reset role';
  v_res := v_res || 'T6 ok; ';

  -- T7
  select id into v_msg from app.outbound_messages where source_id = v_r;
  v_j := app.edge_outbound_claim(50);
  if not exists (select 1 from jsonb_array_elements(v_j) e where e ->> 'id' = v_msg::text and e ->> 'para' = v_mail and e ->> 'modelo' = 'access_approved') then
    raise exception 'FALHOU T7 claim: %', left(v_j::text, 300); end if;
  if (select status from app.outbound_messages where id = v_msg) <> 'processing' then raise exception 'FALHOU T7: nao ficou processing'; end if;
  v_b := app.edge_outbound_mark(v_msg, 'sent', 'prov-teste', null);
  if not v_b or (select status from app.outbound_messages where id = v_msg) <> 'sent' or (select sent_at from app.outbound_messages where id = v_msg) is null then
    raise exception 'FALHOU T7 mark'; end if;
  if app.edge_outbound_mark(v_msg, 'failed', null, 'x') then raise exception 'FALHOU T7: marcou de novo'; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8
  if has_function_privilege('anon', 'app.edge_outbound_claim(integer)', 'execute') or has_function_privilege('authenticated', 'app.edge_outbound_claim(integer)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_outbound_mark(uuid,text,text,text)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_outbound_claim(integer)', 'execute')
     or has_function_privilege('anon', 'app.v39_access_requests_email_status(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_access_requests_email_status(uuid)', 'execute') then
    raise exception 'FALHOU T8 grants'; end if;
  v_res := v_res || 'T8 ok; ';

  -- T9 REVERTER (identico ao _reverter, sem begin/commit)
  execute 'drop trigger if exists access_requests_email_guard on app.access_requests';
  execute 'drop trigger if exists access_requests_approved_mail on app.access_requests';
  execute 'drop function if exists private.v39_access_email_guard()';
  execute 'drop function if exists private.v39_access_approved_mail()';
  execute 'drop function if exists app.v39_access_requests_email_status(uuid)';
  execute 'drop function if exists app.edge_outbound_claim(integer)';
  execute 'drop function if exists app.edge_outbound_mark(uuid, text, text, text)';
  if to_regprocedure('app.v39_access_requests_email_status(uuid)') is not null or to_regprocedure('app.edge_outbound_claim(integer)') is not null
     or exists (select 1 from pg_trigger where tgrelid = 'app.access_requests'::regclass and tgname in ('access_requests_email_guard', 'access_requests_approved_mail')) then
    raise exception 'FALHOU T9 reverter'; end if;
  v_res := v_res || 'T9 ok';

  raise exception 'TESTE EMAIL_CADASTRO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
commit;
