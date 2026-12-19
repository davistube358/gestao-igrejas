-- =====================================================================
-- MIN_ESC_2 · Lembretes 24 h / 12 h / 2 h da escala dos ministérios (pg_cron, a cada 10 min) · APLICAR
-- 18/12/2026 · mesmo modelo do KIDS_13, para app.ministry_event_staff (MIN_ESC_1).
--   confirmado -> "Lembrete: você serve em ..."; aguardando -> "Responda sua escala ..." (prioridade alta); "não pode" não recebe.
--   Cada faixa (24, 12, 2) sai uma vez por escala; quem é escalado já dentro de 2 h recebe só a faixa 2.
-- Requer MIN_ESC_1 e KIDS_13 (pg_cron). Reverter: MIN_ESC_2_reverter.sql
-- =====================================================================
begin;

-- MINESC2-BODY-BEGIN
do $g$
begin
  if to_regclass('app.ministry_event_staff') is null then
    raise exception 'MIN_ESC_2 ABORTADO: MIN_ESC_1 nao aplicado. Nada foi alterado.';
  end if;
end $g$;

create or replace function private.v39_min_schedule_reminders() returns integer
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare x record; v_n integer := 0; v_falta text;
begin
  for x in
    select s.id, s.church_id, s.person_id, s.staff_role, s.response_status, s.ministry_id, m.name min_nome, e,
           case when e.starts_at - now() <= interval '2 hours' then 2 when e.starts_at - now() <= interval '12 hours' then 12 else 24 end janela
      from app.ministry_event_staff s
      join app.church_events e on e.id = s.event_id
      join app.ministries m on m.id = s.ministry_id
     where s.status = 'active' and s.response_status in ('confirmed','pending') and m.status = 'active'
       and e.status not in ('completed','cancelled') and e.starts_at > now() and e.starts_at <= now() + interval '24 hours'
  loop
    if exists (select 1 from app.notifications n where n.source_id = x.id and n.notification_type = 'min_lembrete' and n.metadata->>'janela' = x.janela::text) then
      continue;
    end if;
    v_falta := case x.janela when 2 then 'menos de 2 h' when 12 then 'menos de 12 h' else 'menos de 24 h' end;
    perform private.v39_notify(x.church_id, x.person_id, 'min_lembrete',
              case when x.response_status = 'confirmed' then 'Lembrete: você serve em ' || x.min_nome || ' em ' || v_falta else 'Responda sua escala de ' || x.min_nome || ' (em ' || v_falta || ')' end,
              private.v39_min_esc_label(x.e) || ' (' || x.staff_role || ').' ||
              case when x.response_status = 'confirmed' then ' Até lá!' else ' Confirme ou avise que não pode em "Minhas escalas".' end,
              'ministry_event_staff', x.id, jsonb_build_object('janela', x.janela, 'event_id', (x.e).id, 'ministry_id', x.ministry_id, 'resposta', x.response_status),
              case when x.janela = 2 or x.response_status = 'pending' then 'high' else 'normal' end);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $f$;
revoke all on function private.v39_min_schedule_reminders() from public;

create extension if not exists pg_cron;
do $c$
begin
  if exists (select 1 from cron.job where jobname = 'v39-min-lembretes') then perform cron.unschedule('v39-min-lembretes'); end if;
  perform cron.schedule('v39-min-lembretes', '*/10 * * * *', 'select private.v39_min_schedule_reminders()');
end $c$;
-- MINESC2-BODY-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 1 from cron.job where jobname = 'v39-min-lembretes' and active) as job_agendado,
  (select count(*) = 1 from pg_proc where proname = 'v39_min_schedule_reminders') as funcao_lembretes;
