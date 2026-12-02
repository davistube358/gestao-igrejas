-- =====================================================================
-- FUSO_1 · APLICAR · fuso padrão do banco = Brasília (America/Sao_Paulo) (decisão do Diogo, 02/12/2026)
--   Antes: UTC. 53 funções usam "hoje" (current_date / now()::date) sem fuso e, depois das 21h de Brasília,
--   já achavam que era o dia seguinte (Financeiro, Kids, treinamentos, cadastro...).
--   Os dados não mudam: todas as colunas de data/hora são timestamptz (o instante é o mesmo).
--   Vale para as conexões NOVAS: depois de rodar, reinicie o projeto (Settings > General > Restart project)
--   para as conexões do app pegarem o fuso.
--   Reverter: FUSO_1_reverter.sql
-- =====================================================================
alter database postgres set timezone to 'America/Sao_Paulo';
