-- LV_DEVOLVE_1: teste com rollback (aplica LEITURA + BLOQUEIO + DEVOLVE dentro da transação; nada é gravado)
do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_sub uuid; v_ua uuid; v_cua uuid; v_person uuid; v_jid uuid; v_perm uuid; v_master uuid; v_cen text; v_out text := '';
  v_n0 int; v_abertas int; v_st text; v_av0 int; v_av int; v_ve boolean; v_re text; v_outro uuid;
begin
  execute $z0$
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

$z0$;
  execute $z1$
-- LV_BLOQUEIO_1: o bloqueio do Lar de Vida na ficha vale também para quem já é responsável por uma casa
-- (aplicar depois do LV_LEITURA_1)
create or replace function private.v39_lv_bloqueado(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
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
$f$;
revoke all on function private.v39_lv_bloqueado(uuid, uuid) from public, anon, authenticated;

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
    and not private.v39_lv_bloqueado(j.church_id, a.responsible_person_id)   -- LV_BLOQUEIO_1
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
                   where x.journey_id = j.id and x.responsible_person_id = private.current_person_id()
                     and not private.v39_lv_bloqueado(p_church_id, x.responsible_person_id))   -- LV_BLOQUEIO_1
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
                       and x.status in ('pending', 'active', 'paused') and x.responsible_person_id = private.current_person_id()
                       and not private.v39_lv_bloqueado(p_church_id, x.responsible_person_id))))   -- LV_BLOQUEIO_1
$f$;

$z1$;
  execute $z2$
-- LV_DEVOLVE_1: quem é bloqueado sai das casas do Lar de Vida, que voltam para o líder (ou Pastor) escolher
-- (aplicar depois do LV_LEITURA_1 e do LV_BLOQUEIO_1)
create or replace function private.v39_lv_devolver(p_church_id uuid, p_person_id uuid, p_motivo text)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  r record; v_actor uuid := app.current_user_account_id(); v_n int := 0; v_novo text; v_gc uuid; v_p uuid; v_avisos int;
  v_nome text; v_quem text; v_txt text; v_hoje date := private.v39_lv_hoje();
begin
  select coalesce(preferred_name, full_name) into v_quem from app.people where id = p_person_id;
  for r in
    select a.id aid, a.started_at, j.id jid, j.person_id, j.status, j.concluded_at, j.source_growth_group_id
      from app.life_home_assignments a
      join app.life_home_journeys j on j.id = a.journey_id
     where j.church_id = p_church_id and a.responsible_person_id = p_person_id
       and a.ended_at is null and a.status in ('pending', 'active', 'paused')
     for update
  loop
    update app.life_home_assignments
       set status = 'ended', ended_at = greatest(current_date, coalesce(r.started_at, current_date)),
           end_reason = p_motivo, ended_by_user_account_id = v_actor
     where id = r.aid;
    v_novo := case when r.status in ('assigned', 'in_progress', 'paused') and r.concluded_at is null then 'waiting_assignment' else r.status end;
    update app.life_home_journeys set status = v_novo, updated_by_user_account_id = v_actor where id = r.jid;
    insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (r.jid, 'corrected', r.status, v_novo, v_actor, p_motivo,
            jsonb_build_object('origem', 'bloqueio', 'responsible_person_id', p_person_id, 'assignment_id', r.aid));
    update app.life_home_assign_alerts set notified_count = 0, resolved_at = null where journey_id = r.jid;
    v_n := v_n + 1;

    /* aviso imediato: líder e co-líder do GC; sem eles, supervisor do setor; sem supervisor, Pastor */
    v_gc := coalesce(r.source_growth_group_id, (select m.growth_group_id from app.growth_group_memberships m
              join app.growth_groups g on g.id = m.growth_group_id
             where m.person_id = r.person_id and g.church_id = p_church_id and m.status = 'active' and m.ended_at is null
             order by m.started_at desc nulls last limit 1));
    select coalesce(preferred_name, full_name) into v_nome from app.people where id = r.person_id;
    v_txt := coalesce(v_quem, 'O responsável') || ' não pode mais acompanhar o Lar de Vida de ' || coalesce(v_nome, 'uma casa')
             || '. Escolha quem seguirá com as visitas.';
    v_avisos := 0;
    for v_p in select distinct m.person_id from app.growth_group_memberships m
                where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null
                  and lower(m.role_type) in ('leader', 'co_leader') and m.person_id <> p_person_id
    loop
      v_avisos := v_avisos + private.v39_notify(p_church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida: escolha um novo responsável', v_txt,
                                                'life_home_journey', r.jid, jsonb_build_object('motivo', 'bloqueio'), 'high');
    end loop;
    if v_avisos = 0 then
      for v_p in select distinct ss.person_id from app.growth_groups g
                   join app.growth_group_sector_supervisors ss on ss.sector_id = g.sector_id and ss.ended_at is null
                  where g.id = v_gc and ss.person_id <> p_person_id
      loop
        v_avisos := v_avisos + private.v39_notify(p_church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida: escolha um novo responsável', v_txt,
                                                  'life_home_journey', r.jid, jsonb_build_object('motivo', 'bloqueio'), 'high');
      end loop;
    end if;
    if v_avisos = 0 then
      for v_p in select distinct ua.person_id from app.user_profile_assignments upa
                   join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('pastor', 'president_pastor') and ap.is_active
                   join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status = 'active' and cua.church_id = p_church_id
                   join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
                  where (upa.valid_until is null or upa.valid_until >= v_hoje) and ua.person_id is not null and ua.person_id <> p_person_id
      loop
        perform private.v39_notify(p_church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida: escolha um novo responsável', v_txt,
                                   'life_home_journey', r.jid, jsonb_build_object('motivo', 'bloqueio'), 'high');
      end loop;
    end if;
  end loop;

  update app.lv_leader_exceptions set ended_at = now(), end_reason = p_motivo, ended_by_user_account_id = v_actor
   where church_id = p_church_id and person_id = p_person_id and ended_at is null;
  return v_n;
end $f$;
revoke all on function private.v39_lv_devolver(uuid, uuid, text) from public, anon, authenticated;

create or replace function private.v39_lv_tg_bloqueio()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare r record;
begin
  /* o bloqueio nunca pode falhar por causa da devolução das casas */
  begin
    if tg_table_name = 'user_permission_overrides' then
      if not exists (select 1 from app.permissions p where p.id = new.permission_id and p.module_code = 'life_home') then return new; end if;
      for r in select cua.church_id, ua.person_id from app.church_user_access cua
                 join app.user_accounts ua on ua.id = cua.user_account_id
                where cua.id = new.church_user_access_id and ua.person_id is not null loop
        perform private.v39_lv_devolver(r.church_id, r.person_id, 'Responsável bloqueado no Lar de Vida');
      end loop;
    elsif tg_table_name = 'church_user_access' then
      for r in select ua.person_id from app.user_accounts ua where ua.id = new.user_account_id and ua.person_id is not null loop
        perform private.v39_lv_devolver(new.church_id, r.person_id, 'Responsável com acesso bloqueado');
      end loop;
    else
      for r in select cua.church_id from app.church_user_access cua where cua.user_account_id = new.id loop
        if new.person_id is not null then
          perform private.v39_lv_devolver(r.church_id, new.person_id, 'Responsável com conta bloqueada');
        end if;
      end loop;
    end if;
  exception when others then
    raise warning '[LV_DEVOLVE_1] %: %', tg_table_name, sqlerrm;
  end;
  return new;
end $f$;
revoke all on function private.v39_lv_tg_bloqueio() from public, anon, authenticated;

drop trigger if exists lv_bloqueio_override on app.user_permission_overrides;
create trigger lv_bloqueio_override after insert on app.user_permission_overrides
  for each row when (new.effect = 'deny' and new.revoked_at is null) execute function private.v39_lv_tg_bloqueio();
drop trigger if exists lv_bloqueio_acesso on app.church_user_access;
create trigger lv_bloqueio_acesso after update of status on app.church_user_access
  for each row when (new.status in ('suspended', 'revoked') and old.status is distinct from new.status) execute function private.v39_lv_tg_bloqueio();
drop trigger if exists lv_bloqueio_conta on app.user_accounts;
create trigger lv_bloqueio_conta after update of status on app.user_accounts
  for each row when (new.status in ('suspended', 'revoked') and old.status is distinct from new.status) execute function private.v39_lv_tg_bloqueio();

create or replace function private.v39_lv_apto(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = p_person_id and cua.church_id = p_church_id and coalesce(cua.status, 'active') = 'active'
                    and (cua.ended_at is null or cua.ended_at > now()) and ua.status not in ('suspended', 'revoked') and app.v39_lv_elegivel(cua.id));
$f$;

do $m$
declare v text := pg_get_functiondef('private.v39_lv_avisar_distribuicao(uuid)'::regprocedure);
begin
  if position('v_dias := v_hoje - (r.created_at at time zone ''America/Sao_Paulo'')::date;' in v) = 0 then raise exception 'LV_DEVOLVE_1: trecho não encontrado'; end if;
  execute replace(v, 'v_dias := v_hoje - (r.created_at at time zone ''America/Sao_Paulo'')::date;', 'v_dias := v_hoje - greatest((r.created_at at time zone ''America/Sao_Paulo'')::date, (select max(x.ended_at) from app.life_home_assignments x where x.journey_id = r.id)); /* LV_DEVOLVE_1 */');
end $m$;

$z2$;

  select ua.auth_user_id, ua.id, c.id, ua.person_id, j.id into v_sub, v_ua, v_cua, v_person, v_jid
    from app.life_home_assignments a
    join app.life_home_journeys j on j.id = a.journey_id and j.church_id = v_demo
    join app.user_accounts ua on ua.person_id = a.responsible_person_id
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = j.church_id and c.status = 'active'
   where a.status = 'active' and a.ended_at is null and private.v39_lv_apto(v_demo, a.responsible_person_id)
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles p on p.id = u.profile_id
                      where u.church_user_access_id = c.id and p.code in ('master','pastor','president_pastor','supervisor') and (u.valid_until is null or u.valid_until > now()))
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = a.responsible_person_id and m.status = 'active'
                      and m.ended_at is null and lower(m.role_type) in ('leader','co_leader'))
   limit 1;
  if v_sub is null then raise exception 'sem responsável comum na Demo'; end if;
  select id into v_perm from app.permissions where module_code = 'life_home' limit 1;
  select ua.auth_user_id into v_master from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_demo and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id join app.access_profiles p on p.id = u.profile_id and p.code = 'master' limit 1;
  select count(*) into v_n0 from app.life_home_assignments a join app.life_home_journeys j on j.id = a.journey_id
   where j.church_id = v_demo and a.responsible_person_id = v_person and a.ended_at is null;

  foreach v_cen in array array['bloqueio na ficha', 'acesso suspenso', 'conta suspensa'] loop
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', v_master, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_master::text, true);
      select count(*) into v_av0 from app.notifications where church_id = v_demo and source_id = v_jid;
      if v_cen = 'bloqueio na ficha' then
        perform app.v39_set_user_module_access(v_demo, v_ua, 'life_home', 'bloquear', 'teste');
      elsif v_cen = 'acesso suspenso' then
        update app.church_user_access set status = 'suspended' where id = v_cua;
      else
        update app.user_accounts set status = 'suspended', suspended_at = now() where id = v_ua;
      end if;
      select count(*) into v_abertas from app.life_home_assignments a join app.life_home_journeys j on j.id = a.journey_id
       where j.church_id = v_demo and a.responsible_person_id = v_person and a.ended_at is null;
      select status into v_st from app.life_home_journeys where id = v_jid;
      select count(*) into v_av from app.notifications where church_id = v_demo and source_id = v_jid;
      perform set_config('request.jwt.claims', json_build_object('sub', v_sub, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_sub::text, true);
      v_ve := private.v39_lv_pode_ver(v_demo, v_jid);
      perform set_config('request.jwt.claims', json_build_object('sub', v_master, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_master::text, true);
      begin
        insert into app.life_home_assignments (journey_id, responsible_person_id, status, started_at, assignment_reason)
        values (v_jid, v_person, 'active', current_date, 'teste');
        v_re := 'ACEITOU';
      exception when others then v_re := 'recusou';
      end;
      raise exception using errcode = 'P0099', message = format('[%s: casas %s->%s, situacao=%s, avisos=+%s, bloqueado ve=%s, devolver a ele=%s]',
                                                               v_cen, v_n0, v_abertas, v_st, v_av - v_av0, v_ve, v_re);
    exception when sqlstate 'P0099' then v_out := v_out || ' ' || sqlerrm;
    end;
  end loop;

  perform private.v39_lv_avisar_distribuicao(v_jid);
  raise exception 'TESTE LV_DEVOLVE_1 CONCLUIDO (nada foi gravado):%', v_out;
end $t$;
