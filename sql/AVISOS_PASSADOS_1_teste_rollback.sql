-- AVISOS_PASSADOS_1: teste com rollback (nada fica gravado).
do $t$
declare v_fn regprocedure; d text; v_de text := 'n.notification_type not in (''kids_lembrete'', ''min_lembrete'', ''agenda_lembrete'')';
  v_past uuid; v_fut uuid;
begin
  /* AVISOS_PASSADOS_1: culto ou evento que ja comecou (ou foi cancelado) nao e cobrado por e-mail nem WhatsApp. */
  create function private.aviso_evento_passado(p_src text, p_id uuid, p_meta jsonb) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
    select exists (select 1 from app.church_events e
      where (e.id::text = p_meta ->> 'event_id' or e.id::text = p_meta ->> 'eventoId'
             or (p_src = 'ministry_event_staff' and e.id = (select s.event_id from app.ministry_event_staff s where s.id = p_id))
             or (p_src = 'kids_event_room_staff' and e.id = (select k.event_id from app.kids_event_room_staff s join app.kids_event_rooms k on k.id = s.event_room_id where s.id = p_id)))
        and (e.starts_at <= now() or e.status = 'cancelled')) $f$;
  revoke all on function private.aviso_evento_passado(text, uuid, jsonb) from public, anon, authenticated;
  foreach v_fn in array array['app.v39_email_avisos_claim(integer)'::regprocedure, 'private.wa_avisos_run()'::regprocedure] loop
    d := pg_get_functiondef(v_fn);
    if (length(d) - length(replace(d, v_de, ''))) / length(v_de) <> 1 then raise exception 'AVISOS_PASSADOS_1: trecho nao encontrado em %', v_fn; end if;
    execute replace(d, v_de, v_de || ' and not private.aviso_evento_passado(n.source_type, n.source_id, n.metadata)');
  end loop;
  select s.id into v_past from app.kids_event_room_staff s join app.kids_event_rooms k on k.id = s.event_room_id join app.church_events e on e.id = k.event_id where e.starts_at < now() limit 1;
  if v_past is null or not private.aviso_evento_passado('kids_event_room_staff', v_past, '{}') then raise exception 'T1 passado'; end if;
  select e.id into v_fut from app.church_events e where e.starts_at > now() and e.status <> 'cancelled' limit 1;
  if v_fut is null or private.aviso_evento_passado('x', null, jsonb_build_object('event_id', v_fut)) then raise exception 'T2 futuro'; end if;
  if private.aviso_evento_passado('life_home_journey', gen_random_uuid(), '{}') or private.aviso_evento_passado(null, null, null) then raise exception 'T3 sem evento'; end if;
  perform app.v39_email_avisos_claim(5);
  perform private.wa_avisos_run();
  if has_function_privilege('authenticated', 'private.aviso_evento_passado(text, uuid, jsonb)', 'execute') then raise exception 'T5 permissao'; end if;
  raise exception 'TESTE AVISOS_PASSADOS_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5';
end $t$;
