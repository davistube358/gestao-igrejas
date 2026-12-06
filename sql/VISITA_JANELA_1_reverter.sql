-- =====================================================================
-- VISITA_JANELA_1 · REVERTER
-- Tira os trechos VISITA_JANELA_1 do app.v39_save_person e do app.v39_save_church_event (os corpos voltam
-- exatamente ao que eram) e apaga private.v39_visita_janela_aberta, private.v39_visita_livre e app.v39_visita_livre.
-- As colunas visitor_reg_before_min / visitor_reg_after_min de app.church_events FICAM (nada é apagado):
-- sem os trechos, ninguém lê nem grava nelas. Reaplicar o _aplicar volta a usá-las.
-- =====================================================================
begin;

create or replace function pg_temp.vj1_reverter() returns text language plpgsql as $vj1r$
declare
  d text; n int; k int; v_out text := '';
  p_anc text[] := array[
    'if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then'];
  p_new text[] := array[
    $blk$/* VISITA_JANELA_1 inicio: visitante do culto só com culto/evento liberado e dentro da janela; master, pastor e supervisor fora da trava (regra da v38) */
  if not v_del
     and coalesce(p_person->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja'
     and not private.v39_visita_livre(p_church_id)
     and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then
    perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
      'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
  end if;
  /* VISITA_JANELA_1 fim */
  if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then$blk$];
  e_anc text[] := array[
    'v_released boolean := false;',
    $a$if p_payload ? 'starts_at' then$a$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id',
    'v_notes,v_actor,v_actor',
    'notes=v_notes,updated_by_user_account_id=v_actor'];
  e_new text[] := array[
    'v_released boolean := false; v_antes integer; v_depois integer; /* VISITA_JANELA_1 */',
    $b$/* VISITA_JANELA_1 inicio: minutos da janela de cadastro de visitantes (Abre/Fecha); vazio = padrão 60/120 */
  v_antes := nullif(btrim(coalesce(p_payload->>'visitor_reg_before_min', '')), '')::integer;
  v_depois := nullif(btrim(coalesce(p_payload->>'visitor_reg_after_min', '')), '')::integer;
  if (v_antes is not null and (v_antes < 0 or v_antes > 1440)) or (v_depois is not null and (v_depois < 0 or v_depois > 1440)) then
    raise exception 'EVENT_WINDOW_INVALID';
  end if;
  /* VISITA_JANELA_1 fim */
  if p_payload ? 'starts_at' then$b$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min',
    'v_notes,v_actor,v_actor,v_antes,v_depois',
    $c$notes=v_notes,updated_by_user_account_id=v_actor,visitor_reg_before_min=case when p_payload ? 'visitor_reg_before_min' then v_antes else visitor_reg_before_min end,visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end$c$];
begin
  d := pg_get_functiondef('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) = 0 then
    v_out := v_out || 'v39_save_church_event ja estava sem a janela; ';
  else
    for k in reverse array_length(e_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, e_new[k], ''))) / length(e_new[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: trecho % do v39_save_church_event encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, e_new[k], e_anc[k]);
    end loop;
    if position('VISITA_JANELA_1' in d) > 0 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: sobrou trecho no v39_save_church_event. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_church_event revertido; ';
  end if;

  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) = 0 then
    v_out := v_out || 'v39_save_person ja estava sem a trava';
  else
    for k in reverse array_length(p_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, p_new[k], ''))) / length(p_new[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: trecho % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_new[k], p_anc[k]);
    end loop;
    if position('VISITA_JANELA_1' in d) > 0 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: sobrou trecho no v39_save_person. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_person revertido';
  end if;

  drop function if exists private.v39_visita_janela_aberta(uuid, text);
  drop function if exists app.v39_visita_livre(uuid);
  drop function if exists private.v39_visita_livre(uuid);
  return v_out;
end $vj1r$;

select pg_temp.vj1_reverter() as resultado;
drop function pg_temp.vj1_reverter();

commit;

notify pgrst, 'reload schema';
