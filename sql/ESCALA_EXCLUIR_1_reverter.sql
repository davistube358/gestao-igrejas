drop function if exists app.v39_min_event_schedule_delete(uuid, jsonb);
CREATE OR REPLACE FUNCTION private.v39_kids_room_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare e app.church_events; v_ev uuid;
begin
  if tg_op = 'DELETE' then perform app.raise_domain_error('KIDS_ROOM_NO_DELETE', 'Sala nao se apaga: feche ou retire com motivo'); end if;
  if tg_table_name = 'kids_event_rooms' then v_ev := old.event_id;
  else select r.event_id into v_ev from app.kids_event_rooms r where r.id = old.event_room_id; end if;
  select * into e from app.church_events where id = v_ev;
  if e.id is not null and now() > private.v39_trava_evento(e) and not private.v39_trava_liberada(e.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Evento encerrado ha mais de 24h: edicao travada. Peca ao pastor para reabrir.');
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION private.v39_kids_transfer_no_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app'
AS $function$
begin
  perform app.raise_domain_error('KIDS_TRANSFER_NO_DELETE', 'Transferencia nao se apaga: cancele ou recuse');
  return old;
end $function$;
CREATE OR REPLACE FUNCTION private.v39_min_esc_no_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app'
AS $function$
begin
  perform app.raise_domain_error('MIN_ESC_NO_DELETE', 'Nada se apaga: cancele ou retire com motivo');
  return old;
end $function$;
