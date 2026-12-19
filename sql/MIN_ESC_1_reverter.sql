-- =====================================================================
-- MIN_ESC_1 · REVERTER (só se NÃO houver dados). Aborta se já existir indisponibilidade ou escala gravada:
-- nada se apaga neste sistema; com dados, inative/retire pelo app em vez de reverter.
-- =====================================================================
begin;
do $g$
begin
  if exists (select 1 from app.ministry_unavailable_days) or exists (select 1 from app.ministry_event_staff) then
    raise exception 'REVERTER MIN_ESC_1 ABORTADO: ja existem dias marcados ou escalas gravadas. Nada foi alterado.';
  end if;
end $g$;
drop trigger if exists trg_v39_min_esc_membership_exit on app.ministry_memberships;
drop function if exists private.v39_min_esc_membership_exit();
drop function if exists app.v39_min_unavail_my(uuid, uuid);
drop function if exists app.v39_min_unavail_set(uuid, jsonb);
drop function if exists app.v39_min_unavail_team(uuid, uuid, date, date);
drop function if exists app.v39_min_event_staff(uuid, uuid, uuid);
drop function if exists app.v39_min_event_staff_set(uuid, jsonb);
drop function if exists app.v39_min_schedule_summary(uuid, uuid);
drop function if exists app.v39_min_my_schedule(uuid);
drop function if exists app.v39_min_schedule_respond(uuid, jsonb);
drop function if exists app.v39_min_schedule_whatsapp_sent(uuid, jsonb);
drop function if exists private.v39_min_staff_json(uuid, boolean);
drop function if exists private.v39_min_esc_na_equipe(uuid, uuid);
drop function if exists private.v39_min_esc_me();
drop function if exists private.v39_min_esc_label(app.church_events);
drop function if exists private.v39_min_esc_event_ok(uuid, uuid, uuid);
drop function if exists private.v39_min_esc_need(uuid, uuid, text);
drop function if exists private.v39_min_tz(uuid);
drop table if exists app.ministry_event_staff;
drop table if exists app.ministry_unavailable_days;
drop function if exists private.v39_min_esc_no_delete();
commit;
notify pgrst, 'reload schema';
