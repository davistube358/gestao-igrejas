-- =====================================================================
-- TRAVA24_3 · REVERTER · volta as 5 funções ao estado de 06/12/2026 (antes da TRAVA24_3)
-- Efeito: encerrar de novo após reabrir volta a dar mais 24 h de edição; o ciclo do GC volta a
-- encerrar encontro reaberto; salvar com status aberto volta a reabrir culto/evento encerrado.
-- =====================================================================
begin;

--@@CORPO_INICIO
create or replace function private.v39_trava_gc(m app.growth_group_meetings) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(m.completed_at,
                  greatest(private.v39_trava_fim_dia(m.church_id, m.meeting_date), m.created_at, coalesce(m.reopened_at, '-infinity'::timestamptz)))
         + interval '24 hours'
$f$;

create or replace function private.v39_trava_evento(e app.church_events) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(e.completed_at,
                  greatest(private.v39_trava_fim_dia(e.church_id,
                             (coalesce(e.ends_at, e.starts_at) at time zone coalesce(nullif((select timezone from app.churches where id = e.church_id), ''), 'America/Sao_Paulo'))::date),
                           e.created_at, coalesce(e.reopened_at, '-infinity'::timestamptz)))
         + interval '24 hours'
$f$;

create or replace function private.v39_trava_guard_gc_meeting() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_gc(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $f$;

create or replace function private.v39_trava_guard_evento() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_evento(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Culto/evento encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $f$;

create or replace function private.v39_gc_ciclo() returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare v_m app.growth_group_meetings%rowtype; v_ini time; v_fin integer := 0; v_av integer := 0; v_err integer := 0; v_id uuid;
  begin
    for v_m in
      select m.* from app.growth_group_meetings m
       where m.status in ('planned','open') and m.meeting_date between current_date - 2 and current_date
         and exists (select 1 from app.growth_group_attendance a where a.meeting_id = m.id and a.attendance_status <> 'not_recorded')
    loop
      v_ini := coalesce(v_m.starts_at,
                 (select s.start_time from app.growth_group_schedules s
                   where s.growth_group_id = v_m.growth_group_id and coalesce(s.is_active, true)
                     and s.weekday = extract(dow from v_m.meeting_date)::int
                     and (s.valid_from is null or s.valid_from <= v_m.meeting_date)
                     and (s.valid_until is null or s.valid_until >= v_m.meeting_date)
                   order by s.start_time limit 1),
                 time '23:59');
      if localtimestamp >= v_m.meeting_date + v_ini + interval '2 hours' and now() <= private.v39_trava_gc(v_m) then
        begin
          update app.growth_group_meetings set status = 'completed', completed_at = now()
           where id = v_m.id and status in ('planned','open');
          v_fin := v_fin + 1;
        exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] encontro %: %', v_m.id, sqlerrm;
        end;
      end if;
    end loop;
    for v_id in select id from app.gc_absence_followups where status in ('contacting','life_home') loop
      begin
        perform private.v39_gc_falta_avaliar(v_id); v_av := v_av + 1;
      exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] acompanhamento %: %', v_id, sqlerrm;
      end;
    end loop;
    return jsonb_build_object('finalizados', v_fin, 'avaliados', v_av, 'erros', v_err);
  end $f$;
--@@CORPO_FIM

notify pgrst, 'reload schema';
commit;
