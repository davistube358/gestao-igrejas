-- LV_BLOQUEIO_1: volta ao que era depois do LV_LEITURA_1
create or replace function private.has_active_life_home_assignment(p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
 select exists(
  select 1
  from app.life_home_assignments a
  join app.life_home_journeys j on j.id = a.journey_id
  join app.user_accounts ua on ua.person_id = a.responsible_person_id
  where ua.auth_user_id = auth.uid()
    and a.journey_id = p_journey_id
    and a.status = 'active'
    and private.has_active_church_access(j.church_id)   -- LV_LEITURA_1: sem acesso ativo, não é responsável
 )
$f$;

create or replace function private.v39_lv_pode_ver(p_church_id uuid, p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $f$
 select exists (
  select 1 from app.life_home_journeys j
   where j.id = p_journey_id and j.church_id = p_church_id
     and app.v39_has_church_access(p_church_id)
     and (
       private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
       or private.v39_lv_supervisor_can(p_church_id, j.person_id)
       or (j.source_growth_group_id is not null
           and (private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader'])
                or private.v39_gc_supervisor_can(j.source_growth_group_id)))
       or exists (select 1 from app.growth_group_memberships m
                   where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                     and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
       or exists (select 1 from app.life_home_assignments x
                   where x.journey_id = j.id and x.responsible_person_id = private.current_person_id())
     ))
$f$;

create or replace function private.v39_lv_pode_registrar(p_church_id uuid, p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth'
as $f$
 select exists (
  select 1 from app.life_home_journeys j
   where j.id = p_journey_id and j.church_id = p_church_id and app.v39_has_church_access(p_church_id)
     and (private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
          or private.v39_lv_supervisor_can(p_church_id, j.person_id)
          or (j.source_growth_group_id is not null and private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader']))
          or exists (select 1 from app.growth_group_memberships m where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                       and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
          or exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null
                       and x.status in ('pending', 'active', 'paused') and x.responsible_person_id = private.current_person_id())))
$f$;

drop function if exists private.v39_lv_bloqueado(uuid, uuid);
