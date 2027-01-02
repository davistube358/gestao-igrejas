-- Reverte FIN_EXPORT_1. A tabela dos códigos fica (nada é apagado); sem as funções, ninguém a lê.
drop function if exists app.v39_fin_export_contabil(uuid, date, date);
drop function if exists private.v39_fin_export_contabil__raw(uuid, date, date);
drop function if exists private.v39_fin_export_rateio(uuid, numeric);
drop function if exists private.v39_fin_export_composicao(uuid, int);
drop function if exists app.v39_fin_account_code_set(uuid, uuid, text);
notify pgrst, 'reload schema';
