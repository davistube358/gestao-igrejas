-- GC_ESCALA_1 REVERTER: remove só as funções. A coluna preacher_name e as linhas de escala gravadas FICAM (nada é apagado).
drop function if exists app.v39_gc_escala_salvar(uuid, jsonb, text);
drop function if exists app.v39_gc_escalas(uuid);
drop function if exists private.v39_gc_funcao_tipo(text);
