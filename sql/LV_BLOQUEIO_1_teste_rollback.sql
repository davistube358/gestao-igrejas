-- LV_BLOQUEIO_1: teste com rollback (nada é gravado)
do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_sub uuid; v_cua uuid; v_person uuid; v_jid uuid; v_perm uuid; v_master uuid;
  v_antes text; v_hoje text; v_novo text; v_volta text; v_m text;
begin
  -- responsável apto, sem ser pastor/master nem líder/supervisor, com mais visitas na Demo
  select ua.auth_user_id, c.id, ua.person_id, j.id into v_sub, v_cua, v_person, v_jid
    from app.life_home_assignments a
    join app.life_home_journeys j on j.id = a.journey_id and j.church_id = v_demo
    join app.user_accounts ua on ua.person_id = a.responsible_person_id
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = j.church_id and c.status = 'active'
    join app.life_home_visits v on v.journey_id = j.id
   where a.status = 'active' and a.ended_at is null
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles p on p.id = u.profile_id
                      where u.church_user_access_id = c.id and p.code in ('master','pastor','president_pastor','supervisor') and (u.valid_until is null or u.valid_until > now()))
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = a.responsible_person_id and m.status = 'active'
                      and m.ended_at is null and lower(m.role_type) in ('leader','co_leader'))
   group by 1, 2, 3, 4 order by count(*) desc limit 1;
  if v_sub is null then raise exception 'sem responsável comum com visitas na Demo'; end if;
  select id into v_perm from app.permissions where module_code = 'life_home' limit 1;
  select ua.auth_user_id into v_master from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_demo and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id join app.access_profiles p on p.id = u.profile_id and p.code = 'master' limit 1;

  perform set_config('request.jwt.claims', json_build_object('sub', v_sub, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_sub::text, true);

  -- ver / registrar / leitura das visitas
  set local role authenticated;  select count(*)::text into v_antes from app.life_home_visits;  reset role;
  v_antes := private.v39_lv_pode_ver(v_demo, v_jid) || '/' || private.v39_lv_pode_registrar(v_demo, v_jid) || '/' || v_antes;

  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, justification) values (v_cua, v_perm, 'deny', 'teste');
  set local role authenticated;  select count(*)::text into v_hoje from app.life_home_visits;  reset role;
  v_hoje := private.v39_lv_pode_ver(v_demo, v_jid) || '/' || private.v39_lv_pode_registrar(v_demo, v_jid) || '/' || v_hoje;

  execute $ddl$
create or replace function private.v39_lv_bloqueado(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app'
as $q$
 select exists(
  select 1
  from app.user_accounts ua
  join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
  join app.user_permission_overrides o on o.church_user_access_id = cua.id
  join app.permissions p on p.id = o.permission_id
  where ua.person_id = p_person_id
    and p.module_code = 'life_home' and o.effect = 'deny'
    and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())
 )
$q$;
$ddl$;
  execute $ddl$
create or replace function private.has_active_life_home_assignment(p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $q$
 select exists(
  select 1
  from app.life_home_assignments a
  join app.life_home_journeys j on j.id = a.journey_id
  join app.user_accounts ua on ua.person_id = a.responsible_person_id
  where ua.auth_user_id = auth.uid()
    and a.journey_id = p_journey_id
    and a.status = 'active'
    and private.has_active_church_access(j.church_id)   -- LV_LEITURA_1: sem acesso ativo, não é responsável
    and not private.v39_lv_bloqueado(j.church_id, a.responsible_person_id)   -- LV_BLOQUEIO_1
 )
$q$
$ddl$;
  execute $ddl$
create or replace function private.v39_lv_pode_ver(p_church_id uuid, p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth'
as $q$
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
                   where x.journey_id = j.id and x.responsible_person_id = private.current_person_id()
                     and not private.v39_lv_bloqueado(p_church_id, x.responsible_person_id))   -- LV_BLOQUEIO_1
     ))
$q$
$ddl$;
  execute $ddl$
create or replace function private.v39_lv_pode_registrar(p_church_id uuid, p_journey_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth'
as $q$
 select exists (
  select 1 from app.life_home_journeys j
   where j.id = p_journey_id and j.church_id = p_church_id and app.v39_has_church_access(p_church_id)
     and (private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
          or private.v39_lv_supervisor_can(p_church_id, j.person_id)
          or (j.source_growth_group_id is not null and private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader']))
          or exists (select 1 from app.growth_group_memberships m where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                       and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
          or exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null
                       and x.status in ('pending', 'active', 'paused') and x.responsible_person_id = private.current_person_id()
                       and not private.v39_lv_bloqueado(p_church_id, x.responsible_person_id))))   -- LV_BLOQUEIO_1
$q$
$ddl$;

  set local role authenticated;  select count(*)::text into v_novo from app.life_home_visits;  reset role;
  v_novo := private.v39_lv_pode_ver(v_demo, v_jid) || '/' || private.v39_lv_pode_registrar(v_demo, v_jid) || '/' || v_novo;

  perform set_config('request.jwt.claims', json_build_object('sub', v_master, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_master::text, true);
  v_m := private.v39_lv_pode_ver(v_demo, v_jid) || '/' || private.v39_lv_pode_registrar(v_demo, v_jid);
  perform set_config('request.jwt.claims', json_build_object('sub', v_sub, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_sub::text, true);

  update app.user_permission_overrides set effect = 'allow' where church_user_access_id = v_cua and permission_id = v_perm and revoked_at is null;
  set local role authenticated;  select count(*)::text into v_volta from app.life_home_visits;  reset role;
  v_volta := private.v39_lv_pode_ver(v_demo, v_jid) || '/' || private.v39_lv_pode_registrar(v_demo, v_jid) || '/' || v_volta;

  raise exception 'TESTE LV_BLOQUEIO_1 CONCLUIDO (nada foi gravado) [ve/registra/visitas lidas]: antes=% | bloqueado HOJE=% | bloqueado COM CORRECAO=% | desbloqueado=% | Master com o responsavel bloqueado=%',
    v_antes, v_hoje, v_novo, v_volta, v_m;
end $t$;
