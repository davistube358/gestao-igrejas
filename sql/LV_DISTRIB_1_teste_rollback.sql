-- LV_DISTRIB_1 (teste com rollback): nada fica gravado. Rode no SQL Editor; o resultado esperado e o erro 'TESTE LV_DISTRIB_1 CONCLUIDO (nada foi gravado): ...'
do $t$
declare
  v_j uuid; v_ch uuid; v_r jsonb; v_n int; v_n2 int; v_p uuid; v_nt0 int; v_nt1 int; v_gc uuid;
begin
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


  /* escolhe um Lar de Vida real aguardando responsavel e com GC */
  select j.id, j.church_id into v_j, v_ch from app.life_home_journeys j
   where j.status = 'waiting_assignment' and j.source_growth_group_id is not null
     and not exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null)
   order by j.created_at limit 1;
  if v_j is null then raise exception 'TESTE FALHOU: nao ha Lar de Vida aguardando com GC de origem para testar'; end if;
  select count(*) into v_nt0 from app.notifications where notification_type = 'lar_de_vida_distribuicao';

  /* 1) com 1 dia: nada */
  update app.life_home_journeys set created_at = now() - interval '1 day' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j;
  if v_n <> 0 then raise exception 'TESTE FALHOU: avisou antes do prazo (%)', v_n; end if;

  /* 2) com 4 dias: so nivel 1 */
  update app.life_home_journeys set created_at = now() - interval '4 days' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 1;
  select count(*) into v_n2 from app.life_home_assign_alerts where journey_id = v_j and alert_level = 2;
  if v_n <> 1 or v_n2 <> 0 then raise exception 'TESTE FALHOU: 4 dias deveria ter so nivel 1 (n1=%, n2=%)', v_n, v_n2; end if;

  /* 3) repetir nao duplica */
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j;
  if v_n <> 1 then raise exception 'TESTE FALHOU: repetiu o aviso (%)', v_n; end if;

  /* 4) com exatamente 5 dias: entra o nivel 2 (supervisor), ainda sem Pastor */
  update app.life_home_journeys set created_at = now() - interval '5 days' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 2;
  select count(*) into v_n2 from app.life_home_assign_alerts where journey_id = v_j and alert_level = 3;
  if v_n <> 1 or v_n2 <> 0 then raise exception 'TESTE FALHOU: 5 dias deveria ter nivel 2 e nao 3 (n2=%, n3=%)', v_n, v_n2; end if;

  /* 4b) com 6 dias (acima de 5): entra o Pastor */
  update app.life_home_journeys set created_at = now() - interval '6 days' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 3;
  if v_n <> 1 then raise exception 'TESTE FALHOU: 6 dias deveria ter nivel 3 (%)', v_n; end if;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j;
  if v_n <> 3 then raise exception 'TESTE FALHOU: esperava 3 avisos sem duplicar (%)', v_n; end if;
  select count(*) into v_nt1 from app.notifications where notification_type = 'lar_de_vida_distribuicao';

  /* 5) quem ganha responsavel encerra o aviso */
  select m.person_id into v_p from app.growth_group_memberships m
   where m.growth_group_id = (select source_growth_group_id from app.life_home_journeys where id = v_j) and m.status = 'active' and m.ended_at is null limit 1;
  insert into app.life_home_assignments (journey_id, responsible_person_id, status, started_at, assignment_reason)
    select v_j, v_p, 'active', current_date, 'teste LV_DISTRIB_1' where v_p is not null;
  update app.life_home_journeys set status = 'in_progress' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(null);
  select count(*) into v_n from app.life_home_assign_alerts where journey_id = v_j and resolved_at is null;
  if v_n <> 0 then raise exception 'TESTE FALHOU: aviso nao foi encerrado apos atribuir responsavel (%)', v_n; end if;

  raise exception 'TESTE LV_DISTRIB_1 CONCLUIDO (nada foi gravado): avisos nivel 1, 2 (5 dias) e 3 Pastor (acima de 5), sem duplicar, encerrados ao atribuir. Notificacoes geradas no teste: %. Ultimo retorno: %', v_nt1 - v_nt0, v_r;
end $t$;
