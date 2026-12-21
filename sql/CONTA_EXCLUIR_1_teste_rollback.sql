-- CONTA_EXCLUIR_1 · TESTE: cria, confere e desfaz tudo (o erro final é o esperado)
begin;
-- Exclusão de conta pelo próprio usuário (Apple 5.1.1(v) / Google Play) e cancelamento do 2Gather pela igreja.
-- Nada é apagado: a conta é revogada e a pessoa é anonimizada (prontuário/receita: cadastro restrito, guarda legal).

create table if not exists app.account_deletions (
  id uuid primary key default gen_random_uuid(),
  user_account_id uuid references app.user_accounts(id) on delete restrict,
  person_id uuid references app.people(id) on delete restrict,
  resultado text not null check (resultado in ('anonimizado','restrito','sem_cadastro')),
  requested_at timestamptz not null default now()
);
create table if not exists app.church_cancellations (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on delete restrict,
  requested_by uuid references app.user_accounts(id) on delete restrict,
  requested_at timestamptz not null default now(),
  reason text,
  effective_at timestamptz not null,
  canceled_at timestamptz,
  canceled_by uuid references app.user_accounts(id) on delete restrict,
  executed_at timestamptz
);
create unique index if not exists church_cancellations_aberta on app.church_cancellations (church_id) where canceled_at is null and executed_at is null;
alter table app.account_deletions enable row level security;
alter table app.church_cancellations enable row level security;
revoke all on app.account_deletions, app.church_cancellations from public, anon, authenticated;

create or replace function private.v39_master_ou_pastor(p_account uuid, p_church_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (
    select 1 from app.church_user_access cua
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.access_profiles ap on ap.id = upa.profile_id
     where cua.user_account_id = p_account and cua.church_id = p_church_id and cua.status = 'active'
       and (cua.ended_at is null or cua.ended_at > now())
       and ap.code in ('master','pastor') and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now()))
$f$;

-- igrejas ativas em que a conta é o único Master e ainda não há cancelamento em andamento
create or replace function private.v39_unico_master(p_account uuid)
returns table (church_id uuid, nome text) language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select c.id, c.name from app.churches c
   where c.status = 'active' and private.v32_has_master_profile(p_account, c.id)
     and private.v32_count_other_masters(c.id, p_account) = 0
     and not exists (select 1 from app.church_cancellations x where x.church_id = c.id and x.canceled_at is null and x.executed_at is null)
$f$;

create or replace function private.v39_pessoa_com_saude(p_person uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (select 1 from app.v39_inst_records where patient_person_id = p_person)
      or exists (select 1 from app.institute_clinical_records where patient_person_id = p_person)
      or exists (select 1 from app.institute_health_records where person_id = p_person)
      or exists (select 1 from app.pharmacy_prescriptions where patient_person_id = p_person)
      or exists (select 1 from app.pharmacy_deliveries where patient_person_id = p_person)
$f$;

create or replace function app.v39_account_deletion_preview()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private, auth as $f$
declare ua app.user_accounts%rowtype;
begin
  select * into ua from app.user_accounts where auth_user_id = auth.uid() and status <> 'revoked';
  if ua.id is null then perform app.raise_domain_error('ACCOUNT_NOT_FOUND', 'Conta nao encontrada'); end if;
  return jsonb_build_object(
    'unicoMaster', coalesce((select jsonb_agg(m.nome) from private.v39_unico_master(ua.id) m), '[]'::jsonb),
    'saude', coalesce(private.v39_pessoa_com_saude(ua.person_id), false));
end $f$;

-- só a Edge "auth" (service_role) chama; o auth.uid de quem pediu vem do token conferido por ela
create or replace function app.edge_account_delete(p_auth_user_id uuid, p_confirm text, p_cancelar_igreja boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private, auth as $f$
declare
  ua app.user_accounts%rowtype; m record; c record; v_person uuid; v_nome text; v_code text; v_res text := 'sem_cadastro';
  v_fotos jsonb := '[]'::jsonb;
  c_motivo constant text := 'Conta excluida pelo proprio usuario';
begin
  if p_confirm is distinct from 'EXCLUIR' then perform app.raise_domain_error('CONFIRMATION_REQUIRED', 'Digite EXCLUIR para confirmar'); end if;
  if p_auth_user_id is null then perform app.raise_domain_error('ACCOUNT_NOT_FOUND', 'Conta nao encontrada'); end if;
  select * into ua from app.user_accounts where auth_user_id = p_auth_user_id for update;

  -- pedido de acesso ainda não aprovado (ou só o login): apaga os dados do pedido
  update app.access_requests set email = 'anon-' || left(id::text, 8) || '@anonimizado.invalid', request_notes = null,
         requested_username = null,
         status = case when status in ('pending','under_review','correction_requested') then 'canceled' else status end
   where requested_auth_user_id = p_auth_user_id or (ua.id is not null and created_user_account_id = ua.id);

  if ua.id is null or ua.status = 'revoked' then
    return jsonb_build_object('ok', true, 'resultado', v_res, 'fotos', v_fotos);
  end if;
  v_person := ua.person_id;

  for m in select * from private.v39_unico_master(ua.id) loop
    if not coalesce(p_cancelar_igreja, false) then
      perform app.raise_domain_error('SOLE_MASTER', 'Voce e o unico Master: confirme o cancelamento da igreja ou nomeie outro Master');
    end if;
    insert into app.church_cancellations (church_id, requested_by, reason, effective_at)
    values (m.church_id, ua.id, 'Unico Master excluiu a propria conta', now() + interval '30 days');
  end loop;

  for c in select id, church_id, status from app.church_user_access
            where user_account_id = ua.id and status in ('active','suspended','pending') loop
    update app.church_user_access set status = 'revoked', ended_at = greatest(now(), coalesce(started_at, now())),
           end_reason = c_motivo, updated_by = ua.id where id = c.id;
    update app.user_profile_assignments set valid_until = greatest(now(), valid_from)
     where church_user_access_id = c.id and (valid_until is null or valid_until > now());
    insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id,
                                    previous_status, new_status, reason, metadata)
    values ('revoked', c.church_id, c.id, ua.id, ua.id, c.status, 'revoked', c_motivo, jsonb_build_object('acao', 'conta_excluida_pelo_usuario'));
  end loop;

  update app.user_accounts set status = 'revoked', revoked_at = now(), username = 'anon-' || left(id::text, 8), updated_by = ua.id
   where id = ua.id;
  update app.push_subscriptions set revoked_at = now(), revoke_reason = 'conta excluida', endpoint = 'excluido:' || id, p256dh = '', auth_key = '', user_agent = null
   where user_account_id = ua.id;

  if v_person is not null then
    if private.v39_pessoa_com_saude(v_person) then
      v_res := 'restrito';
      update app.people set status = 'restricted', deactivated_at = coalesce(deactivated_at, now()), updated_by = ua.id
       where id = v_person and anonymized_at is null and status not in ('restricted','merged');
    else
      v_res := 'anonimizado';
      select coalesce(jsonb_agg(jsonb_build_object('igreja', church_id, 'pessoa', v_person)), '[]'::jsonb) into v_fotos
        from (select distinct church_id from app.church_people where person_id = v_person) x;
      select person_code into v_code from app.people where id = v_person;
      v_nome := 'Pessoa anonimizada ' || coalesce(nullif(v_code, ''), left(v_person::text, 8));
      update app.church_people set status = 'closed', ended_at = coalesce(ended_at, now()) where person_id = v_person and ended_at is null;
      update app.files set status = 'archived', archived_at = now()
       where id = (select photo_file_id from app.people where id = v_person) and status in ('pending','active','quarantined','failed');
      update app.people set full_name = v_nome, preferred_name = null, birth_date = null, sex = null, cpf = null, notes = null,
             photo_file_id = null, status = 'restricted', deactivated_at = coalesce(deactivated_at, now()),
             anonymized_at = now(), anonymized_by_user_account_id = ua.id, updated_by = ua.id
       where id = v_person and anonymized_at is null and status <> 'merged';
      update app.person_contacts set contact_value = case when contact_type in ('whatsapp','phone') then '0000000000' else 'anonimizado' end, normalized_value = null, is_primary = false, is_verified = false,
             contact_allowed = false, valid_until = greatest(coalesce(valid_from, now()), now())
       where person_id = v_person;
      update app.person_addresses set postal_code = null, street = null, street_number = null, complement = null, district = null,
             latitude = null, longitude = null, geocoding_source = null, valid_until = greatest(coalesce(valid_from, now()), now())
       where person_id = v_person;
      update app.person_address_gps_points set latitude = null, longitude = null, accuracy_m = null, status = 'descartado',
             discarded_reason = 'conta excluida' where person_id = v_person;
      update app.atend_contacts set person_id = null, link_status = 'unlinked', link_method = null, wa_name = null,
             opted_out_at = coalesce(opted_out_at, now()), opt_out_reason = 'conta excluida',
             phone_digits = '000' || lpad(abs(hashtext(id::text)::bigint)::text, 12, '0'), updated_at = now()
       where person_id = v_person;
    end if;
  end if;

  insert into app.account_deletions (user_account_id, person_id, resultado) values (ua.id, v_person, v_res);
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  select x.church_id, ua.id, 'account_self_deleted', 'app', 'user_accounts', ua.id::text, 'privacy', 'personal', 'success', 'rpc', jsonb_build_object('resultado', v_res)
    from (select distinct church_id from app.church_user_access where user_account_id = ua.id) x;
  return jsonb_build_object('ok', true, 'resultado', v_res, 'fotos', v_fotos);
end $f$;

create or replace function app.v39_church_subscription_status(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private, auth as $f$
declare v_me uuid := private.v39_fin_me(); x app.church_cancellations%rowtype;
begin
  if v_me is null or not private.v39_master_ou_pastor(v_me, p_church_id) then return jsonb_build_object('permitido', false); end if;
  select * into x from app.church_cancellations where church_id = p_church_id and canceled_at is null and executed_at is null;
  return jsonb_build_object('permitido', true, 'igreja', (select name from app.churches where id = p_church_id),
    'agendado', x.id is not null, 'pedidoEm', x.requested_at, 'encerraEm', x.effective_at);
end $f$;

create or replace function app.v39_church_subscription_cancel(p_church_id uuid, p_reason text, p_confirm text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private, auth as $f$
declare v_me uuid := private.v39_fin_me(); v_ate timestamptz := now() + interval '30 days';
begin
  if v_me is null or not private.v39_master_ou_pastor(v_me, p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master ou Pastor');
  end if;
  if p_confirm is distinct from 'CANCELAR' then perform app.raise_domain_error('CONFIRMATION_REQUIRED', 'Digite CANCELAR para confirmar'); end if;
  if exists (select 1 from app.church_cancellations where church_id = p_church_id and canceled_at is null and executed_at is null) then
    perform app.raise_domain_error('ALREADY_SCHEDULED', 'O cancelamento ja esta agendado');
  end if;
  insert into app.church_cancellations (church_id, requested_by, reason, effective_at)
  values (p_church_id, v_me, nullif(left(btrim(coalesce(p_reason, '')), 500), ''), v_ate);
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'church_cancellation_requested', 'app', 'churches', p_church_id::text, 'cancellation', 'personal', 'success', 'rpc', jsonb_build_object('encerraEm', v_ate));
  return jsonb_build_object('ok', true, 'encerraEm', v_ate);
end $f$;

create or replace function app.v39_church_subscription_resume(p_church_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private, auth as $f$
declare v_me uuid := private.v39_fin_me();
begin
  if v_me is null or not private.v39_master_ou_pastor(v_me, p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master ou Pastor');
  end if;
  update app.church_cancellations set canceled_at = now(), canceled_by = v_me
   where church_id = p_church_id and canceled_at is null and executed_at is null;
  if not found then perform app.raise_domain_error('NOT_SCHEDULED', 'Nao ha cancelamento agendado'); end if;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'church_cancellation_reverted', 'app', 'churches', p_church_id::text, 'cancellation', 'personal', 'success', 'rpc', '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$;

-- vencido o prazo: igreja inativa e acessos suspensos (o suporte consegue reativar; nada é apagado)
create or replace function private.v39_church_cancel_apply()
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare x record; v_n integer := 0;
begin
  for x in select * from app.church_cancellations where canceled_at is null and executed_at is null and effective_at <= now() for update loop
    update app.churches set status = 'inactive', deactivated_at = now() where id = x.church_id;
    update app.church_user_access set status = 'suspended', end_reason = 'Igreja cancelou o 2Gather'
     where church_id = x.church_id and status in ('active','pending');
    update app.church_cancellations set executed_at = now() where id = x.id;
    v_n := v_n + 1;
  end loop;
  return v_n;
end $f$;

revoke all on function private.v39_master_ou_pastor(uuid,uuid), private.v39_unico_master(uuid), private.v39_pessoa_com_saude(uuid),
  private.v39_church_cancel_apply() from public, anon, authenticated;
revoke all on function app.v39_account_deletion_preview(), app.edge_account_delete(uuid,text,boolean), app.v39_church_subscription_status(uuid),
  app.v39_church_subscription_cancel(uuid,text,text), app.v39_church_subscription_resume(uuid) from public, anon, authenticated;
grant execute on function app.v39_account_deletion_preview(), app.v39_church_subscription_status(uuid),
  app.v39_church_subscription_cancel(uuid,text,text), app.v39_church_subscription_resume(uuid) to authenticated;
grant execute on function app.edge_account_delete(uuid,text,boolean) to service_role;

select cron.schedule('v39-igreja-cancelamento', '10 3 * * *', 'select private.v39_church_cancel_apply()');
do $t$
declare
  v record; m record; r jsonb; v_n int; v_ok text := '';
begin
  -- T1: usuário comum (não master) exclui a própria conta
  select ua.id, ua.auth_user_id, ua.person_id into v from app.user_accounts ua
   where ua.status = 'active' and ua.person_id is not null and not private.v39_pessoa_com_saude(ua.person_id)
     and not exists (select 1 from private.v39_unico_master(ua.id))
     and exists (select 1 from app.church_user_access a where a.user_account_id = ua.id and a.status = 'active')
     and not exists (select 1 from app.church_user_access a where a.user_account_id = ua.id and private.v39_master_ou_pastor(ua.id, a.church_id))
   limit 1;
  begin perform app.edge_account_delete(v.auth_user_id, 'x', false); raise exception 'T0 FALHOU';
  exception when others then if sqlerrm <> 'CONFIRMATION_REQUIRED' then raise; end if; end;
  r := app.edge_account_delete(v.auth_user_id, 'EXCLUIR', false);
  if r->>'resultado' <> 'anonimizado' then raise exception 'T1 FALHOU %', r; end if;
  if exists (select 1 from app.church_user_access where user_account_id = v.id and status <> 'revoked' and status <> 'rejected') then raise exception 'T1 acesso nao revogado'; end if;
  if not exists (select 1 from app.people where id = v.person_id and anonymized_at is not null and full_name like 'Pessoa anonimizada%' and cpf is null) then raise exception 'T1 pessoa nao anonimizada'; end if;
  if exists (select 1 from app.person_contacts where person_id = v.person_id and contact_value not in ('anonimizado','0000000000')) then raise exception 'T1 contato sobrou'; end if;
  r := app.edge_account_delete(v.auth_user_id, 'EXCLUIR', false);   -- repetir não quebra
  v_ok := v_ok || 'T1 ';

  -- T2: único Master precisa aceitar o cancelamento da igreja
  select ua.id, ua.auth_user_id, u.church_id into m from app.user_accounts ua cross join lateral private.v39_unico_master(ua.id) u
   where ua.status = 'active' limit 1;
  if m.id is not null then
    begin perform app.edge_account_delete(m.auth_user_id, 'EXCLUIR', false); raise exception 'T2 FALHOU';
    exception when others then if sqlerrm <> 'SOLE_MASTER' then raise; end if; end;
    perform app.edge_account_delete(m.auth_user_id, 'EXCLUIR', true);
    if not exists (select 1 from app.church_cancellations where church_id = m.church_id and executed_at is null) then raise exception 'T2 sem agendamento'; end if;
    update app.church_cancellations set canceled_at = now() where church_id = m.church_id;
    v_ok := v_ok || 'T2 ';
  end if;

  -- T3: Master/Pastor cancela, desfaz e o prazo vencido inativa a igreja; outro usuário é recusado
  select ua.id, ua.auth_user_id, a.church_id into m from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id
   join app.churches c on c.id = a.church_id and c.status = 'active'
   where ua.status = 'active' and a.status = 'active' and private.v39_master_ou_pastor(ua.id, a.church_id) limit 1;
  perform set_config('request.jwt.claim.sub', m.auth_user_id::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', m.auth_user_id, 'role', 'authenticated')::text, true);
  perform app.v39_church_subscription_cancel(m.church_id, 'teste', 'CANCELAR');
  if (app.v39_church_subscription_status(m.church_id)->>'agendado') <> 'true' then raise exception 'T3 status'; end if;
  perform app.v39_church_subscription_resume(m.church_id);
  perform app.v39_church_subscription_cancel(m.church_id, null, 'CANCELAR');
  if private.v39_church_cancel_apply() <> 0 then raise exception 'T3 aplicou antes do prazo'; end if;
  update app.church_cancellations set effective_at = now() - interval '1 minute' where church_id = m.church_id and canceled_at is null and executed_at is null;
  if private.v39_church_cancel_apply() <> 1 then raise exception 'T3 nao aplicou'; end if;
  if not exists (select 1 from app.churches where id = m.church_id and status = 'inactive') then raise exception 'T3 igreja ativa'; end if;
  if exists (select 1 from app.church_user_access where church_id = m.church_id and status = 'active') then raise exception 'T3 acesso ativo'; end if;
  v_ok := v_ok || 'T3 ';

  perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  perform set_config('request.jwt.claims', '{}', true);
  begin perform app.v39_church_subscription_cancel(m.church_id, null, 'CANCELAR'); raise exception 'T4 FALHOU';
  exception when others then if sqlerrm <> 'PERMISSION_DENIED' then raise; end if; end;
  if has_function_privilege('authenticated', 'app.edge_account_delete(uuid,text,boolean)', 'EXECUTE') then raise exception 'T4 edge aberta'; end if;
  v_ok := v_ok || 'T4';

  raise exception 'TESTE CONTA_EXCLUIR_1 CONCLUIDO (nada foi gravado): %', v_ok;
end $t$;
rollback;
