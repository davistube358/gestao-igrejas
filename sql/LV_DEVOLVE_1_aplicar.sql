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
