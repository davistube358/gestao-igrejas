-- LV_LEITURA_1: quem perdeu o acesso à igreja deixa de ler os registros de visita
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
