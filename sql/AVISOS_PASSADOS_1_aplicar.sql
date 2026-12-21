-- AVISOS_PASSADOS_1: aplicar depois do teste com rollback.
do $a$
declare v_fn regprocedure; d text; v_de text := 'n.notification_type not in (''kids_lembrete'', ''min_lembrete'', ''agenda_lembrete'')';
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
end $a$;
