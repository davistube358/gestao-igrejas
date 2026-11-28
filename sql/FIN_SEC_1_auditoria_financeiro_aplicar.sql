-- =====================================================================
-- FIN_SEC_1 · auditoria de segurança, rodada 2 (itens 19, 20, 23 e 24) · APLICAR
-- 28/11/2026 · DATA · docs/privado/AUDITORIA_SEGURANCA_2026-11-28.md
-- VALIDACAO: ver cabecalho de FIN_SEC_1_auditoria_financeiro_teste_rollback.sql
-- ---------------------------------------------------------------------
-- 19  45 funções antigas (anteriores à v39), que nem o app nem as Edges chamam, deixam de ser executáveis por
--     usuário logado (REVOKE EXECUTE ... FROM authenticated). As funções não são apagadas.
--     Exemplos: get_solidarity_person_summary (entregas solidárias de uma pessoa), record_operational_event
--     (histórico inventado), register_file_metadata. Continuam liberadas as funções que as regras de RLS usam
--     (has_permission, assert_church_access, can_access_storage_church, has_church_access, current_*).
--     service_role e postgres não mudam.
-- 20  app.v39_fin_grant_link (vincular despesa/entrada a convênio):
--     - recusa com o mês fechado (PERIOD_CLOSED): pela competência da despesa (ou vencimento/emissão), pelas datas
--       dos pagamentos já lançados, ou pela data da entrada;
--     - quem só tem financial.expenses.create (ex.: secretaria) mexe só nas despesas que lançou e só antes da
--       aprovação (rascunho, correção pedida ou aguardando aprovação). Aprovador e quem gere contas seguem como antes.
-- 23  app.v39_fin_expense_cancel: exige acesso ativo à igreja com permissão do Financeiro; quem lançou cancela só
--     antes da aprovação; despesa aprovada só a tesouraria (master/treasury) cancela.
-- 24  private.v39_fin_has passa a respeitar "deny" (do perfil ou individual), perfil inativo e permissão inativa,
--     como app.has_permission. Não amplia nada (não lê "allow" individual). Hoje não há deny gravado: sem efeito
--     nos usuários atuais.
-- Reverter: FIN_SEC_1_auditoria_financeiro_reverter.sql.
-- Nao contem segredos nem dados pessoais.
-- =====================================================================
begin;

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

commit;

notify pgrst, 'reload schema';

-- VERIFICACAO (tudo deve ser true)
select
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname in ('get_solidarity_person_summary','record_operational_event','register_file_metadata','secure_post_financial_transfer','set_active_church','get_my_health_records')
      and has_function_privilege('authenticated', p.oid, 'EXECUTE')) = 0 as antigas_fechadas,
  has_function_privilege('service_role', 'app.get_my_health_records(uuid,uuid)', 'EXECUTE') as service_role_mantido,
  has_function_privilege('authenticated', 'app.has_permission(text,uuid,text,uuid)', 'EXECUTE') as rls_helpers_ok,
  position('PERIOD_CLOSED' in pg_get_functiondef('app.v39_fin_grant_link(uuid,jsonb)'::regprocedure)) > 0 as convenio_ok,
  position('somente a tesouraria' in pg_get_functiondef('app.v39_fin_expense_cancel(uuid,uuid,text)'::regprocedure)) > 0 as cancelar_ok,
  position('deny' in pg_get_functiondef('private.v39_fin_has(uuid,text)'::regprocedure)) > 0 as deny_ok;
