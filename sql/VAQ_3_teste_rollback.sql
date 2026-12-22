-- VAQ_3 · TESTE COM ROLLBACK: aplica, testa e termina em erro de propósito (nada fica gravado).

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

-- ───────── TESTE (desfeito pelo raise no final) ─────────
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; mi uuid := 'e4737807-572d-4903-985c-1e85ef1602bb';
  lid uuid := '93d0a138-871e-46d2-ba10-aca286851114'; mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  q uuid; e uuid; m record; pg uuid; mov uuid; n int; ok text := '';
  pa record; conta uuid; forma uuid; quem uuid;
begin
  -- líder cancela pedido já aprovado
  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  set local role authenticated;
  q := (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', 'item A', 'porque', 'teste', 'valor', 50, 'chave', 'v3a'))->>'id')::uuid;
  reset role; select expense_id into e from app.v39_vaq_pedido where id = q;
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true); set local role authenticated;
  perform app.v39_fin_expense_decide(c, e, 'approve', null, null);
  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  perform app.v39_vaq_pedido_cancelar(c, q, 'não vamos comprar');
  reset role;
  if (select status from app.financial_expenses where id = e) <> 'cancelled' then raise exception 'FALHOU T1'; end if;
  ok := ok||'T1 ministerio cancela aprovado e reflete no financeiro; ';

  -- o Pastor da igreja do pedido real (não é Tesouraria nem autor) cancela
  select x.*, ua.auth_user_id into pa from (select * from app.financial_expenses where id = '83eca022-bf78-47e3-b604-8498466ec4b6') x
    join app.church_user_access a on a.church_id = x.church_id and a.status = 'active'
    join app.user_accounts ua on ua.id = a.user_account_id join app.people p on p.id = ua.person_id and p.full_name = 'Rafael Henrique Ferreira' limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', pa.auth_user_id, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pa.auth_user_id::text, true); set local role authenticated;
  perform app.v39_fin_expense_decide(pa.church_id, pa.id, 'approve', null, null);
  perform app.v39_fin_expense_cancel(pa.church_id, pa.id, 'teste do pastor');
  reset role;
  if (select status from app.financial_expenses where id = pa.id) <> 'cancelled' then raise exception 'FALHOU T2'; end if;
  select count(*) into n from app.notifications where notification_type = 'pedido_ministerio' and title = 'Pedido cancelado' and church_id = pa.church_id and created_at >= now();
  if n < 1 then raise exception 'FALHOU T3 aviso'; end if;
  ok := ok||'T2-3 pastor aprova e cancela, lider avisado; ';

  -- pago e conciliado: não apaga. Na igreja do pedido real (tem conta bancária); o pagamento é lançado só dentro deste teste
  reset role;
  select q0.church_id, q0.ministry_id, ua.auth_user_id into m from app.v39_vaq_pedido q0 join app.financial_expenses x on x.id = q0.expense_id
    join app.user_accounts ua on ua.id = x.created_by_user_account_id where x.id = pa.id;
  c := m.church_id; mi := m.ministry_id; mst := m.auth_user_id;   -- autor do pedido real: master e Tesouraria
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true); set local role authenticated;
  q := (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', 'item B', 'porque', 'teste', 'valor', 60, 'chave', 'v3b'))->>'id')::uuid;
  reset role; select expense_id into e from app.v39_vaq_pedido where id = q;
  perform set_config('request.jwt.claims', json_build_object('sub', pa.auth_user_id, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pa.auth_user_id::text, true); set local role authenticated;
  perform app.v39_fin_expense_decide(c, e, 'approve', null, null);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
  select id into conta from app.financial_accounts where church_id = c limit 1;
  select id into forma from app.financial_payment_methods order by (church_id = c) desc nulls last limit 1;
  select id into quem from app.user_accounts where auth_user_id = mst;
  insert into app.financial_expense_payments (id, church_id, expense_id, payment_kind, payment_date, amount, account_id, payment_method_id, evidence_file_id, status, idempotency_key, created_at, updated_at, created_by_user_account_id, updated_by_user_account_id)
  values (gen_random_uuid(), c, e, 'expense', current_date, 60, conta, forma, (select id from app.files order by (church_id = c) desc nulls last limit 1), 'draft', 'v3pay', now(), now(), quem, quem) returning id into pg;
  perform app.post_financial_expense_payment(pg, quem);
  select pg as pg, e as expense_id, financial_movement_id as mov, c as church_id into m from app.financial_expense_payments where id = pg;
  update app.financial_movements set status = 'reconciled', reconciled_at = coalesce(reconciled_at, now()) where id = m.mov;
  -- o ministério (líder, sem Tesouraria) não cancela pago/conciliado
  perform set_config('request.jwt.claims', json_build_object('sub', pa.auth_user_id, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pa.auth_user_id::text, true); set local role authenticated;
  begin perform app.v39_fin_expense_cancel(m.church_id, m.expense_id, 'teste pastor'); raise exception 'FALHOU T4';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; ok := ok||'T4 pastor nao cancela conciliado; '; end;
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
  begin perform app.v39_vaq_pedido_cancelar(m.church_id, q, 'teste ministerio'); raise exception 'FALHOU T5';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; ok := ok||'T5 ministerio nao cancela conciliado; '; end;
  -- a Tesouraria pode: estorna o pagamento conciliado e cancela
  perform app.v39_fin_payment_reverse(m.church_id, m.pg, 'teste estorno');
  perform app.v39_fin_expense_cancel(m.church_id, m.expense_id, 'teste cancelar');
  reset role;
  if (select status from app.financial_expenses where id = m.expense_id) <> 'cancelled' then raise exception 'FALHOU T6'; end if;
  ok := ok||'T6 tesouraria estorna conciliado e cancela; ';
  set local role authenticated;
  if not exists (select 1 from jsonb_array_elements(app.v39_vaq_painel(m.church_id, mi)->'pedidos') x where x->>'id' = q::text and x->>'status' = 'cancelled' and x->>'motivo' = 'teste cancelar') then raise exception 'FALHOU T7'; end if;
  reset role;
  ok := ok||'T7 ministerio ve cancelado com o motivo; ';
  raise exception 'TESTE VAQ_3 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
