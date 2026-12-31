-- LV_LEITURA_1: teste com rollback (nada é gravado)
do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_sub uuid; v_cua uuid; v_antes int; v_susp_hoje int; v_susp_novo int; v_volta int; v_conta int; v_master uuid; v_m1 int; v_m2 int;
begin
  -- responsável (sem ser master/pastor) com mais visitas na Demo
  select ua.auth_user_id, c.id into v_sub, v_cua
    from app.life_home_assignments a
    join app.life_home_journeys j on j.id = a.journey_id and j.church_id = v_demo
    join app.user_accounts ua on ua.person_id = a.responsible_person_id
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = j.church_id and c.status = 'active'
    join app.life_home_visits v on v.journey_id = j.id
   where a.status = 'active'
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles p on p.id = u.profile_id
                      where u.church_user_access_id = c.id and p.code in ('master','pastor') and (u.valid_until is null or u.valid_until > now()))
   group by 1, 2 order by count(*) desc limit 1;

  perform set_config('request.jwt.claims', json_build_object('sub', v_sub, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_sub::text, true);
  set local role authenticated;  select count(*) into v_antes from app.life_home_visits;  reset role;

  update app.church_user_access set status = 'suspended' where id = v_cua;
  set local role authenticated;  select count(*) into v_susp_hoje from app.life_home_visits;  reset role;

  execute $ddl$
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
$ddl$;
  set local role authenticated;  select count(*) into v_susp_novo from app.life_home_visits;  reset role;

  update app.church_user_access set status = 'active' where id = v_cua;
  set local role authenticated;  select count(*) into v_volta from app.life_home_visits;  reset role;

  -- conta suspensa (acesso à igreja ativo)
  update app.user_accounts set status = 'suspended', suspended_at = now() where auth_user_id = v_sub;
  set local role authenticated;  select count(*) into v_conta from app.life_home_visits;  reset role;

  raise exception 'TESTE LV_LEITURA_1 CONCLUIDO (nada foi gravado): ativo=% | suspenso HOJE=% | suspenso COM CORRECAO=% | reativado=% | conta suspensa=%',
    v_antes, v_susp_hoje, v_susp_novo, v_volta, v_conta;
end $t$;
