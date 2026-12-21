-- =====================================================================
-- ANON_FONE_1 · anonimizacao de pessoa com telefone · TESTE COM ROLLBACK (nada e gravado)
-- ULTIMA EXECUCAO: 21/12/2026, MCP execute_sql (banco real)
--   TESTE ANON_FONE_1 CONCLUIDO (nada foi gravado): T1 ok (23514 reproduzido); T2 ok; T3 ok; T4 ok; T5 ok
--   (md5 da funcao corrigida = 7d031697f8d47156376cd2bcf376edff)
-- T1 funcao antiga falha com 23514; T2 corrigida conclui; T3 mascaras de whatsapp/phone/email;
-- T4 nao repete; T5 grants e SECURITY DEFINER preservados. Dados ficticios.
-- =====================================================================
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au uuid := gen_random_uuid();
  v_pm uuid; v_pt uuid; v_ua uuid; v_cua uuid; v_master uuid; v_req uuid; r jsonb; v_res text := '';
begin
  -- guarda: so substitui a versao conferida no banco em 21/12/2026 (a do B63_2)
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p
       where p.oid = 'app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure) <> '87f0d244abc37475a080a12a7d5fec8e' then
    raise exception 'ABORTADO: app.v39_privacy_anonymize_execute no banco difere da versao esperada';
  end if;

  select id into v_master from app.access_profiles where code = 'master' and is_active;
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste ANON', 'teste-anon-' || left(v_ch::text, 8));
  insert into auth.users (id, email) values (v_au, 'anonfone-' || left(v_au::text, 8) || '@teste.invalid');
  insert into app.people (full_name) values ('Teste ANON Master') returning id into v_pm;
  insert into app.people (full_name) values ('Titular Ficticio ANON') returning id into v_pt;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username)
    values (v_au, v_pm, 'active', now(), 'tanon' || left(v_au::text, 8)) returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id)
    values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_master, true, now() - interval '1 day');
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_pt, 'active');
  insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary) values
    (v_pt, 'whatsapp', '(11) 90000-0000', '11900000000', true),
    (v_pt, 'phone', '(11) 3000-0000', '1130000000', false),
    (v_pt, 'email', 'titular@teste.invalid', 'titular@teste.invalid', false);

  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  r := app.v39_privacy_request_create(v_ch, v_pt, 'anonymization', 'Teste ANON_FONE_1');
  v_req := (r->>'pedidoId')::uuid;
  perform app.v39_privacy_request_decide(v_ch, v_req, 'approved', 'Teste');

  -- T1 reproduz o erro na funcao atual
  begin
    perform app.v39_privacy_anonymize_execute(v_ch, v_req, 'ANONIMIZAR');
    raise exception 'FALHOU T1: funcao antiga nao falhou';
  exception when check_violation then
    if sqlerrm not like '%person_contacts_phone_digits%' then raise exception 'FALHOU T1: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T1 ok (23514 reproduzido); ';

  execute $fn$
create or replace function app.v39_privacy_anonymize_execute(p_church_id uuid, p_request_id uuid, p_confirm text, p_health_mode text default 'block') returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare
  v_me uuid := private.v39_lgpd_need(p_church_id, 'privacy.requests.manage');
  d app.data_subject_requests; v_person uuid; v_code text; v_health boolean; v_name text; v_auth uuid[];
  v_n_contacts int := 0; v_n_addr int := 0; v_n_acc int := 0; v_prev_status text; v_prev_deact timestamptz;
begin
  select * into d from app.data_subject_requests where id = p_request_id and church_id = p_church_id for update;
  if d.id is null then perform app.raise_domain_error('REQUEST_NOT_FOUND', 'Pedido nao encontrado'); end if;
  if d.request_type <> 'anonymization' or d.status <> 'approved' then
    perform app.raise_domain_error('ANONYMIZATION_NOT_APPROVED', 'O pedido precisa estar aprovado');
  end if;
  if p_confirm is distinct from 'ANONIMIZAR' then perform app.raise_domain_error('CONFIRMATION_REQUIRED', 'Digite ANONIMIZAR para confirmar'); end if;
  if p_health_mode not in ('block','restrict') then perform app.raise_domain_error('HEALTH_MODE_INVALID', 'Modo invalido'); end if;
  v_person := d.person_id;
  perform private.v39_dsr_anon_precheck(p_church_id, v_person, v_me);
  v_health := exists (select 1 from app.v39_inst_records where patient_person_id = v_person)
           or exists (select 1 from app.institute_clinical_records where patient_person_id = v_person)
           or exists (select 1 from app.institute_health_records where person_id = v_person)
           or exists (select 1 from app.pharmacy_prescriptions where patient_person_id = v_person)
           or exists (select 1 from app.pharmacy_deliveries where patient_person_id = v_person);
  select array_agg(auth_user_id) into v_auth from app.user_accounts where person_id = v_person;

  update app.church_user_access set status = 'revoked', ended_at = coalesce(ended_at, now())
   where user_account_id in (select id from app.user_accounts where person_id = v_person) and status <> 'revoked';
  update app.user_accounts set status = 'revoked', revoked_at = coalesce(revoked_at, now()), updated_by = v_me where person_id = v_person and status <> 'revoked';
  get diagnostics v_n_acc = row_count;

  if v_health then
    if p_health_mode = 'block' then
      perform app.raise_domain_error('ANONYMIZATION_BLOCKED_HEALTH_RETENTION', 'Pessoa com prontuario ou receita: guarda legal impede anonimizar. Use o modo restringir.');
    end if;
    -- D4 (B63_5): guarda status anterior no historico imutavel do pedido, para desfazer restricao feita por engano
    select status, deactivated_at into v_prev_status, v_prev_deact from app.people where id = v_person;
    update app.people set status = 'restricted', deactivated_at = coalesce(deactivated_at, now()), updated_by = v_me where id = v_person;
    update app.data_subject_requests set status = 'completed', completed_at = now(), response_reference = 'restricted_health_retention', updated_by = v_me where id = d.id;
    perform private.v39_dsr_move(d.id, 'approved', 'completed', 'restricted_health_retention', v_me, null, jsonb_build_object('contas', v_n_acc, 'statusAnterior', v_prev_status, 'desativadoEmAnterior', v_prev_deact));
    insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
    values (p_church_id, v_me, 'person_restricted_health_retention', 'app', 'people', v_person::text, 'privacy', 'health', 'partial', 'rpc', jsonb_build_object('request_id', d.id, 'statusAnterior', v_prev_status));
    return jsonb_build_object('ok', true, 'resultado', 'restringido', 'pessoa', jsonb_build_object('id', v_person), 'authUsersParaDesativar', to_jsonb(coalesce(v_auth, '{}')));
  end if;

  select person_code into v_code from app.people where id = v_person;
  v_name := 'Pessoa anonimizada ' || coalesce(nullif(v_code, ''), left(v_person::text, 8));
  update app.church_people set status = 'closed', ended_at = coalesce(ended_at, now()) where person_id = v_person and church_id = p_church_id and ended_at is null;
  update app.files set status = 'archived', archived_at = now()
   where id = (select photo_file_id from app.people where id = v_person) and status in ('pending','active','quarantined','failed');
  update app.people set full_name = v_name, preferred_name = null, birth_date = null, sex = null, cpf = null, notes = null,
         photo_file_id = null, status = 'restricted', deactivated_at = coalesce(deactivated_at, now()),
         anonymized_at = now(), anonymized_by_user_account_id = v_me, updated_by = v_me
   where id = v_person;
  update app.person_contacts set contact_value = case when contact_type in ('phone','whatsapp') then '0000000000' else 'anonimizado' end,
         normalized_value = null, is_primary = false, is_verified = false,
         contact_allowed = false, valid_until = greatest(coalesce(valid_from, now()), now())
   where person_id = v_person;
  get diagnostics v_n_contacts = row_count;
  update app.person_addresses set postal_code = null, street = null, street_number = null, complement = null, district = null,
         latitude = null, longitude = null, geocoding_source = null, valid_until = greatest(coalesce(valid_from, now()), now())
   where person_id = v_person;
  get diagnostics v_n_addr = row_count;
  update app.access_requests set email = 'anon-' || left(id::text, 8) || '@anonimizado.invalid', request_notes = null where person_id = v_person;
  update app.user_accounts set username = 'anon-' || left(id::text, 8) where person_id = v_person;
  update app.data_subject_requests set status = 'completed', completed_at = now(), response_reference = 'anonymized', updated_by = v_me where id = d.id;
  perform private.v39_dsr_move(d.id, 'approved', 'completed', 'anonymized', v_me, null,
          jsonb_build_object('contatos', v_n_contacts, 'enderecos', v_n_addr, 'contas', v_n_acc));
  -- sem old_data: guardar o valor antigo desfaria a anonimizacao
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'person_anonymized', 'app', 'people', v_person::text, 'privacy', 'personal', 'success', 'rpc',
          jsonb_build_object('request_id', d.id, 'contatos', v_n_contacts, 'enderecos', v_n_addr, 'contas', v_n_acc));
  return jsonb_build_object('ok', true, 'resultado', 'anonimizado',
    'pessoa', jsonb_build_object('id', v_person, 'nome', v_name, 'anonimizada', true),
    'authUsersParaDesativar', to_jsonb(coalesce(v_auth, '{}')));
end $f$;
$fn$;

  r := app.v39_privacy_anonymize_execute(v_ch, v_req, 'ANONIMIZAR');
  if r->>'resultado' is distinct from 'anonimizado' then raise exception 'FALHOU T2: %', r; end if;
  v_res := v_res || 'T2 ok; ';

  if (select count(*) from app.person_contacts where person_id = v_pt
       and contact_value = case when contact_type = 'email' then 'anonimizado' else '0000000000' end
       and normalized_value is null and not is_primary and not contact_allowed and valid_until is not null) <> 3 then
    raise exception 'FALHOU T3: contatos nao mascarados';
  end if;
  if not exists (select 1 from app.people where id = v_pt and anonymized_at is not null) then raise exception 'FALHOU T3: pessoa'; end if;
  v_res := v_res || 'T3 ok; ';

  begin
    perform app.v39_privacy_anonymize_execute(v_ch, v_req, 'ANONIMIZAR');
    raise exception 'FALHOU T4';
  exception when others then
    if sqlerrm <> 'ANONYMIZATION_NOT_APPROVED' then raise exception 'FALHOU T4: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T4 ok; ';

  if has_function_privilege('anon', 'app.v39_privacy_anonymize_execute(uuid,uuid,text,text)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'app.v39_privacy_anonymize_execute(uuid,uuid,text,text)', 'EXECUTE')
     or not (select prosecdef from pg_proc where oid = 'app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure) then
    raise exception 'FALHOU T5: grants';
  end if;
  v_res := v_res || 'T5 ok; md5 nova=' || (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'app.v39_privacy_anonymize_execute(uuid,uuid,text,text)'::regprocedure);

  raise exception 'TESTE ANON_FONE_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
