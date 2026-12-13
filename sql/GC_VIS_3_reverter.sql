-- =====================================================================
-- GC_VIS_3 · REVERTER — volta o v39_save_person ao trecho anterior e remove private.v39_gc_vis_vinculo.
-- Os vínculos já criados pelo GC_VIS_3 ficam (nada é apagado; notes = 'GC_VIS_3: visitante cadastrado no GC').
-- =====================================================================
do $r3$
declare
  d text; n int;
  anc text := 'perform app.set_growth_group_membership(v_gc, v_id, ''participant'', v_mst, ''Atualizado no app'');';
  novo text := 'if not (v_novo and private.v39_gc_vis_vinculo(p_church_id, v_gc, v_id, p_person->>''origem'', v_mst)) then perform app.set_growth_group_membership(v_gc, v_id, ''participant'', v_mst, ''Atualizado no app''); end if; /* GC_VIS_3 */';
begin
  d := pg_get_functiondef('app.v39_save_person(uuid, jsonb)'::regprocedure);
  if position('GC_VIS_3' in d) = 0 then
    raise notice 'GC_VIS_3: v39_save_person já estava sem GC_VIS_3';
  else
    n := (length(d) - length(replace(d, novo, ''))) / length(novo);
    if n <> 1 then raise exception 'GC_VIS_3 reverter: trecho encontrado % vez(es)', n; end if;
    execute replace(d, novo, anc);
  end if;
  drop function if exists private.v39_gc_vis_vinculo(uuid, uuid, uuid, text, text);
  if position('GC_VIS_3' in pg_get_functiondef('app.v39_save_person(uuid, jsonb)'::regprocedure)) > 0 then
    raise exception 'GC_VIS_3 reverter: marca ainda presente';
  end if;
  raise notice 'GC_VIS_3 revertido';
end $r3$;
