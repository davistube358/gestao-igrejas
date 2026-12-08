-- =====================================================================
-- CAL_1B2 · TESTE COM ROLLBACK (aplica, confere com a líder do Kids da demo, reverte e confere o md5). NÃO GRAVA NADA.
-- =====================================================================
do $t$
declare
  v_ch uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_pastor uuid := '2ec3e943-d1b3-4c36-8da9-fdfd8a3507e9';
  v_daniela uuid := '25d6a1a8-5859-46eb-9ed9-ed772dd28b3e';
  v_min_kids uuid := '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  v_md5 text; v_md5b text; v_loc uuid; v_sala uuid; r jsonb;
begin
  select md5(prosrc) into v_md5 from pg_proc where oid = 'app.v39_kids_rooms(uuid,uuid)'::regprocedure;
  execute $APLICAR$do $cal1b2$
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
end $cal1b2$;$APLICAR$;
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age) values (v_ch, v_min_kids, 'Sala CAL1B2', 'anos', 3, 5) returning id into v_sala;
  insert into app.church_locations (church_id, name) values (v_ch, 'Local CAL1B2') returning id into v_loc;
  update app.kids_rooms set location_id = v_loc where id = v_sala;
  perform set_config('request.jwt.claims', json_build_object('sub', v_daniela, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_daniela::text, true);
  set local role authenticated;
  r := app.v39_kids_rooms(v_ch, v_min_kids);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_sala::text and x->>'localId' = v_loc::text and x->>'localNome' = 'Local CAL1B2') then
    raise exception 'FALHOU: sala sem local na lista: %', left(r::text, 400); end if;
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'id' <> v_sala::text and x ? 'localId') and jsonb_array_length(r) > 1 then
    raise exception 'FALHOU: outras salas sem a chave localId'; end if;
  update app.kids_rooms set location_id = null where id = v_sala;
  execute $REVERTER$do $cal1b2R$
declare d text; a text := $q$'motivoInativacao', r.inactivation_reason)$q$;
        b text := $q$'motivoInativacao', r.inactivation_reason, 'localId', r.location_id, 'localNome', (select l.name from app.church_locations l where l.id = r.location_id))$q$;
        k int;
begin
  d := pg_get_functiondef('app.v39_kids_rooms(uuid,uuid)'::regprocedure);
  k := (length(d) - length(replace(d, b, ''))) / length(b);
  if k <> 1 then raise exception 'CAL_1B2 reverter: trecho encontrado % vez(es)', k; end if;
  execute replace(d, b, a);
  raise notice 'CAL_1B2 revertido';
end $cal1b2R$;$REVERTER$;
  select md5(prosrc) into v_md5b from pg_proc where oid = 'app.v39_kids_rooms(uuid,uuid)'::regprocedure;
  if v_md5b <> v_md5 then raise exception 'FALHOU: corpo nao voltou ao original'; end if;
  raise exception 'TESTE CAL_1B2 CONCLUIDO (nada foi gravado): lista com local, reverter ok';
end $t$;
