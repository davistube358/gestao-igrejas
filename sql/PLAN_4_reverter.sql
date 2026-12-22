-- PLAN_4: desfaz. Guarde antes as revisões (app.sp_checkins) se quiser mantê-las: a tabela é removida.
begin;
drop function app.v39_sp_checkins(uuid,uuid);
drop function app.v39_sp_checkin_save(uuid,uuid,uuid,jsonb);
drop function app.v39_sp_checkin_action(uuid,uuid,uuid);
drop function app.v39_sp_history_list(uuid,uuid);
alter table app.sp_actions drop column checkin_id;
drop table app.sp_checkins;
alter table app.sp_goals drop constraint sp_goals_ministry_check;
-- falha de propósito se houver meta por ministério: troque o recorte dela antes
alter table app.sp_goals drop constraint sp_goals_area_type_check;
alter table app.sp_goals add constraint sp_goals_area_type_check check (area_type in ('church','sector','gc'));
alter table app.sp_goals drop constraint sp_goals_source_check;
alter table app.sp_goals add constraint sp_goals_source_check check (source in ('manual','active_members','net_growth','unique_visitors',
   'culto_attendance','gc_attendance','gc_participation','leaders_formed'));
create or replace function private.v39_sp_indicator(p_church_id uuid, p_source text, p_de date, p_ate date, p_area_type text default 'church', p_area_id uuid default null)
returns numeric language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v numeric; v_gcs uuid[];
begin
  if p_area_type = 'gc' then v_gcs := array[p_area_id];
  elsif p_area_type = 'sector' then select coalesce(array_agg(id), '{}') into v_gcs from app.growth_groups where church_id = p_church_id and sector_id = p_area_id;
  end if;   -- null = igreja toda
  if p_source = 'active_members' then
    select count(distinct person_id) into v from app.church_people where church_id = p_church_id
       and status in ('active','integrated','member','inactive','transferred')   -- 'closed' = cadastro excluído
       and coalesce(started_at, created_at::date) <= p_ate
       and case when ended_at is null then status in ('active','integrated','member') else ended_at > p_ate end;
  elsif p_source = 'net_growth' then
    select count(*) filter (where status in ('active','integrated','member','inactive','transferred') and coalesce(started_at, created_at::date) between p_de and p_ate)
         - count(*) filter (where status in ('inactive','transferred') and ended_at between p_de and p_ate)
      into v from app.church_people where church_id = p_church_id;
  elsif p_source = 'unique_visitors' and v_gcs is null then
    -- mesma regra de Relatórios (app.v39_event_visitors): presentes como visitante em culto/evento da igreja;
    -- cadastro excluído fora; volta de quem já estava num GC no dia não é visitante
    with b as (
      select coalesce(pe.merged_into_person_id, pe.id) pid, coalesce(x.notes, '') <> 'visita_igreja' novo,
             (e.starts_at at time zone 'America/Sao_Paulo')::date dia
        from app.church_event_participants x
        join app.church_events e on e.id = x.event_id and e.church_id = p_church_id and e.ministry_id is null
        join app.people pe on pe.id = x.person_id
       where x.participation_role = 'visitante' and x.registration_status <> 'cancelled' and x.attendance_status = 'present'
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate)
    select count(distinct b.pid) into v from b
     where exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = b.pid and cp.status <> 'closed')
       and (b.novo or not exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
             where gm.person_id = b.pid and g.church_id = p_church_id and gm.role_type = 'participant'
               and (gm.started_at is null or gm.started_at <= b.dia) and (gm.ended_at is null or gm.ended_at >= b.dia)));
  elsif p_source = 'unique_visitors' then   -- recorte de GC/setor: visitantes dos encontros
    select count(distinct coalesce(pe.merged_into_person_id, pe.id)) into v
      from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id join app.people pe on pe.id = a.person_id
     where m.church_id = p_church_id and a.participant_type = 'visitor' and a.attendance_status = 'present'
       and m.meeting_date between p_de and p_ate and m.growth_group_id = any (v_gcs);
  elsif p_source = 'culto_attendance' then
    select coalesce(sum(s.attendance_total), 0) into v from app.church_event_summaries s
      join app.church_events e on e.id = s.record_id
     where s.church_id = p_church_id and e.church_id = p_church_id and e.status <> 'cancelled'
       and (e.starts_at at time zone 'America/Sao_Paulo')::date between p_de and p_ate;
  elsif p_source = 'gc_attendance' then
    select count(*) into v from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id
     where m.church_id = p_church_id and a.attendance_status = 'present' and m.status <> 'cancelled'
       and m.meeting_date between p_de and p_ate and (v_gcs is null or m.growth_group_id = any (v_gcs));
  elsif p_source = 'gc_participation' then
    select count(distinct gm.person_id) into v from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
     where g.church_id = p_church_id and (v_gcs is null or g.id = any (v_gcs))
       and coalesce(gm.started_at::date, gm.created_at::date) <= p_ate
       and case when gm.ended_at is null then gm.status = 'active' else gm.ended_at::date > p_ate end;
  elsif p_source = 'leaders_formed' then
    select count(*) into v from (
      select gm.person_id from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
       where g.church_id = p_church_id and gm.role_type = 'leader' and (v_gcs is null or g.id = any (v_gcs))
       group by gm.person_id having min(coalesce(gm.started_at::date, gm.created_at::date)) between p_de and p_ate) x;
  end if;
  return v;
end $f$;
commit;
