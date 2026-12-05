-- GC_ESCALA_1B REVERTER: remove só as funções de escala (as linhas de escala gravadas FICAM; nada é apagado).
drop function if exists app.v39_gc_escala_salvar(uuid, jsonb);
drop function if exists app.v39_gc_escalas(uuid);
