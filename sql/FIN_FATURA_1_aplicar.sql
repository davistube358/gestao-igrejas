-- Gerado por sql/gerar_fin_fatura1.py. Não editar à mão.
begin;
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_FATURA_1: ancora encontrada % vez(es) em %', n, p_fn; end if;
  execute replace(d, p_de, p_para);
end $f$;
select pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$,
$x$  /*FIN_FATURA_1*/ update app.financial_card_statements set statement_amount =
    (select purchase_amount from app.financial_card_statement_integrity where card_statement_id = s.id)
   where id = s.id;
  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$);
select pg_temp.f_troca('app.v39_fin_card_payment_reverse(uuid,uuid,text)',
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
$x$,
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
  /*FIN_FATURA_1*/ update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now(), updated_by_user_account_id = v_me
   where x.id = pay.card_statement_id and x.status = 'closed'
     and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
$x$);
-- reabre as faturas presas em 'fechada' sem pagamento
update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now()
 where x.status = 'closed'
   and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
commit;
