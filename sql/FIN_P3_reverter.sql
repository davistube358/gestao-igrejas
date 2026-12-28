-- Gerado por sql/gerar_fin_p3.py. Não editar à mão.
begin;
-- Restaura as funcoes originais; tabelas, colunas e copias ficam (nada e apagado).
drop trigger if exists v39_fin_p3_person on app.financial_movements;
drop trigger if exists v39_fin_p3_person on app.financial_commitments;
drop trigger if exists v39_fin_p3_reconciled on app.financial_movements;
drop trigger if exists v39_fin_p3_archive on app.financial_card_purchases;
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_items;
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_installments;
drop trigger if exists v39_fin_p3_approval on app.financial_expenses;
drop function if exists app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text);
drop function if exists app.v39_fin_rules_get(uuid);
drop function if exists app.v39_fin_rules_save(uuid,jsonb);
do $r$ declare r record; begin
  for r in select def from app.v39_fin_p3_backup loop execute r.def; end loop;
end $r$;
revoke all on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric) from public, anon;
grant execute on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric) to authenticated;
commit;
