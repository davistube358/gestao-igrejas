-- CAT_FUNC_2: regras que mostravam "Só Master" junto de "Adicional" passam a mostrar só "Adicional" (o texto já diz que o Master também pode)
update app.function_catalog set how_released = array['adicional'], updated_at = now()
 where how_released @> array['master','adicional'] and cardinality(how_released) = 2;
