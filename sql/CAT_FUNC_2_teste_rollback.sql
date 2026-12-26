-- CAT_FUNC_2: TESTE COM ROLLBACK (nada é gravado)
do $t$
declare n int; resto int;
begin
  update app.function_catalog set how_released = array['adicional'], updated_at = now()
   where how_released @> array['master','adicional'] and cardinality(how_released) = 2;
  get diagnostics n = row_count;
  select count(*) into resto from app.function_catalog where 'master' = any(how_released) and 'adicional' = any(how_released);
  raise exception 'TESTE CAT_FUNC_2 CONCLUIDO (nada foi gravado): % linhas alteradas, % com os dois selos, títulos: %', n, resto,
    (select string_agg(title, ' | ' order by sort_order) from app.function_catalog where updated_at = now());
end $t$;
