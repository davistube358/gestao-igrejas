-- =====================================================================
-- NIVEL_PESSOA_1 · REVERTER
-- Tira as funções (o app volta a mostrar o nível só de quem tem usuário).
-- A coluna level_code e o histórico FICAM (nada é apagado); sem as funções, ninguém lê nem grava por eles.
-- =====================================================================
drop function if exists app.v39_person_levels(uuid);
drop function if exists app.v39_person_level_set(uuid, uuid, text, text);
drop function if exists private.v39_nivel_usuario(uuid, uuid);
