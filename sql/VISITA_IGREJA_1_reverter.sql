-- =====================================================================
-- VISITA_IGREJA_1 · REVERTER
-- Tira os trechos VISITA_IGREJA_1 do app.v39_save_person e do app.v39_person_legacy (os corpos voltam exatamente ao
-- que eram), apaga app.v39_registrar_visita_igreja e private.v39_visitas_igreja_json e devolve ao navegador a
-- app.v39_record_church_visit (como estava). As presenças de visitante já gravadas nos cultos FICAM (nada é apagado).
-- Rodar ANTES do reverter do VISITA_JANELA_1, se for desfazer os dois.
-- =====================================================================
begin;

create or replace function pg_temp.vig1_reverter() returns text language plpgsql as $vig1r$
declare
  d text; n int; k int; v_out text := '';
  p_anc text[] := array['v_novo := true;'];
  p_new text[] := array[$p$v_novo := true;
    /* VISITA_IGREJA_1 inicio: a 1ª visita fica como presença do visitante no culto (conta as visitas) */
    if lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja' then
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      select e.id, v_id, 'visitante', 'confirmed', 'present', now(), 'cadastro_visitante', v_actor, v_actor
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.id::text = btrim(coalesce(p_person->>'eventoId', ''))
      on conflict (event_id, person_id) do nothing;
    end if;
    /* VISITA_IGREJA_1 fim */$p$];
  l_anc text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id);'];
  l_new text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id); if v is not null then v := v || private.v39_visitas_igreja_json(p_church_id, p_person_id); end if;   /* VISITA_IGREJA_1 */'];
begin
  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) = 0 then
    v_out := v_out || 'v39_person_legacy ja estava sem as visitas; ';
  else
    for k in reverse array_length(l_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, l_new[k], ''))) / length(l_new[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: trecho % do v39_person_legacy encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, l_new[k], l_anc[k]);
    end loop;
    if position('VISITA_IGREJA_1' in d) > 0 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: sobrou trecho no v39_person_legacy. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_person_legacy revertido; ';
  end if;

  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) = 0 then
    v_out := v_out || 'v39_save_person ja estava sem a 1a visita';
  else
    for k in reverse array_length(p_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, p_new[k], ''))) / length(p_new[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: trecho % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_new[k], p_anc[k]);
    end loop;
    if position('VISITA_IGREJA_1' in d) > 0 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: sobrou trecho no v39_save_person. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_person revertido';
  end if;

  drop function if exists app.v39_registrar_visita_igreja(uuid, uuid, uuid);
  drop function if exists private.v39_visitas_igreja_json(uuid, uuid);
  grant execute on function app.v39_record_church_visit(uuid, uuid, date, text) to authenticated;
  return v_out;
end $vig1r$;

select pg_temp.vig1_reverter() as resultado;
drop function pg_temp.vig1_reverter();

commit;

notify pgrst, 'reload schema';
