-- =====================================================================
-- EMAIL_CADASTRO_1 · APLICAR
--   1) Aprovação só com e-mail confirmado: gatilho em app.access_requests barra a mudança para 'approved'
--      quando a conta Auth do pedido (requested_auth_user_id) ainda não confirmou o e-mail (EMAIL_NOT_CONFIRMED).
--      Vale para todas as funções que aprovam (approve_access_request, v39_access_approve, v39_access_approve_v2).
--      Pedido sem conta Auth (antigo) não é barrado.
--   2) E-mail de "acesso liberado": ao aprovar, entra uma mensagem na fila app.outbound_messages
--      (template access_approved, idempotente por pedido). Falha ao enfileirar NÃO impede a aprovação.
--   3) app.v39_access_requests_email_status(igreja): {pedido: e-mail confirmado?} dos pedidos em aberto,
--      para a tela de aprovação (mesma permissão da lista: access.request.view).
--   4) Fila para a Edge auth (só service_role): app.edge_outbound_claim(limite) pega e-mails na fila;
--      app.edge_outbound_mark(id, status, ...) grava enviado / falhou / volta para a fila.
--   Nada é apagado. Reverter: EMAIL_CADASTRO_1_reverter.sql (a fila e o histórico ficam).
-- =====================================================================
begin;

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

commit;
