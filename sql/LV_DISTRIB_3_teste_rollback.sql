-- LV_DISTRIB_3 (teste com rollback): nada fica gravado. Rode no SQL Editor; o resultado esperado e o erro 'TESTE LV_DISTRIB_3 CONCLUIDO (nada foi gravado): ...'
do $t$
declare
  v_j uuid; v_sec uuid; v_pastor uuid; v_sup uuid; v_r jsonb; v_n int; v_c int; v_ua uuid; v_ch uuid;
begin
create or replace function private.v39_lv_avisar_distribuicao(p_journey_id uuid default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  r record; v_hoje date := private.v39_lv_hoje(); v_dias int; v_gc uuid; v_id uuid; v_p uuid; v_n int; v_n2 int;
  v_nome text; v_txt text; v_l1 int := 0; v_l2 int := 0; v_l3 int := 0; v_semgc int := 0; v_gcinat int := 0; v_err int := 0;
  v_sec uuid; v_sempast boolean; v_excl uuid[];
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
      if not exists (select 1 from app.growth_groups g where g.id = v_gc and g.status = 'active') then
        update app.life_home_assign_alerts set resolved_at = now() where journey_id = r.id and resolved_at is null;
        v_gcinat := v_gcinat + 1; continue;
      end if;
      select coalesce(preferred_name, full_name) into v_nome from app.people where id = r.person_id;
      v_txt := 'O Lar de Vida de ' || coalesce(v_nome, 'uma pessoa') || ' está há ' || v_dias || ' dias sem responsável. Escolha quem fará as visitas.';
      select g.sector_id into v_sec from app.growth_groups g where g.id = v_gc;

      /* nivel 1: lider e co-lider do GC (refaz se saiu para 0 pessoas) */
      v_id := null;
      insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
      values (r.church_id, r.id, 1, v_dias)
      on conflict (journey_id, alert_level) do update set days_waiting = excluded.days_waiting
        where app.life_home_assign_alerts.notified_count = 0 and app.life_home_assign_alerts.resolved_at is null
      returning id into v_id;
      if v_id is not null then
        v_n := 0;
        for v_p in select distinct m.person_id from app.growth_group_memberships m
                    where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')
        loop
          v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável', v_txt,
                                          'life_home_journey', r.id, jsonb_build_object('dias', v_dias, 'nivel', 1), 'high');
        end loop;
        update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
        if v_n > 0 then v_l1 := v_l1 + 1; end if;
      end if;

      /* nivel 2: supervisor do setor; sem supervisor ativo, o pastor do setor */
      if v_dias >= r.d2 then
        v_id := null;
        insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
        values (r.church_id, r.id, 2, v_dias)
        on conflict (journey_id, alert_level) do update set days_waiting = excluded.days_waiting
          where app.life_home_assign_alerts.notified_count = 0 and app.life_home_assign_alerts.resolved_at is null
        returning id into v_id;
        if v_id is not null then
          v_n := 0; v_sempast := false;
          for v_p in select distinct ss.person_id from app.growth_group_sectors s
                       join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
                      where s.id = v_sec and s.status = 'active'
          loop
            v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável há ' || v_dias || ' dias',
                                            v_txt || ' O líder do GC já foi avisado.', 'life_home_journey', r.id,
                                            jsonb_build_object('dias', v_dias, 'nivel', 2), 'high');
          end loop;
          if v_n = 0 and not exists (select 1 from app.growth_group_sector_supervisors ss where ss.sector_id = v_sec and ss.ended_at is null) then
            v_sempast := true;
            for v_p in select distinct s.pastor_person_id from app.growth_group_sectors s
                        where s.id = v_sec and s.status = 'active' and s.pastor_person_id is not null
            loop
              v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável há ' || v_dias || ' dias',
                                              v_txt || ' O líder do GC já foi avisado e o setor está sem supervisor.', 'life_home_journey', r.id,
                                              jsonb_build_object('dias', v_dias, 'nivel', 2, 'pastorSetor', true), 'high');
            end loop;
          end if;
          update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
          if v_n > 0 then v_l2 := v_l2 + 1; end if;
        end if;
      end if;

      /* nivel 3: acima de N dias, o Pastor tambem (sem repetir quem ja recebeu o nivel 2) */
      if v_dias > r.d2 then
        v_id := null;
        insert into app.life_home_assign_alerts (church_id, journey_id, alert_level, days_waiting)
        values (r.church_id, r.id, 3, v_dias)
        on conflict (journey_id, alert_level) do update set days_waiting = excluded.days_waiting
          where app.life_home_assign_alerts.notified_count = 0 and app.life_home_assign_alerts.resolved_at is null
        returning id into v_id;
        if v_id is not null then
          v_n := 0;
          select coalesce(array_agg(distinct x.pid), '{}') into v_excl from (
            select ss.person_id pid from app.growth_group_sector_supervisors ss where ss.sector_id = v_sec and ss.ended_at is null
            union
            select s.pastor_person_id from app.growth_group_sectors s where s.id = v_sec and s.pastor_person_id is not null) x
           where exists (select 1 from app.life_home_assign_alerts a2 where a2.journey_id = r.id and a2.alert_level = 2 and a2.notified_count > 0);
          for v_p in select distinct ua.person_id from app.user_profile_assignments upa
                       join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'pastor' and ap.is_active
                       join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status = 'active' and cua.church_id = r.church_id
                       join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
                      where (upa.valid_until is null or upa.valid_until >= v_hoje) and ua.person_id is not null
                        and not (ua.person_id = any (v_excl))
          loop
            v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável há ' || v_dias || ' dias',
                                            v_txt || ' O líder do GC e o supervisor já foram avisados.', 'life_home_journey', r.id,
                                            jsonb_build_object('dias', v_dias, 'nivel', 3), 'high');
          end loop;
          update app.life_home_assign_alerts set notified_count = v_n where id = v_id;
          if v_n > 0 then v_l3 := v_l3 + 1; end if;
        end if;
      end if;
    exception when others then v_err := v_err + 1; raise warning '[LV_DISTRIB_3] jornada %: %', r.id, sqlerrm;
    end;
  end loop;
  return jsonb_build_object('lideres', v_l1, 'supervisores', v_l2, 'pastores', v_l3, 'semGc', v_semgc, 'gcInativo', v_gcinat, 'erros', v_err);
end $f$;

revoke all on function private.v39_lv_avisar_distribuicao(uuid) from public, anon, authenticated;

  /* Lar de Vida aguardando, em GC de setor ATIVO sem supervisor ativo e com pastor de setor que tem conta */
  select j.id, j.church_id, s.id, s.pastor_person_id into v_j, v_ch, v_sec, v_pastor
    from app.life_home_journeys j
    join app.growth_groups g on g.id = j.source_growth_group_id
    join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active' and s.pastor_person_id is not null
   where j.status = 'waiting_assignment'
     and not exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null)
     and not exists (select 1 from app.growth_group_sector_supervisors ss where ss.sector_id = s.id and ss.ended_at is null)
     and exists (select 1 from app.user_accounts ua where ua.person_id = s.pastor_person_id and ua.status = 'active')
   order by j.created_at limit 1;
  if v_j is null then raise exception 'TESTE FALHOU: nao ha Lar de Vida aguardando em setor sem supervisor para testar'; end if;
  select ua.id into v_ua from app.user_accounts ua where ua.person_id = v_pastor and ua.status = 'active' limit 1;

  /* estado limpo do Lar de Vida (dentro do rollback) e 5 dias de espera */
  delete from app.notifications where source_id = v_j and notification_type = 'lar_de_vida_distribuicao';
  delete from app.life_home_assign_alerts where journey_id = v_j;
  update app.life_home_journeys set created_at = now() - interval '5 days' where id = v_j;

  /* 1) setor sem supervisor: o pastor do setor recebe o nivel 2 */
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select notified_count into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 2;
  select count(*) into v_c from app.notifications where source_id = v_j and user_account_id = v_ua and (metadata->>'nivel') = '2';
  if coalesce(v_n, 0) < 1 or v_c <> 1 then raise exception 'TESTE FALHOU: pastor do setor nao recebeu o nivel 2 (notified=%, notif=%)', v_n, v_c; end if;

  /* 2) rodar de novo nao duplica */
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_c from app.notifications where source_id = v_j and user_account_id = v_ua and (metadata->>'nivel') = '2';
  if v_c <> 1 then raise exception 'TESTE FALHOU: duplicou o aviso do pastor (%)', v_c; end if;

  /* 3) 6 dias: nivel 3 nao repete para o pastor do setor que ja recebeu o nivel 2 */
  update app.life_home_journeys set created_at = now() - interval '6 days' where id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_c from app.notifications where source_id = v_j and user_account_id = v_ua and (metadata->>'nivel') = '3';
  if v_c <> 0 then raise exception 'TESTE FALHOU: pastor do setor recebeu nivel 2 e 3 (%)', v_c; end if;

  /* 4) refazer aviso sem destinatario: zera o aviso e o pastor do setor; depois volta o pastor */
  delete from app.notifications where source_id = v_j and (metadata->>'nivel') = '2';
  update app.life_home_assign_alerts set notified_count = 0 where journey_id = v_j and alert_level = 2;
  update app.growth_group_sectors set pastor_person_id = null where id = v_sec;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select notified_count into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 2;
  if v_n <> 0 then raise exception 'TESTE FALHOU: sem supervisor e sem pastor de setor deveria notificar 0 (%)', v_n; end if;
  update app.growth_group_sectors set pastor_person_id = v_pastor where id = v_sec;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select notified_count into v_n from app.life_home_assign_alerts where journey_id = v_j and alert_level = 2;
  if v_n < 1 then raise exception 'TESTE FALHOU: aviso sem destinatario nao foi refeito (%)', v_n; end if;

  /* 5) com supervisor ativo no setor: ele recebe e o pastor do setor nao e acionado no nivel 2 */
  select ua.person_id, ua.id into v_sup, v_ua from app.user_accounts ua
   where ua.status = 'active' and ua.person_id is not null and ua.person_id <> v_pastor
     and exists (select 1 from app.church_user_access c where c.user_account_id = ua.id and c.church_id = v_ch and c.status = 'active') limit 1;
  insert into app.growth_group_sector_supervisors (sector_id, person_id, started_at) values (v_sec, v_sup, current_date);
  delete from app.notifications where source_id = v_j and (metadata->>'nivel') = '2';
  update app.life_home_assign_alerts set notified_count = 0 where journey_id = v_j and alert_level = 2;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_c from app.notifications where source_id = v_j and user_account_id = v_ua and (metadata->>'nivel') = '2';
  if v_c <> 1 then raise exception 'TESTE FALHOU: supervisor do setor nao recebeu o nivel 2 (%)', v_c; end if;
  select count(*) into v_c from app.notifications n join app.user_accounts u on u.id = n.user_account_id
   where n.source_id = v_j and (n.metadata->>'nivel') = '2' and u.person_id = v_pastor;
  if v_c <> 0 then raise exception 'TESTE FALHOU: pastor do setor foi avisado mesmo com supervisor (%)', v_c; end if;

  /* 6) GC encerrado: nao conta e nao avisa; aviso aberto fica resolvido */
  update app.growth_groups set status = 'closed', ended_at = current_date where id = (select source_growth_group_id from app.life_home_journeys where id = v_j);
  delete from app.notifications where source_id = v_j and notification_type = 'lar_de_vida_distribuicao';
  update app.life_home_assign_alerts set resolved_at = null, notified_count = 0 where journey_id = v_j;
  v_r := private.v39_lv_avisar_distribuicao(v_j);
  select count(*) into v_c from app.notifications where source_id = v_j and notification_type = 'lar_de_vida_distribuicao';
  if v_c <> 0 or (v_r->>'gcInativo')::int < 1 then raise exception 'TESTE FALHOU: GC encerrado foi avisado (notif=%, ret=%)', v_c, v_r; end if;
  select count(*) into v_c from app.life_home_assign_alerts where journey_id = v_j and resolved_at is null;
  if v_c <> 0 then raise exception 'TESTE FALHOU: aviso do GC encerrado nao foi resolvido (%)', v_c; end if;

  raise exception 'TESTE LV_DISTRIB_3 CONCLUIDO (nada foi gravado): setor sem supervisor avisa o pastor do setor, nao duplica, nivel 3 nao repete quem recebeu o 2, aviso vazio e refeito, com supervisor so ele recebe, GC encerrado fica fora. Ultimo retorno: %', v_r;
end $t$;
