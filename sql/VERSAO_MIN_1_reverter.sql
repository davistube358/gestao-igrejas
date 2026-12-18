-- VERSAO_MIN_1 · REVERTER
begin;
drop function if exists app.v39_app_versao_minima();
drop table if exists app.v39_app_minimo;
commit;
