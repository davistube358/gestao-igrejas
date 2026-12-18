-- LV_DISTRIB_1: aviso quando o Lar de Vida fica sem responsavel (aguardando distribuicao).
--   Prazo: assign_alert_days (padrao 3 dias) contado da criacao do Lar de Vida (dia de Sao Paulo).
--   Nivel 1: passou o prazo -> lider e co-lider do GC (GC de origem; sem origem, o GC ativo da pessoa).
--   Nivel 2: assign_supervisor_days (padrao 5) dias sem responsavel -> supervisor do setor.
--   Nivel 3: ACIMA de assign_supervisor_days dias (6 ou mais) -> Pastor (perfil de acesso 'pastor' ativo na igreja).
--   Cada aviso sai uma vez por Lar de Vida e nivel. Nao altera v39_lv_avisar (visita atrasada).
--   Lar de Vida sem GC nenhum nao tem a quem avisar: fica fora e aparece em 'semGc' no retorno.
begin;

alter table app.life_home_settings
  add column if not exists assign_alert_days smallint not null default 3;
alter table app.life_home_settings
  drop constraint if exists life_home_settings_assign_alert_check;
alter table app.life_home_settings
  add constraint life_home_settings_assign_alert_check check (assign_alert_days between 1 and 60);
alter table app.life_home_settings
  add column if not exists assign_supervisor_days smallint not null default 5;
alter table app.life_home_settings
  drop constraint if exists life_home_settings_assign_supervisor_check;
alter table app.life_home_settings
  add constraint life_home_settings_assign_supervisor_check check (assign_supervisor_days between 1 and 60);
comment on column app.life_home_settings.assign_supervisor_days is 'LV_DISTRIB_1: dias sem responsavel para avisar o supervisor do setor; acima disso avisa tambem o Pastor';
comment on column app.life_home_settings.assign_alert_days is 'LV_DISTRIB_1: dias com o Lar de Vida sem responsavel para avisar o lider do GC';

create table if not exists app.life_home_assign_alerts (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  journey_id uuid not null references app.life_home_journeys(id) on update restrict on delete restrict,
  alert_level smallint not null check (alert_level in (1, 2, 3)),
  days_waiting integer not null,
  notified_count integer not null default 0,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  constraint life_home_assign_alerts_unique unique (journey_id, alert_level)
);
alter table app.life_home_assign_alerts enable row level security;
revoke all on app.life_home_assign_alerts from anon, authenticated;

create or replace function private.v39_lv_avisar_distribuicao(p_journey_id uuid default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  r record; v_hoje date := private.v39_lv_hoje(); v_dias int; v_gc uuid; v_id uuid; v_p uuid; v_n int;
  v_nome text; v_txt text; v_l1 int := 0; v_l2 int := 0; v_l3 int := 0; v_semgc int := 0; v_err int := 0;
begin
  /* quem ganhou responsavel (ou saiu de "aguardando") encerra o aviso */
  update app.life_home_assign_alerts a set resolved_at = now()
   where a.resolved_at is null
     and not exists (select 1 from app.life_home_journeys j where j.id = a.journey_id and j.status = 'waiting_assignment'
                      and not exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null));

  for r in
    select j.id, j.church_id, j.person_id, j.source_growth_group_id, j.created_at,
           coalesce(st.assign_alert_days, 3) d1, coalesce(st.assign_supervisor_days, 5) d2
      from app.life_home_journeys j
      left join app.life_home_settings st on st.church_id = j.church_id and st.is_active
     where j.status = 'waiting_assignment'
       and (p_journey_id is null or j.id = p_journey_id)
       and not exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null)
  loop
    begin
      v_dias := v_hoje - (r.created_at at time zone 'America/Sao_Paulo')::date;
      continue when v_dias < r.d1;
      v_gc := coalesce(r.source_growth_group_id, (select m.growth_group_id from app.growth_group_memberships m
                         join app.growth_groups g on g.id = m.growth_group_id
                        where m.person_id = r.person_id and g.church_id = r.church_id and m.status = 'active' and m.ended_at is null
                        order by m.started_at desc nulls last limit 1));
      if v_gc is null then v_semgc := v_semgc + 1; continue; end if;
      select coalesce(preferred_name, full_name) into v_nome from app.people where id = r.person_id;
      v_txt := 'O Lar de Vida de ' || coalesce(v_nome, 'uma pessoa') || ' está há ' || v_dias || ' dias sem responsável. Escolha quem fará as visitas.';

      /* nivel 1: lider e co-lider do GC */
      v_id := null;
      insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
      values (r.church_id, r.id, 1, v_dias) on conflict (journey_id, alert_level) do nothing returning id into v_id;
      if v_id is not null then
        v_n := 0;
        for v_p in select distinct m.person_id from app.growth_group_memberships m
                    where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')
        loop
          v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável', v_txt,
                                          'life_home_journey', r.id, jsonb_build_object('dias', v_dias, 'nivel', 1), 'high');
        end loop;
        update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
        v_l1 := v_l1 + 1;
      end if;

      /* nivel 2: supervisor do setor, a partir de N dias */
      if v_dias >= r.d2 then
        v_id := null;
        insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
        values (r.church_id, r.id, 2, v_dias) on conflict (journey_id, alert_level) do nothing returning id into v_id;
        if v_id is not null then
          v_n := 0;
          for v_p in select distinct ss.person_id from app.growth_groups g
                       join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active'
                       join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
                      where g.id = v_gc
          loop
            v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável há ' || v_dias || ' dias',
                                            v_txt || ' O líder do GC já foi avisado.', 'life_home_journey', r.id,
                                            jsonb_build_object('dias', v_dias, 'nivel', 2), 'high');
          end loop;
          update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
          v_l2 := v_l2 + 1;
        end if;
      end if;

      /* nivel 3: acima de N dias, o Pastor tambem */
      if v_dias > r.d2 then
        v_id := null;
        insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
        values (r.church_id, r.id, 3, v_dias) on conflict (journey_id, alert_level) do nothing returning id into v_id;
        if v_id is not null then
          v_n := 0;
          for v_p in select distinct ua.person_id from app.user_profile_assignments upa
                       join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'pastor' and ap.is_active
                       join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status = 'active' and cua.church_id = r.church_id
                       join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
                      where (upa.valid_until is null or upa.valid_until >= v_hoje) and ua.person_id is not null
          loop
            v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável há ' || v_dias || ' dias',
                                            v_txt || ' O líder do GC e o supervisor já foram avisados.', 'life_home_journey', r.id,
                                            jsonb_build_object('dias', v_dias, 'nivel', 3), 'high');
          end loop;
          update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
          v_l3 := v_l3 + 1;
        end if;
      end if;
    exception when others then v_err := v_err + 1; raise warning '[LV_DISTRIB_1] jornada %: %', r.id, sqlerrm;
    end;
  end loop;
  return jsonb_build_object('lideres', v_l1, 'supervisores', v_l2, 'pastores', v_l3, 'semGc', v_semgc, 'erros', v_err);
end $f$;

revoke all on function private.v39_lv_avisar_distribuicao(uuid) from public, anon, authenticated;

do $c$ begin
  if exists (select 1 from cron.job where jobname = 'v39-lv-distribuicao') then perform cron.unschedule('v39-lv-distribuicao'); end if;
  perform cron.schedule('v39-lv-distribuicao', '20 * * * *', 'select private.v39_lv_avisar_distribuicao()');
end $c$;

commit;
