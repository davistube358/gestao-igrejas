-- =====================================================================
-- CAD_VIS_1 · REVERTER
-- Volta app.v39_save_person e app.v39_person_legacy ao corpo de antes e retira as duas funções novas.
-- As colunas invited_by_text e registration_origin FICAM (com os dados já gravados): nada é apagado.
-- =====================================================================
create or replace function pg_temp.cv1_reverter() returns text language plpgsql as $cv1r$
declare
  d text; n int;
  p_anc text[] := array[
    $a1$and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then$a1$,
    'v_novo := true;',
    $a3$source = coalesce(nullif(p_person->>'canal',''), source),$a3$];
  p_new text[] := array[
    $b1$and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) and not private.v39_visita_janela_offline(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), ''), p_person->>'cadastradoEm') /* CAD_VIS_1 */ then$b1$,
    'v_novo := true; perform private.v39_cad_vis_origem(p_church_id, v_id, p_person); /* CAD_VIS_1 */',
    $b3$invited_by_text = case when p_person ? 'conv' and (v_novo or v_pode or invited_by_text is null) then left(nullif(btrim(p_person->>'conv'), ''), 200) else invited_by_text end, /* CAD_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$b3$];
  l_anc text[] := array[
    $l1$declare v jsonb; v_acc boolean := false;$l1$,
    $l2$if v is null then return v; end if;$l2$];
  l_new text[] := array[
    $m1$declare v jsonb; v_acc boolean := false; v_cp record; /* CAD_VIS_1 */$m1$,
    $m2$if v is null then return v; end if; /* CAD_VIS_1 inicio: "Convidado por", 1a visita/participacao e origem do cadastro */ select c.invited_by_text, c.registration_origin, c.started_at into v_cp from app.church_people c where c.church_id = p_church_id and c.person_id = p_person_id order by (c.ended_at is null) desc, c.started_at desc nulls last limit 1; v := v || jsonb_build_object('conv', case when coalesce(v->>'anonimizadoEm', '') <> '' then '' else coalesce(v_cp.invited_by_text, '') end, 'prim', coalesce(nullif(v->>'visitaIgrejaEm', ''), v_cp.started_at::text, '')) || case when v_cp.registration_origin is not null then jsonb_build_object('origem', v_cp.registration_origin) else '{}'::jsonb end; /* CAD_VIS_1 fim */$m2$];
begin
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  for i in 1 .. array_length(p_new, 1) loop
    n := (length(d) - length(replace(d, p_new[i], ''))) / length(p_new[i]);
    if n <> 1 then raise exception 'CAD_VIS_1 reverter: trecho % de app.v39_save_person encontrado % vez(es)', i, n; end if;
    d := replace(d, p_new[i], p_anc[i]);
  end loop;
  execute d;

  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  for i in 1 .. array_length(l_new, 1) loop
    n := (length(d) - length(replace(d, l_new[i], ''))) / length(l_new[i]);
    if n <> 1 then raise exception 'CAD_VIS_1 reverter: trecho % de app.v39_person_legacy encontrado % vez(es)', i, n; end if;
    d := replace(d, l_new[i], l_anc[i]);
  end loop;
  execute d;

  drop function if exists private.v39_visita_janela_offline(uuid, text, text);
  drop function if exists private.v39_cad_vis_origem(uuid, uuid, jsonb);
  return 'CAD_VIS_1 revertido (colunas mantidas)';
end $cv1r$;

select pg_temp.cv1_reverter() as resultado;
