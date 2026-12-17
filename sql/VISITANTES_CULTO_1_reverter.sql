-- VISITANTES_CULTO_1 · REVERTER
-- Remove só a função de leitura criada no aplicar. Nenhum dado é apagado.
-- Depois de reverter, o app volta a mostrar 0 em "Visitantes cadastrados" (comportamento anterior).
drop function if exists app.v39_event_visitors(uuid);
