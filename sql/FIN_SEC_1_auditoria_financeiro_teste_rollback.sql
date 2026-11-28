-- =====================================================================
-- FIN_SEC_1 · auditoria de segurança, rodada 2 · TESTE COM ROLLBACK
-- ULTIMA EXECUCAO: 28/11/2026 (Claude, conector Supabase): TESTE FIN_SEC_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok; T5 ok.
--   T6 rodado à parte: o REVERTER compila, devolve o EXECUTE e deixa v39_fin_has e v39_fin_expense_cancel iguais aos de hoje (ignorando espaços).
-- Casos:
--  T1 (19) funções antigas: authenticated não executa (42501); service_role mantido; has_permission liberado.
--  T2 (24) deny individual em financial.expenses.create tira a permissão no Financeiro; sem deny volta.
--  T3 (20) secretaria vincula a própria despesa em aberto; não vincula a de outro; não vincula a própria depois de aprovada;
--          master vincula a de outro.
--  T4 (23) secretaria cancela a própria em aberto; não cancela a própria aprovada; master (tesouraria) cancela a aprovada;
--          conta sem acesso à igreja recusada.
--  T5 (20) mês fechado: trocar ou retirar o convênio recusa com PERIOD_CLOSED.
--  T6 REVERTER volta: authenticated executa de novo e o vínculo não confere mais o mês.
-- NAO GRAVA NADA: tudo e desfeito pelo raise final.
-- =====================================================================
do $t$
declare v_a uuid := gen_random_uuid(); v_b uuid := gen_random_uuid(); v_au uuid := gen_random_uuid(); v_as uuid := gen_random_uuid();
  v_master uuid; v_sec uuid; v_p uuid; v_ua uuid; v_us uuid; v_cua uuid; v_cus uuid; v_cv uuid; v_cv2 uuid; v_g uuid; v_g2 uuid;
  v_g44 uuid; v_g33 uuid; v_proj uuid; v_em uuid; v_es uuid; v_es2 uuid; v_es3 uuid; v_ea uuid; r jsonb; v_res text := ''; v_perm uuid;
begin
  -- ===================== APLICAR =====================

-- ---------- 24 · v39_fin_has respeita deny ----------
create or replace function private.v39_fin_has(p_church_id uuid, p_code text) returns boolean
language sql stable security definer set search_path = pg_catalog, app, auth as $f$
  with ac as (
    select cua.id
      from app.user_accounts ua
      join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
     where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null
       and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
  ), pm as (select id from app.permissions where code = p_code and is_active)
  select exists (
           select 1 from ac
             join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             join app.profile_permissions pp on pp.profile_id = upa.profile_id and pp.effect = 'allow'
             join pm on pm.id = pp.permission_id
            where (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
     and not exists (
           select 1 from ac
             join app.user_profile_assignments upa on upa.church_user_access_id = ac.id
             join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             join app.profile_permissions pp on pp.profile_id = upa.profile_id and pp.effect = 'deny'
             join pm on pm.id = pp.permission_id
            where (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
     and not exists (
           select 1 from ac
             join app.user_permission_overrides upo on upo.church_user_access_id = ac.id and upo.effect = 'deny' and upo.revoked_at is null
             join pm on pm.id = upo.permission_id
            where upo.valid_from <= now() and (upo.valid_until is null or upo.valid_until > now())
              and app.authorization_scope_matches(upo.scope_type, upo.scope_id, 'church', p_church_id, p_church_id))
$f$;

-- ---------- 23 · cancelar despesa ----------
create or replace function app.v39_fin_expense_cancel(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); e record; v_r text := private.v39_fin_reason(p_reason); v_tes boolean;
begin
  if v_me is null or not exists (select 1 from app.permissions pm where pm.code like 'financial.%' and private.v39_fin_has(p_church_id, pm.code)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ao Financeiro');
  end if;
  select * into e from app.financial_expenses where id = p_id and church_id = p_church_id;
  if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
  if e.status not in ('draft','correction_requested','pending_approval','approved') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa nao pode ser cancelada'); end if;
  v_tes := private.v39_fin_treasury(p_church_id);
  if not (v_tes or (e.created_by_user_account_id = v_me and e.status <> 'approved')) then
    perform app.raise_domain_error('PERMISSION_DENIED', case when e.created_by_user_account_id = v_me then 'Despesa aprovada: somente a tesouraria cancela' else 'Sem permissao' end);
  end if;
  update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = v_r, updated_at = now(), updated_by_user_account_id = v_me where id = p_id;
  update app.v39_fin_expense_installments set status = 'cancelled', updated_at = now() where expense_id = p_id and status = 'open';
  perform private.v39_fin_exp_log(p_church_id, p_id, 'v39_cancel', e.status, 'cancelled', v_r, null);
  return jsonb_build_object('ok', true);
end $f$;

-- ---------- 20 · vincular ao convênio ----------
create or replace function app.v39_fin_grant_link(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); v_grant uuid := private.v39_fin_uuid(p, 'convenioId');
  v_exp uuid := private.v39_fin_uuid(p, 'despesaId'); v_mov uuid := private.v39_fin_uuid(p, 'lancamentoId');
  v_mot text := nullif(btrim(coalesce(p->>'motivo', '')), ''); v_atual uuid; v_ent uuid; v_cat uuid; v_st text; v_ok boolean;
  g record; v_ramo uuid[]; v_fora boolean := false;
  v_amplo boolean := false; v_autor uuid; v_dt date; v_fechado boolean := false;   -- FIN_SEC_1
begin
  if (v_exp is null) = (v_mov is null) then perform app.raise_domain_error('FIN_NOT_FOUND', 'Informe a despesa ou o lancamento'); end if;
  if v_exp is not null then
    v_amplo := private.v39_fin_has(p_church_id, 'financial.expenses.approve') or private.v39_fin_has(p_church_id, 'financial.accounts.manage');
    v_ok := v_amplo or private.v39_fin_has(p_church_id, 'financial.expenses.create');
  else
    v_ok := private.v39_fin_has(p_church_id, 'financial.movements.create') or private.v39_fin_has(p_church_id, 'financial.accounts.manage');
  end if;
  if v_me is null or not v_ok then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para vincular ao convenio'); end if;
  if v_exp is not null then
    select e.entity_id, e.category_id, e.status, e.created_by_user_account_id, coalesce(e.competence_date, e.due_on, e.issued_on)
      into v_ent, v_cat, v_st, v_autor, v_dt
      from app.financial_expenses e where e.id = v_exp and e.church_id = p_church_id;
    if v_st is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
    -- FIN_SEC_1: sem aprovar nem gerir contas, só a própria despesa e só antes da aprovação
    if not v_amplo and (v_autor is distinct from v_me or v_st not in ('draft', 'correction_requested', 'pending_approval')) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Voce so vincula ao convenio a despesa que lancou, antes da aprovacao');
    end if;
    if v_grant is not null and v_st in ('cancelled', 'rejected', 'reversed') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa cancelada, recusada ou estornada'); end if;
    select gi.grant_id into v_atual from app.v39_fin_grant_items gi where gi.expense_id = v_exp and gi.status = 'active';
    v_fechado := (v_dt is not null and private.v39_fin_period_closed(p_church_id, v_dt))
      or exists (select 1 from app.financial_expense_payments ep join app.financial_movements m on m.id = ep.financial_movement_id
                  where ep.expense_id = v_exp and ep.church_id = p_church_id and private.v39_fin_period_closed(p_church_id, m.movement_date));
  else
    select a.entity_id, m.category_id, m.status, m.movement_date into v_ent, v_cat, v_st, v_dt
      from app.financial_movements m join app.financial_accounts a on a.id = m.account_id
     where m.id = v_mov and m.church_id = p_church_id and m.movement_type = 'income';
    if v_st is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Entrada nao encontrada'); end if;
    if v_grant is not null and v_st not in ('posted', 'reconciled') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Entrada estornada ou cancelada'); end if;
    select gi.grant_id into v_atual from app.v39_fin_grant_items gi where gi.movement_id = v_mov and gi.status = 'active';
    v_fechado := v_dt is not null and private.v39_fin_period_closed(p_church_id, v_dt);
  end if;
  if v_atual is not distinct from v_grant then return jsonb_build_object('ok', true, 'mudou', false); end if;
  -- FIN_SEC_1: mês fechado não muda a prestação de contas
  if v_fechado then perform app.raise_domain_error('PERIOD_CLOSED', 'Mes fechado: reabra o mes para vincular, trocar ou retirar o convenio'); end if;
  if v_grant is not null then
    select * into g from app.v39_fin_grants where id = v_grant and church_id = p_church_id;
    if g.id is null then perform app.raise_domain_error('GRANT_INVALID', 'Convenio nao encontrado'); end if;
    if g.status not in ('active', 'reporting') then perform app.raise_domain_error('GRANT_NOT_ACTIVE', 'Convenio fora de execucao'); end if;
    if g.entity_id is distinct from v_ent then perform app.raise_domain_error('GRANT_ENTITY', 'Convenio de outro CNPJ'); end if;
  end if;
  if v_atual is not null then
    if v_mot is null or length(v_mot) < 5 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo para trocar ou retirar o convenio'); end if;
    update app.v39_fin_grant_items set status = 'removed', removed_at = now(), removed_by_user_account_id = v_me, removal_reason = v_mot
     where status = 'active' and ((v_exp is not null and expense_id = v_exp) or (v_mov is not null and movement_id = v_mov));
  end if;
  if v_grant is not null then
    insert into app.v39_fin_grant_items (church_id, grant_id, expense_id, movement_id, created_by_user_account_id)
    values (p_church_id, v_grant, v_exp, v_mov, v_me);
    v_ramo := private.v39_fin_grant_ramo(v_grant);
    v_fora := cardinality(v_ramo) > 0 and not (v_cat = any (v_ramo));
  end if;
  if v_exp is not null then
    insert into app.financial_expense_history (church_id, entity_type, entity_id, action, performed_by_user_account_id, reason, occurred_at, metadata)
    values (p_church_id, 'expense', v_exp, 'v39_grant_link', v_me, v_mot, now(), jsonb_build_object('convenioAnterior', v_atual, 'convenio', v_grant));
  else
    insert into app.financial_history (church_id, entity_type, entity_id, action, performed_by_user_account_id, occurred_at, metadata)
    values (p_church_id, 'movement', v_mov, 'v39_grant_link', v_me, now(), jsonb_build_object('convenioAnterior', v_atual, 'convenio', v_grant, 'motivo', v_mot));
  end if;
  return jsonb_build_object('ok', true, 'mudou', true, 'contaForaDoConvenio', v_fora);
end $f$;

-- ---------- 19 · funções antigas sem uso deixam de ser chamáveis pelo app ----------
revoke execute on function
  app.assign_person_to_growth_group(uuid,uuid,uuid,text),
  app.cancel_expense_request(uuid,text),
  app.check_person_duplicate(uuid,text),
  app.create_expense_request(uuid,uuid,uuid,uuid,numeric,date,text,text,uuid,text),
  app.decide_expense_request(uuid,uuid,text,text),
  app.get_access_request(uuid),
  app.get_growth_group(uuid),
  app.get_life_home_journey(uuid),
  app.get_my_frontend_context(),
  app.get_my_health_records(uuid,uuid),
  app.get_person_consents(uuid,uuid),
  app.get_person_photo(uuid,uuid),
  app.get_person(uuid,uuid),
  app.get_solidarity_person_summary(uuid,uuid,text),
  app.get_worship_service(uuid),
  app.list_growth_groups(uuid,text,text),
  app.list_life_home_journeys(uuid,text),
  app.list_password_reset_requests(uuid),
  app.list_processing_purposes(uuid),
  app.mark_notification_read(uuid),
  app.pay_expense_request(uuid,uuid,uuid,numeric,timestamp with time zone,uuid,uuid,uuid,text),
  app.reactivate_user_account_global(uuid,text),
  app.reconcile_expense_payment_by_payment(uuid,timestamp with time zone),
  app.reconcile_expense_payment(uuid,timestamp with time zone),
  app.record_operational_event(uuid,text,text,uuid,text,jsonb),
  app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text),
  app.register_file_metadata(uuid,uuid,text,text,text,bigint,text,uuid),
  app.reverse_expense_payment(uuid,uuid,timestamp with time zone,text,text),
  app.revoke_person_consent(uuid,text),
  app.save_general_meeting_participants(uuid,jsonb,text),
  app.save_general_meeting(uuid,uuid,jsonb,text),
  app.save_my_health_record(uuid,uuid,text,smallint,date,boolean),
  app.secure_financial_account_balances(uuid),
  app.secure_financial_evidence(uuid),
  app.secure_financial_period_summary(uuid,date,date),
  app.secure_financial_report_catalog(uuid),
  app.secure_financial_result_summary(uuid,date,date),
  app.secure_post_financial_card_purchase(uuid),
  app.secure_post_financial_commitment_receipt(uuid),
  app.secure_post_financial_expense_payment(uuid),
  app.secure_post_financial_transfer(uuid),
  app.secure_reverse_financial_commitment_receipt(uuid,text),
  app.set_active_church(uuid),
  app.submit_expense_request(uuid),
  app.suspend_user_account_global(uuid,text)
from authenticated, public, anon;


  -- ===================== DADOS FICTÍCIOS =====================
  select id into v_master from app.access_profiles where code = 'master' and is_active;
  select id into v_sec from app.access_profiles where code = 'secretary' and is_active;
  insert into app.churches (id, name, slug, timezone) values
    (v_a, 'Igreja FS1 A', 'teste-fs1-a-' || left(v_a::text, 8), 'America/Sao_Paulo'),
    (v_b, 'Igreja FS1 B', 'teste-fs1-b-' || left(v_b::text, 8), 'America/Sao_Paulo');
  insert into app.v39_fin_config (church_id, start_date) values (v_a, date '2026-01-01'), (v_b, date '2026-01-01');
  insert into app.financial_settings (church_id, require_evidence_for_expense) values (v_a, false), (v_b, false);
  insert into auth.users (id, email) values (v_au, 'fs1m@teste.invalid'), (v_as, 'fs1s@teste.invalid');
  insert into app.people (full_name) values ('FS1 Master') returning id into v_p;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 'tfs1m') returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_a, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_master, true, now() - interval '1 day');
  insert into app.people (full_name) values ('FS1 Secretaria') returning id into v_p;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_as, v_p, 'active', now(), 'tfs1s') returning id into v_us;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_a, v_us, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cus;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cus, v_sec, true, now() - interval '1 day');
  insert into app.financial_accounts (church_id, name, account_type) values (v_a, 'Caixa FS1', 'cash');
  insert into app.financial_accounts (church_id, name, account_type) values (v_a, 'Conta Convenio FS1', 'checking') returning id into v_cv;
  insert into app.financial_accounts (church_id, name, account_type) values (v_a, 'Conta Convenio FS1 b', 'checking') returning id into v_cv2;

  -- master: plano, convênio e uma despesa dele
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  begin set local role authenticated;
    r := app.v39_fin_plano_modelo(v_a);
    reset role;
  exception when others then reset role; raise exception 'FALHOU preparo plano: % %', sqlstate, sqlerrm; end;
  select id into v_proj from app.financial_categories where church_id = v_a and code = 'proj_despesas';
  select id into v_g44 from app.financial_categories where church_id = v_a and code = 'grp_4_4';
  select id into v_g33 from app.financial_categories where church_id = v_a and code = 'grp_3_3';
  begin set local role authenticated;
    r := app.v39_fin_grant_save(v_a, jsonb_build_object('origem', 'public', 'instrumento', 'termo_fomento', 'status', 'active', 'concedente', 'Prefeitura FS1', 'objeto', 'Projeto FS1',
           'inicio', '2026-01-01', 'contaId', v_cv, 'valor', 1000, 'contasContabeis', jsonb_build_array(v_g44, v_g33)));
    v_g := (r->>'id')::uuid;
    r := app.v39_fin_grant_save(v_a, jsonb_build_object('origem', 'private', 'instrumento', 'outro', 'status', 'active', 'concedente', 'Doador FS1', 'objeto', 'Projeto FS1 b',
           'inicio', '2026-01-01', 'contaId', v_cv2, 'valor', 500, 'contasContabeis', jsonb_build_array(v_g44, v_g33)));
    v_g2 := (r->>'id')::uuid;
    r := app.v39_fin_expense_save(v_a, null, jsonb_build_object('descricao', 'Despesa do master', 'categoriaId', v_proj, 'valor', 50, 'vencimento', current_date, 'chave', gen_random_uuid()));
    v_em := (r->>'id')::uuid;
    reset role;
  exception when others then reset role; raise exception 'FALHOU preparo master: % %', sqlstate, sqlerrm; end;

  -- T1 (19)
  if has_function_privilege('authenticated', 'app.get_solidarity_person_summary(uuid,uuid,text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'app.record_operational_event(uuid,text,text,uuid,text,jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'app.secure_post_financial_transfer(uuid)', 'EXECUTE') then raise exception 'FALHOU T1 grant'; end if;
  if (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'app' and p.oid::regprocedure::text in (
         'app.assign_person_to_growth_group(uuid,uuid,uuid,text)','app.check_person_duplicate(uuid,text)','app.get_my_frontend_context()',
         'app.suspend_user_account_global(uuid,text)','app.set_active_church(uuid)','app.save_my_health_record(uuid,uuid,text,smallint,date,boolean)')
         and has_function_privilege('authenticated', p.oid, 'EXECUTE')) > 0 then raise exception 'FALHOU T1 lista'; end if;
  if not has_function_privilege('service_role', 'app.get_my_health_records(uuid,uuid)', 'EXECUTE') then raise exception 'FALHOU T1 service_role'; end if;
  if not has_function_privilege('authenticated', 'app.has_permission(text,uuid,text,uuid)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'app.assert_church_access(uuid)', 'EXECUTE') then raise exception 'FALHOU T1 helpers de RLS'; end if;
  begin set local role authenticated; r := app.get_solidarity_person_summary(v_a, v_p, 'x'); reset role; raise exception 'FALHOU T1 chamada';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlstate <> '42501' then raise exception 'FALHOU T1 chamada: % %', sqlstate, sqlerrm; end if; end;
  v_res := v_res || 'T1 ok; ';

  -- secretaria
  perform set_config('request.jwt.claims', json_build_object('sub', v_as, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_as::text, true);

  -- T2 (24)
  if not private.v39_fin_has(v_a, 'financial.expenses.create') then raise exception 'FALHOU T2 sem deny'; end if;
  select id into v_perm from app.permissions where code = 'financial.expenses.create';
  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, granted_by_user_account_id)
  values (v_cus, v_perm, 'deny', 'church', v_a, 'teste FIN_SEC_1', now() - interval '1 minute', v_ua);
  if private.v39_fin_has(v_a, 'financial.expenses.create') then raise exception 'FALHOU T2 deny ignorado'; end if;
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = v_ua, revocation_reason = 'teste' where church_user_access_id = v_cus;
  if not private.v39_fin_has(v_a, 'financial.expenses.create') then raise exception 'FALHOU T2 deny revogado'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 (20) permissões do vínculo
  begin set local role authenticated;
    r := app.v39_fin_expense_save(v_a, null, jsonb_build_object('descricao', 'Material secretaria', 'categoriaId', v_proj, 'valor', 30, 'vencimento', current_date, 'chave', gen_random_uuid()));
    v_es := (r->>'id')::uuid;
    r := app.v39_fin_expense_save(v_a, null, jsonb_build_object('descricao', 'Material secretaria 2', 'categoriaId', v_proj, 'valor', 20, 'vencimento', current_date, 'chave', gen_random_uuid()));
    v_es2 := (r->>'id')::uuid;
    r := app.v39_fin_expense_save(v_a, null, jsonb_build_object('descricao', 'Material secretaria 3', 'categoriaId', v_proj, 'valor', 10, 'vencimento', current_date, 'chave', gen_random_uuid()));
    v_es3 := (r->>'id')::uuid;
    r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es, 'convenioId', v_g));
    reset role;
  exception when others then reset role; raise exception 'FALHOU T3 propria: % %', sqlstate, sqlerrm; end;
  if not (r->>'mudou')::boolean then raise exception 'FALHOU T3 propria nao vinculou: %', r; end if;
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_em, 'convenioId', v_g)); reset role; raise exception 'FALHOU T3 de outro';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERMISSION_DENIED' then raise exception 'FALHOU T3 de outro: %', sqlerrm; end if; end;
  update app.financial_expenses set status = 'approved', submitted_at = coalesce(submitted_at, now()), approved_at = now(), approved_by_user_account_id = v_ua, approved_amount = requested_amount where id in (v_es2, v_es3);
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es2, 'convenioId', v_g)); reset role; raise exception 'FALHOU T3 aprovada';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERMISSION_DENIED' then raise exception 'FALHOU T3 aprovada: %', sqlerrm; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es2, 'convenioId', v_g)); reset role;
  exception when others then reset role; raise exception 'FALHOU T3 master: % %', sqlstate, sqlerrm; end;
  if not (r->>'mudou')::boolean then raise exception 'FALHOU T3 master nao vinculou: %', r; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 (23) cancelar
  perform set_config('request.jwt.claims', json_build_object('sub', v_as, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_as::text, true);
  begin set local role authenticated; r := app.v39_fin_expense_cancel(v_a, v_es3, 'cancelar aprovada'); reset role; raise exception 'FALHOU T4 aprovada';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERMISSION_DENIED' then raise exception 'FALHOU T4 aprovada: %', sqlerrm; end if; end;
  begin set local role authenticated;
    r := app.v39_fin_expense_save(v_a, null, jsonb_build_object('descricao', 'Para cancelar', 'categoriaId', v_proj, 'valor', 5, 'vencimento', current_date, 'chave', gen_random_uuid()));
    v_ea := (r->>'id')::uuid;
    r := app.v39_fin_expense_cancel(v_a, v_ea, 'lancei errado');
    reset role;
  exception when others then reset role; raise exception 'FALHOU T4 propria: % %', sqlstate, sqlerrm; end;
  if (select status from app.financial_expenses where id = v_ea) <> 'cancelled' then raise exception 'FALHOU T4 propria status'; end if;
  begin set local role authenticated; r := app.v39_fin_expense_cancel(v_b, v_es3, 'outra igreja'); reset role; raise exception 'FALHOU T4 outra igreja';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERMISSION_DENIED' then raise exception 'FALHOU T4 outra igreja: %', sqlerrm; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  begin set local role authenticated; r := app.v39_fin_expense_cancel(v_a, v_es3, 'tesouraria cancela'); reset role;
  exception when others then reset role; raise exception 'FALHOU T4 tesouraria: % %', sqlstate, sqlerrm; end;
  if (select status from app.financial_expenses where id = v_es3) <> 'cancelled' then raise exception 'FALHOU T4 tesouraria status'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 (20) mês fechado (master)
  insert into app.financial_periods (church_id, period_year, period_month, status, closed_at, closed_by_user_account_id)
  select v_a, extract(year from coalesce(competence_date, due_on, issued_on))::int, extract(month from coalesce(competence_date, due_on, issued_on))::int, 'closed', now(), v_ua
    from app.financial_expenses where id = v_es;
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es, 'convenioId', v_g2, 'motivo', 'trocar no mes fechado')); reset role; raise exception 'FALHOU T5 trocar';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERIOD_CLOSED' then raise exception 'FALHOU T5 trocar: %', sqlerrm; end if; end;
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es, 'convenioId', null, 'motivo', 'retirar no mes fechado')); reset role; raise exception 'FALHOU T5 retirar';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERIOD_CLOSED' then raise exception 'FALHOU T5 retirar: %', sqlerrm; end if; end;
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es, 'convenioId', v_g)); reset role;
  exception when others then reset role; raise exception 'FALHOU T5 repetir: % %', sqlstate, sqlerrm; end;
  if (r->>'mudou')::boolean then raise exception 'FALHOU T5 repetir mudou'; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 REVERTER

create or replace function private.v39_fin_has(p_church_id uuid, p_code text) returns boolean
language sql stable security definer set search_path = pg_catalog, app, auth as $f$
  select exists (
    select 1 from app.user_accounts ua
      join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.profile_permissions pp on pp.profile_id = upa.profile_id and pp.effect = 'allow'
      join app.permissions pm on pm.id = pp.permission_id and pm.code = p_code
     where ua.auth_user_id = auth.uid() and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null
       and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
$f$;

create or replace function app.v39_fin_expense_cancel(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); e record; v_r text := private.v39_fin_reason(p_reason);
begin
  select * into e from app.financial_expenses where id = p_id and church_id = p_church_id;
  if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
  if e.status not in ('draft','correction_requested','pending_approval','approved') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa nao pode ser cancelada'); end if;
  if not (e.created_by_user_account_id = v_me or private.v39_fin_treasury(p_church_id)) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = v_r, updated_at = now(), updated_by_user_account_id = v_me where id = p_id;
  update app.v39_fin_expense_installments set status = 'cancelled', updated_at = now() where expense_id = p_id and status = 'open';
  perform private.v39_fin_exp_log(p_church_id, p_id, 'v39_cancel', e.status, 'cancelled', v_r, null);
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.v39_fin_grant_link(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); v_grant uuid := private.v39_fin_uuid(p, 'convenioId');
  v_exp uuid := private.v39_fin_uuid(p, 'despesaId'); v_mov uuid := private.v39_fin_uuid(p, 'lancamentoId');
  v_mot text := nullif(btrim(coalesce(p->>'motivo', '')), ''); v_atual uuid; v_ent uuid; v_cat uuid; v_st text; v_ok boolean;
  g record; v_ramo uuid[]; v_fora boolean := false;
begin
  if (v_exp is null) = (v_mov is null) then perform app.raise_domain_error('FIN_NOT_FOUND', 'Informe a despesa ou o lancamento'); end if;
  if v_exp is not null then
    v_ok := private.v39_fin_has(p_church_id, 'financial.expenses.create') or private.v39_fin_has(p_church_id, 'financial.expenses.approve') or private.v39_fin_has(p_church_id, 'financial.accounts.manage');
  else
    v_ok := private.v39_fin_has(p_church_id, 'financial.movements.create') or private.v39_fin_has(p_church_id, 'financial.accounts.manage');
  end if;
  if v_me is null or not v_ok then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para vincular ao convenio'); end if;
  if v_exp is not null then
    select e.entity_id, e.category_id, e.status into v_ent, v_cat, v_st from app.financial_expenses e where e.id = v_exp and e.church_id = p_church_id;
    if v_st is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
    if v_grant is not null and v_st in ('cancelled', 'rejected', 'reversed') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa cancelada, recusada ou estornada'); end if;
    select gi.grant_id into v_atual from app.v39_fin_grant_items gi where gi.expense_id = v_exp and gi.status = 'active';
  else
    select a.entity_id, m.category_id, m.status into v_ent, v_cat, v_st
      from app.financial_movements m join app.financial_accounts a on a.id = m.account_id
     where m.id = v_mov and m.church_id = p_church_id and m.movement_type = 'income';
    if v_st is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Entrada nao encontrada'); end if;
    if v_grant is not null and v_st not in ('posted', 'reconciled') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Entrada estornada ou cancelada'); end if;
    select gi.grant_id into v_atual from app.v39_fin_grant_items gi where gi.movement_id = v_mov and gi.status = 'active';
  end if;
  if v_atual is not distinct from v_grant then return jsonb_build_object('ok', true, 'mudou', false); end if;
  if v_grant is not null then
    select * into g from app.v39_fin_grants where id = v_grant and church_id = p_church_id;
    if g.id is null then perform app.raise_domain_error('GRANT_INVALID', 'Convenio nao encontrado'); end if;
    if g.status not in ('active', 'reporting') then perform app.raise_domain_error('GRANT_NOT_ACTIVE', 'Convenio fora de execucao'); end if;
    if g.entity_id is distinct from v_ent then perform app.raise_domain_error('GRANT_ENTITY', 'Convenio de outro CNPJ'); end if;
  end if;
  if v_atual is not null then
    if v_mot is null or length(v_mot) < 5 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo para trocar ou retirar o convenio'); end if;
    update app.v39_fin_grant_items set status = 'removed', removed_at = now(), removed_by_user_account_id = v_me, removal_reason = v_mot
     where status = 'active' and ((v_exp is not null and expense_id = v_exp) or (v_mov is not null and movement_id = v_mov));
  end if;
  if v_grant is not null then
    insert into app.v39_fin_grant_items (church_id, grant_id, expense_id, movement_id, created_by_user_account_id)
    values (p_church_id, v_grant, v_exp, v_mov, v_me);
    v_ramo := private.v39_fin_grant_ramo(v_grant);
    v_fora := cardinality(v_ramo) > 0 and not (v_cat = any (v_ramo));
  end if;
  if v_exp is not null then
    insert into app.financial_expense_history (church_id, entity_type, entity_id, action, performed_by_user_account_id, reason, occurred_at, metadata)
    values (p_church_id, 'expense', v_exp, 'v39_grant_link', v_me, v_mot, now(), jsonb_build_object('convenioAnterior', v_atual, 'convenio', v_grant));
  else
    insert into app.financial_history (church_id, entity_type, entity_id, action, performed_by_user_account_id, occurred_at, metadata)
    values (p_church_id, 'movement', v_mov, 'v39_grant_link', v_me, now(), jsonb_build_object('convenioAnterior', v_atual, 'convenio', v_grant, 'motivo', v_mot));
  end if;
  return jsonb_build_object('ok', true, 'mudou', true, 'contaForaDoConvenio', v_fora);
end $f$;

grant execute on function
  app.assign_person_to_growth_group(uuid,uuid,uuid,text),
  app.cancel_expense_request(uuid,text),
  app.check_person_duplicate(uuid,text),
  app.create_expense_request(uuid,uuid,uuid,uuid,numeric,date,text,text,uuid,text),
  app.decide_expense_request(uuid,uuid,text,text),
  app.get_access_request(uuid),
  app.get_growth_group(uuid),
  app.get_life_home_journey(uuid),
  app.get_my_frontend_context(),
  app.get_my_health_records(uuid,uuid),
  app.get_person_consents(uuid,uuid),
  app.get_person_photo(uuid,uuid),
  app.get_person(uuid,uuid),
  app.get_solidarity_person_summary(uuid,uuid,text),
  app.get_worship_service(uuid),
  app.list_growth_groups(uuid,text,text),
  app.list_life_home_journeys(uuid,text),
  app.list_password_reset_requests(uuid),
  app.list_processing_purposes(uuid),
  app.mark_notification_read(uuid),
  app.pay_expense_request(uuid,uuid,uuid,numeric,timestamp with time zone,uuid,uuid,uuid,text),
  app.reactivate_user_account_global(uuid,text),
  app.reconcile_expense_payment_by_payment(uuid,timestamp with time zone),
  app.reconcile_expense_payment(uuid,timestamp with time zone),
  app.record_operational_event(uuid,text,text,uuid,text,jsonb),
  app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text),
  app.register_file_metadata(uuid,uuid,text,text,text,bigint,text,uuid),
  app.reverse_expense_payment(uuid,uuid,timestamp with time zone,text,text),
  app.revoke_person_consent(uuid,text),
  app.save_general_meeting_participants(uuid,jsonb,text),
  app.save_general_meeting(uuid,uuid,jsonb,text),
  app.save_my_health_record(uuid,uuid,text,smallint,date,boolean),
  app.secure_financial_account_balances(uuid),
  app.secure_financial_evidence(uuid),
  app.secure_financial_period_summary(uuid,date,date),
  app.secure_financial_report_catalog(uuid),
  app.secure_financial_result_summary(uuid,date,date),
  app.secure_post_financial_card_purchase(uuid),
  app.secure_post_financial_commitment_receipt(uuid),
  app.secure_post_financial_expense_payment(uuid),
  app.secure_post_financial_transfer(uuid),
  app.secure_reverse_financial_commitment_receipt(uuid,text),
  app.set_active_church(uuid),
  app.submit_expense_request(uuid),
  app.suspend_user_account_global(uuid,text)
to authenticated;

  if not has_function_privilege('authenticated', 'app.get_solidarity_person_summary(uuid,uuid,text)', 'EXECUTE') then raise exception 'FALHOU T6 grant'; end if;
  if position('PERIOD_CLOSED' in pg_get_functiondef('app.v39_fin_grant_link(uuid,jsonb)'::regprocedure)) > 0
     or position('deny' in pg_get_functiondef('private.v39_fin_has(uuid,text)'::regprocedure)) > 0 then raise exception 'FALHOU T6 corpo'; end if;
  begin set local role authenticated; r := app.v39_fin_grant_link(v_a, jsonb_build_object('despesaId', v_es, 'convenioId', v_g2, 'motivo', 'trocar no mes fechado')); reset role;
  exception when others then reset role; raise exception 'FALHOU T6 sem trava: % %', sqlstate, sqlerrm; end;
  v_res := v_res || 'T6 ok';

  raise exception 'TESTE FIN_SEC_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
