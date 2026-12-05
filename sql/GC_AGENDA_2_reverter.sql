-- GC_AGENDA_2 REVERTER: nada é apagado; inativa as agendas criadas pelo GC_AGENDA_2 que não foram alteradas depois.
update app.growth_group_schedules s set is_active = false, valid_until = greatest(s.valid_from, current_date), updated_at = now()
 where s.id in (select s2.id from app.growth_group_schedules s2 join audit.events e on e.entity_id = s2.growth_group_id::text and e.metadata->>'script' = 'GC_AGENDA_2'
                 where s2.weekday = 4 and s2.start_time = '20:00' and s2.created_at = s2.updated_at);
