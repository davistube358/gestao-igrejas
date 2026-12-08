-- =====================================================================
-- CAL_1B2 · APLICAR — a lista de salas do Kids (app.v39_kids_rooms) passa a devolver o local da sala (localId, localNome),
-- para a tela da sala mostrar o local já escolhido. Só acrescenta duas chaves; nada sai. Depende do CAL_1B.
-- =====================================================================
do $cal1b2$
declare d text; a text := $q$'motivoInativacao', r.inactivation_reason)$q$;
        b text := $q$'motivoInativacao', r.inactivation_reason, 'localId', r.location_id, 'localNome', (select l.name from app.church_locations l where l.id = r.location_id))$q$;
        k int;
begin
  if to_regclass('app.church_locations') is null then raise exception 'CAL_1B2 precisa do CAL_1B aplicado'; end if;
  d := pg_get_functiondef('app.v39_kids_rooms(uuid,uuid)'::regprocedure);
  if position('localNome' in d) > 0 then raise exception 'CAL_1B2 ja foi aplicado'; end if;
  k := (length(d) - length(replace(d, a, ''))) / length(a);
  if k <> 1 then raise exception 'CAL_1B2: ancora de v39_kids_rooms encontrada % vez(es)', k; end if;
  execute replace(d, a, b);
  raise notice 'CAL_1B2 aplicado';
end $cal1b2$;
