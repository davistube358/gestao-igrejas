do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001'; v text := ''; r record; n int;
begin
  for r in select * from (values
    ('escala', $q$update app.ministry_event_staff set status='removed', removed_at=now(), removed_reason='teste' where id=(select id from app.ministry_event_staff where church_id=$1 and status='active' limit 1)$q$),
    ('escala_kids', $q$update app.kids_event_room_staff set status='removed', removed_at=now(), removed_reason='teste' where id=(select id from app.kids_event_room_staff where church_id=$1 and status='active' limit 1)$q$),
    ('escala_culto', $q$update app.worship_service_assignments set status='cancelled', cancellation_reason='teste' where id=(select a.id from app.worship_service_assignments a join app.church_people c on c.person_id=a.person_id and c.church_id=$1 limit 1)$q$),
    ('evento', $q$update app.church_events set responsible_person_id=null where id=(select id from app.church_events where church_id=$1 and responsible_person_id is not null limit 1)$q$),
    ('reuniao', $q$update app.general_meetings set responsible_person_id=null where id=(select id from app.general_meetings where church_id=$1 limit 1)$q$),
    ('anfitriao', $q$update app.growth_group_meetings set host_person_id=null where id=(select e.id from app.growth_group_meetings e join app.growth_groups g on g.id=e.growth_group_id where g.church_id=$1 limit 1)$q$),
    ('turma', $q$update app.institute_offering_staff set status='ended', valid_until=now() where id=(select s.id from app.institute_offering_staff s join app.church_people c on c.person_id=s.person_id and c.church_id=$1 where s.status='active' limit 1)$q$),
    ('profissional', $q$update app.institute_health_professionals set status='inactive' where id=(select id from app.institute_health_professionals where church_id=$1 limit 1)$q$),
    ('acao', $q$update app.sp_actions set responsible_person_id=null where id=(select id from app.sp_actions where church_id=$1 limit 1)$q$),
    ('conversa', $q$update app.atend_conversations set assigned_user_account_id=null, status=case when status='human' then 'waiting' else status end where id=(select id from app.atend_conversations where church_id=$1 and status<>'closed' limit 1)$q$),
    ('discipulado', $q$update app.leadership_relationships set status='ended', end_reason='teste', ended_at=greatest(current_date, started_at::date) where id=(select id from app.leadership_relationships where church_id=$1 and status='active' limit 1)$q$),
    ('equipe_lider', $q$update app.ministry_teams set leader_person_id=null where id=(select t.id from app.ministry_teams t join app.ministries m on m.id=t.ministry_id where m.church_id=$1 limit 1)$q$)
  ) x(nome, sql) loop
    begin execute r.sql using v_demo; get diagnostics n = row_count; v := v || r.nome || '=' || case when n>0 then 'ok' else 'sem dado' end || '; ';
    exception when others then v := v || r.nome || '=ERRO ' || sqlerrm || '; '; end;
  end loop;
  raise exception 'TESTE RAMOS (nada foi gravado): %', v;
end $t$;
