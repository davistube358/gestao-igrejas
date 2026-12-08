-- =====================================================================
-- CAL_1B2 · REVERTER — a lista de salas do Kids volta a não devolver o local (o local da sala continua gravado).
-- =====================================================================
do $cal1b2R$
declare d text; a text := $q$'motivoInativacao', r.inactivation_reason)$q$;
        b text := $q$'motivoInativacao', r.inactivation_reason, 'localId', r.location_id, 'localNome', (select l.name from app.church_locations l where l.id = r.location_id))$q$;
        k int;
begin
  d := pg_get_functiondef('app.v39_kids_rooms(uuid,uuid)'::regprocedure);
  k := (length(d) - length(replace(d, b, ''))) / length(b);
  if k <> 1 then raise exception 'CAL_1B2 reverter: trecho encontrado % vez(es)', k; end if;
  execute replace(d, b, a);
  raise notice 'CAL_1B2 revertido';
end $cal1b2R$;
