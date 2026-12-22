-- VAQ_3: cancelar pedido de ministério (Pastor e ministério, até o pagamento; depois disso só a Tesouraria).
-- Rodar antes: VAQ_3_teste_rollback.sql

CREATE OR REPLACE FUNCTION app.v39_fin_expense_cancel(p_church_id uuid, p_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_me uuid := private.v39_fin_me(); e record; v_r text := private.v39_fin_reason(p_reason); v_tes boolean;
begin
  if v_me is null or not exists (select 1 from app.permissions pm where pm.code like 'financial.%' and private.v39_fin_has(p_church_id, pm.code)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ao Financeiro');
  end if;
  select * into e from app.financial_expenses where id = p_id and church_id = p_church_id;
  if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
  if e.status not in ('draft','correction_requested','pending_approval','approved') then perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa nao pode ser cancelada'); end if;
  v_tes := private.v39_fin_treasury(p_church_id);
  -- VAQ_3: pedido de ministério também pode ser cancelado por quem aprova despesas (o Pastor)
  if not (v_tes or (e.created_by_user_account_id = v_me and e.status <> 'approved')
          or (e.source_module = 'ministerio' and private.v39_fin_has(p_church_id, 'financial.expenses.approve'))) then
    perform app.raise_domain_error('PERMISSION_DENIED', case when e.created_by_user_account_id = v_me then 'Despesa aprovada: somente a tesouraria cancela' else 'Sem permissao' end);
  end if;
  if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then
    perform app.raise_domain_error('FIN_NOT_EDITABLE', 'Despesa com pagamento: estorne antes de cancelar'); end if;
  update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = v_r, updated_at = now(), updated_by_user_account_id = v_me where id = p_id;
  update app.v39_fin_expense_installments set status = 'cancelled', updated_at = now() where expense_id = p_id and status = 'open';
  perform private.v39_fin_exp_log(p_church_id, p_id, 'v39_cancel', e.status, 'cancelled', v_r, null);
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION private.v39_vaq_pedido_avisar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare q app.v39_vaq_pedido%rowtype; v_tit text; v_txt text;
begin
  select * into q from app.v39_vaq_pedido where expense_id = new.id;
  if q.id is null or q.person_id is null then return new; end if;
  v_tit := case new.status when 'approved' then 'Pedido aprovado: pode seguir' when 'rejected' then 'Pedido recusado'
             when 'correction_requested' then 'Pedido precisa de ajuste' when 'paid' then 'Pedido pago'
             when 'cancelled' then case when new.cancelled_by_user_account_id is distinct from new.created_by_user_account_id then 'Pedido cancelado' end end;
  if v_tit is null then return new; end if;
  v_txt := q.need || coalesce(' · ' || case new.status when 'rejected' then new.rejection_reason when 'correction_requested' then new.correction_reason when 'cancelled' then new.cancellation_reason end, '');
  begin
    perform private.v39_notify(q.church_id, q.person_id, 'pedido_ministerio', v_tit, v_txt, 'ministry_vaquinha', q.ministry_id, '{}'::jsonb, 'high');
  exception when others then null; end;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION app.v39_vaq_pedido_cancelar(p_church_id uuid, p_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare q app.v39_vaq_pedido%rowtype; v_st text; v_motivo text; v_me uuid := private.v39_fin_me();
begin
  select * into q from app.v39_vaq_pedido where id = p_id and church_id = p_church_id;
  perform private.v39_vaq_lider(p_church_id, q.ministry_id);
  select status into v_st from app.financial_expenses where id = q.expense_id for update;
  -- VAQ_3: o ministério cancela até o pagamento (inclusive aprovado); o Financeiro é o mesmo registro
  if v_st not in ('draft','pending_approval','correction_requested','approved')
     or exists (select 1 from app.financial_expense_payments where expense_id = q.expense_id and status = 'posted')
     or exists (select 1 from app.financial_card_purchases where expense_id = q.expense_id) then
    perform app.raise_domain_error('VAQ_CLOSED', 'Pedido já pago ou encerrado: fale com a Tesouraria'); end if;
  v_motivo := private.v39_fin_reason(p_reason);
  update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = v_motivo,
    updated_at = now(), updated_by_user_account_id = v_me where id = q.expense_id;
  update app.v39_fin_expense_installments set status = 'cancelled', updated_at = now() where expense_id = q.expense_id and status = 'open';
  perform private.v39_fin_exp_log(p_church_id, q.expense_id, 'vaq_cancel', v_st, 'cancelled', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION app.validate_financial_expense_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'app'
AS $function$
declare v_account_church_id uuid; v_expense_church_id uuid; v_expense_status text; v_approved_amount numeric(16,2); v_paid_amount numeric(16,2); v_statement_church_id uuid; v_statement_status text; v_statement_amount numeric(16,2); v_statement_paid numeric(16,2);
begin
  -- VAQ_3: estornar um pagamento já lançado não é um novo pagamento (antes a despesa paga por inteiro não podia ser estornada)
  if tg_op = 'UPDATE' and old.status = 'posted' and new.status = 'reversed' and new.amount = old.amount and new.church_id = old.church_id
     and new.expense_id is not distinct from old.expense_id and new.card_statement_id is not distinct from old.card_statement_id then
    return new;
  end if;
  select church_id into v_account_church_id from app.financial_accounts where id=new.account_id;
  if v_account_church_id is distinct from new.church_id then raise exception 'Pagamento e conta devem pertencer a mesma igreja.'; end if;

  if new.payment_kind='expense' then
    select church_id,status,approved_amount into v_expense_church_id,v_expense_status,v_approved_amount from app.financial_expenses where id=new.expense_id;
    if v_expense_church_id is distinct from new.church_id then raise exception 'Pagamento e despesa devem pertencer a mesma igreja.'; end if;
    if v_expense_status not in ('approved','partially_paid') then raise exception 'Somente despesa aprovada ou parcialmente paga pode receber pagamento.'; end if;
    select coalesce(sum(amount),0) into v_paid_amount from app.financial_expense_payments where expense_id=new.expense_id and status='posted' and id<>new.id;
    if v_paid_amount+new.amount>v_approved_amount then raise exception 'Pagamento excede o valor aprovado da despesa.'; end if;
  else
    select church_id,status,statement_amount into v_statement_church_id,v_statement_status,v_statement_amount from app.financial_card_statements where id=new.card_statement_id;
    if v_statement_church_id is distinct from new.church_id then raise exception 'Pagamento e fatura devem pertencer a mesma igreja.'; end if;
    if v_statement_status not in ('closed','partially_paid') then raise exception 'Somente fatura fechada ou parcialmente paga pode ser liquidada.'; end if;
    select coalesce(sum(amount),0) into v_statement_paid from app.financial_expense_payments where card_statement_id=new.card_statement_id and status='posted' and id<>new.id;
    if v_statement_amount is not null and v_statement_paid+new.amount>v_statement_amount then raise exception 'Pagamento excede o valor da fatura.'; end if;
  end if;
  return new;
end;
$function$;
