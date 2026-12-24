-- ESCALA_EXCLUIR_1: excluir a escala de um culto (rascunho ou publicada). A pedido do dono: apaga de verdade, sem historico.
-- Excecao a "nada e apagado", valida SO dentro desta funcao (marca local app.escala_apagar).
create or replace function private.v39_min_esc_no_delete()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  if coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
  perform app.raise_domain_error('MIN_ESC_NO_DELETE', 'Nada se apaga: cancele ou retire com motivo');
  return old;
end $f$;

create or replace function private.v39_kids_transfer_no_delete()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  if coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
  perform app.raise_domain_error('KIDS_TRANSFER_NO_DELETE', 'Transferencia nao se apaga: cancele ou recuse');
  return old;
end $f$;

create or replace function private.v39_kids_room_guard()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare e app.church_events; v_ev uuid;
begin
  if tg_op = 'DELETE' then
    if tg_table_name = 'kids_event_room_staff' and coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
    perform app.raise_domain_error('KIDS_ROOM_NO_DELETE', 'Sala nao se apaga: feche ou retire com motivo');
  end if;
  if tg_table_name = 'kids_event_rooms' then v_ev := old.event_id;
  else select r.event_id into v_ev from app.kids_event_rooms r where r.id = old.event_room_id; end if;
  select * into e from app.church_events where id = v_ev;
  if e.id is not null and now() > private.v39_trava_evento(e) and not private.v39_trava_liberada(e.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Evento encerrado ha mais de 24h: edicao travada. Peca ao pastor para reabrir.');
  end if;
  return new;
end $f$;

create or replace function app.v39_min_event_schedule_delete(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_min uuid := nullif(p->>'ministerioId','')::uuid; v_ev uuid := nullif(p->>'eventoId','')::uuid;
  m app.ministries; e app.church_events; v_ids uuid[]; v_avisar uuid[]; v_pes uuid;
begin
  select * into m from app.ministries where id = v_min and church_id = p_church_id;
  if m.kind = 'kids' then
    m := private.v39_kids_need(p_church_id, v_min, 'ministries.schedules.manage');
    e := private.v39_kids_event_ok(p_church_id, v_min, v_ev);
  else
    m := private.v39_min_esc_need(p_church_id, v_min, 'leader');
    e := private.v39_min_esc_event_ok(p_church_id, v_min, v_ev);
  end if;
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  if now() > private.v39_trava_evento(e) and not private.v39_trava_liberada(e.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Evento encerrado ha mais de 24h: edicao travada. Peca ao pastor para reabrir.');
  end if;
  perform set_config('app.escala_apagar', 'on', true);
  if m.kind = 'kids' then
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(distinct s.person_id) filter (where s.status = 'active'), '{}') into v_ids, v_avisar
      from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id where r.event_id = e.id and s.church_id = p_church_id;
    delete from app.kids_staff_transfers where staff_id = any (v_ids) or new_staff_id = any (v_ids);
    delete from app.notifications where church_id = p_church_id and source_type = 'kids_event_room_staff' and source_id = any (v_ids);
    delete from app.kids_event_room_staff where id = any (v_ids);
  else
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(distinct s.person_id) filter (where s.status = 'active' and s.published_at is not null), '{}') into v_ids, v_avisar
      from app.ministry_event_staff s where s.event_id = e.id and s.ministry_id = m.id and s.church_id = p_church_id;
    delete from app.ministry_staff_transfers where staff_id = any (v_ids) or new_staff_id = any (v_ids);
    delete from app.notifications where church_id = p_church_id and source_type = 'ministry_event_staff' and source_id = any (v_ids);
    delete from app.ministry_event_staff where id = any (v_ids);
  end if;
  perform set_config('app.escala_apagar', 'off', true);
  -- quem ja tinha sido avisado precisa saber que nao esta mais escalado
  if e.starts_at > now() then
    foreach v_pes in array v_avisar loop
      perform private.v39_notify(p_church_id, v_pes, case when m.kind = 'kids' then 'kids_escala_removida' else 'min_escala_removida' end,
        'Escala excluída: ' || m.name, private.v39_min_esc_label(e) || ': a escala foi excluída.', 'church_events', e.id,
        jsonb_build_object('event_id', e.id, 'ministry_id', m.id));
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'apagadas', coalesce(array_length(v_ids, 1), 0));
end $f$;
revoke all on function app.v39_min_event_schedule_delete(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_event_schedule_delete(uuid, jsonb) to authenticated;
