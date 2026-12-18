-- VERSAO_MIN_1 · DEFINIR a revisao minima (rode quando quiser FORCAR a atualizacao de todos os aparelhos)
-- Troque 10 pela revisao desejada: igual ao window.G2_REV do app ja publicado (app/app.js). Para desligar: 0.
update app.v39_app_minimo set min_rev = 10, updated_at = now() where id = 1;
select min_rev, updated_at from app.v39_app_minimo;
