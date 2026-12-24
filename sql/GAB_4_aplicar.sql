-- GAB_4 · Gabinete: Visão geral (pendências, indicadores, Hoje, planejamento, mensagem) e visitantes de Relatórios.
-- Só cria funções de leitura: nenhuma tabela, coluna, policy ou dado muda. Exige GAB_1 a GAB_3 (e PLAN_1..5, PUBLICO, CAL_1B, BLOQUEIO_1).
-- Testar antes com GAB_4_teste_rollback.sql. Reversão: GAB_4_reverter.sql. Rodar o arquivo inteiro de uma vez.
-- As linhas "-->" separam os comandos (o teste com rollback é gerado a partir delas).

set local lock_timeout = '3s';
-->
-- Fila do pastor sem GC: a mesma conta na pendência e no cartão Visitantes (nulo para quem não é Pastor/Master)
create or replace function private.v39_gab_fila(p_church_id uuid)
returns int language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select case when private.has_active_profile_in_church(p_church_id, array['master','pastor']) then (
    select count(*)::int from app.person_gc_routing r
     where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'pastor'
       and exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = r.person_id and cp.status not in ('closed','inactive','transferred'))
       and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                        where g.church_id = p_church_id and m.person_id = r.person_id and m.status = 'active' and m.ended_at is null)) end
$f$;
-->
revoke all on function private.v39_gab_fila(uuid) from public, anon, authenticated;
-->
-- Pendências que dependem de quem está olhando. Cada uma só entra com a permissão própria; as regras são as das telas de destino.
create or replace function app.v39_gab_pending(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := private.v39_gab_me(p_church_id);   -- recusa quem não tem acesso ativo
  v_ua uuid := app.current_user_account_id();
  v_hoje date; v_itens jsonb := '[]'::jsonb; v_n int; v_falhas text[] := '{}';
begin
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.cabinet.view'), false) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ao Gabinete'); end if;
  v_hoje := (now() at time zone private.v39_cal_tz(p_church_id))::date;

  begin
    if coalesce(private.v39_pode(p_church_id, 'worship.events.approve'), false) then
      v_itens := v_itens || jsonb_build_object('k', 'eventos', 'n', jsonb_array_length(app.v39_cal_aprovacoes(p_church_id)));
    end if;
  exception when others then v_falhas := v_falhas || 'eventos'::text; raise warning 'GAB_4: pendencia eventos indisponivel: %', sqlerrm;
  end;

  begin
    if app.has_permission('access.request.view', p_church_id, 'church', p_church_id)
       and app.has_permission('access.request.approve', p_church_id, 'church', p_church_id) then
      select count(*) into v_n from app.access_requests
       where church_id = p_church_id and status in ('pending','under_review','correction_requested');
      v_itens := v_itens || jsonb_build_object('k', 'cadastros', 'n', v_n);
    end if;
  exception when others then v_falhas := v_falhas || 'cadastros'::text; raise warning 'GAB_4: pendencia cadastros indisponivel: %', sqlerrm;
  end;

  begin
    -- pedidos da página pública: a própria lista já filtra o que cada um pode ver
    select count(*) into v_n from jsonb_array_elements(app.v39_public_requests_list(p_church_id)->'itens') x where x->>'situacao' = 'novo';
    v_itens := v_itens || jsonb_build_object('k', 'pedidos', 'n', v_n);
  exception when others then v_falhas := v_falhas || 'pedidos'::text; raise warning 'GAB_4: pendencia pedidos indisponivel: %', sqlerrm;
  end;

  begin
    v_n := private.v39_gab_fila(p_church_id);
    if v_n is not null then v_itens := v_itens || jsonb_build_object('k', 'fila', 'n', v_n); end if;
  exception when others then v_falhas := v_falhas || 'fila'::text; raise warning 'GAB_4: pendencia fila indisponivel: %', sqlerrm;
  end;

  begin
    -- devolutivas do planejamento que EU posso avaliar (mesma regra de v39_sp_review)
    if coalesce(private.v39_pode(p_church_id, 'planning.manage'), false) or coalesce(private.v39_pode(p_church_id, 'planning.view'), false) then
      select count(*) into v_n from app.sp_reports r
        join app.sp_actions a on a.id = r.action_id and a.status <> 'cancelled'
        join app.sp_strategies s on s.id = a.strategy_id and s.status = 'active'
        join app.sp_plans p on p.id = s.plan_id and p.status in ('published','closed')
       where r.church_id = p_church_id and r.status = 'submitted' and r.created_by is distinct from v_ua
         and (private.v39_sp_manage(p_church_id) or exists (
               select 1 from app.sp_areas x join app.growth_groups g on x.area_type = 'gc' and g.id = x.area_id
                 join private.v39_sp_my_areas(p_church_id) m on m.area_type = 'sector' and m.area_id = g.sector_id and m.leader
                where x.owner_type = 'action' and x.owner_id = r.action_id));
      v_itens := v_itens || jsonb_build_object('k', 'devolutivas', 'n', v_n);
    end if;
  exception when others then v_falhas := v_falhas || 'devolutivas'::text; raise warning 'GAB_4: pendencia devolutivas indisponivel: %', sqlerrm;
  end;

  begin
    if private.v39_fin_me() is not null and private.v39_fin_has(p_church_id, 'financial.expenses.approve') then
      select count(*) into v_n from app.financial_expenses e
       where e.church_id = p_church_id and e.entity_id is null and e.status = 'pending_approval'
         and private.v39_fin_me() is distinct from e.created_by_user_account_id
         and private.v39_fin_me() is distinct from coalesce(e.submitted_by_user_account_id, e.created_by_user_account_id);
      v_itens := v_itens || jsonb_build_object('k', 'despesas', 'n', v_n);
    end if;
  exception when others then v_falhas := v_falhas || 'despesas'::text; raise warning 'GAB_4: pendencia despesas indisponivel: %', sqlerrm;
  end;

  begin
    -- Lar de Vida: regra do Início (7 dias desde a última visita registrada, ou desde a liberação; até 7 visitas)
    select count(*) into v_n
      from (select distinct on (person_id) * from app.life_home_journeys where church_id = p_church_id order by person_id, created_at desc) j
      left join lateral (select x.started_at from app.life_home_assignments x where x.journey_id = j.id order by (x.ended_at is null) desc, x.assigned_at desc limit 1) a on true
      cross join lateral (select count(*) as n,
          (array_agg(case when v.verified_by_server then coalesce((v.performed_at at time zone 'America/Sao_Paulo')::date, v.registered_on)
                          else (coalesce(v.performed_at, v.scheduled_for) at time zone 'America/Sao_Paulo')::date end order by v.week_number desc))[1] as ultima
          from app.life_home_visits v where v.journey_id = j.id and v.status in ('completed','missed')) w
      join app.people pe on pe.id = j.person_id and pe.anonymized_at is null
     where j.status in ('in_progress','paused') and coalesce(j.started_at, a.started_at) is not null and w.n < 7
       and coalesce(w.ultima, j.started_at, a.started_at) + 7 < v_hoje
       and exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = j.person_id and cp.status <> 'closed')
       and private.v39_lv_pode_ver(p_church_id, j.id);
    v_itens := v_itens || jsonb_build_object('k', 'lv', 'n', v_n);
  exception when others then v_falhas := v_falhas || 'lv'::text; raise warning 'GAB_4: pendencia lv indisponivel: %', sqlerrm;
  end;

  begin
    -- atendimentos das MINHAS agendas: a confirmar, ou marcados em período que bloqueei
    if coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false) then
      select count(*) into v_n from app.pastoral_appointments a
        join app.pastoral_agendas g on g.id = a.agenda_id and g.church_id = p_church_id and g.person_id = v_me
       where a.church_id = p_church_id and a.appointment_date >= v_hoje and a.status in ('scheduled','confirmed')
         and (a.status = 'scheduled' or exists (select 1 from app.pastoral_availability v
               where v.agenda_id = a.agenda_id and v.status = 'active' and v.kind = 'unavailable'
                 and a.appointment_date between v.date_from and v.date_to
                 and (v.time_from is null or (v.time_from < a.end_time and v.time_to > a.start_time))));
      v_itens := v_itens || jsonb_build_object('k', 'atendimentos', 'n', v_n);
    end if;
  exception when others then v_falhas := v_falhas || 'atendimentos'::text; raise warning 'GAB_4: pendencia atendimentos indisponivel: %', sqlerrm;
  end;

  return jsonb_build_object('itens', coalesce((select jsonb_agg(x) from jsonb_array_elements(v_itens) x where (x->>'n')::int > 0), '[]'::jsonb),
                            'falhas', to_jsonb(v_falhas));
end $f$;
-->
-- Visão geral. Só agregados; cada bloco só sai do banco com a permissão própria.
create or replace function app.v39_gab_panel(p_church_id uuid, p_periodo text default 'mes')
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := private.v39_gab_me(p_church_id);
  v_hoje date; v_tz text; v_passo interval; v_de date; v_ant_de date; v_ant_ate date;
  v_cards jsonb := '{}'::jsonb; v_out jsonb; v_hojel jsonb; v_plan jsonb; v_msg jsonb;
  v_b int; v_c int; v_tem boolean; v_tem_ant boolean;
  v_people boolean; v_cultos boolean; v_fin boolean; v_pagar boolean;
  v_plano app.sp_plans; v_ciclo app.sp_cycles; v_pj jsonb;
begin
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.cabinet.view'), false) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ao Gabinete'); end if;
  if coalesce(p_periodo, '') not in ('mes','tri','ano') then perform app.raise_domain_error('PERIOD_INVALID', 'Periodo invalido'); end if;
  v_tz := private.v39_cal_tz(p_church_id);
  v_hoje := (now() at time zone v_tz)::date;
  v_passo := case p_periodo when 'mes' then interval '1 month' when 'tri' then interval '3 months' else interval '1 year' end;
  v_de := date_trunc(case p_periodo when 'mes' then 'month' when 'tri' then 'quarter' else 'year' end, v_hoje::timestamp)::date;
  -- período em andamento contra os mesmos dias do anterior
  v_ant_de := (v_de - v_passo)::date;
  v_ant_ate := least((v_hoje - v_passo)::date, v_de - 1);

  v_people := coalesce(private.v39_pode(p_church_id, 'people.view'), false);
  v_cultos := coalesce(private.v39_pode(p_church_id, 'worship.view'), false);

  if v_people then
    -- Pessoas
    v_tem := exists (select 1 from app.church_people where church_id = p_church_id and status <> 'closed');
    select count(distinct cp.person_id) into v_b from app.church_people cp join app.people pe on pe.id = cp.person_id and pe.anonymized_at is null
     where cp.church_id = p_church_id and cp.status in ('active','integrated','member','visiting')
       and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                        where g.church_id = p_church_id and m.person_id = cp.person_id and m.status = 'active' and m.ended_at is null);
    v_cards := v_cards || jsonb_build_object('pessoas', case when v_tem then jsonb_build_object(
      'valor', private.v39_sp_indicator(p_church_id, 'active_members', v_de, v_hoje),
      'anterior', private.v39_sp_indicator(p_church_id, 'active_members', v_ant_de, v_ant_ate),
      'liquido', private.v39_sp_indicator(p_church_id, 'net_growth', v_de, v_hoje),
      'semGc', v_b) else jsonb_build_object('valor', null) end);

    -- GCs
    select count(*) into v_b from app.growth_groups where church_id = p_church_id and status = 'active';
    select count(*) into v_c from app.growth_groups g
      left join lateral (select max(m.meeting_date) d from app.growth_group_meetings m
                          where m.church_id = p_church_id and m.growth_group_id = g.id and m.status <> 'cancelled'
                            and coalesce(m.meeting_kind, 'encontro') <> 'evento' and m.meeting_date <= v_hoje
                            and exists (select 1 from app.growth_group_attendance t where t.meeting_id = m.id)) u on true
     where g.church_id = p_church_id and g.status = 'active'
       and (u.d is null or (v_hoje - u.d) - private.v39_gc_dias_bloqueados(p_church_id, g.id, u.d + 1, v_hoje) > 10);
    v_tem := exists (select 1 from app.growth_group_attendance t join app.growth_group_meetings m on m.id = t.meeting_id
                      where m.church_id = p_church_id and m.status <> 'cancelled' and m.meeting_date between v_de and v_hoje);
    v_cards := v_cards || jsonb_build_object('gcs', case when v_b > 0 then jsonb_build_object(
      'valor', private.v39_sp_indicator(p_church_id, 'gc_participation', v_de, v_hoje),
      'anterior', private.v39_sp_indicator(p_church_id, 'gc_participation', v_ant_de, v_ant_ate),
      'ativos', v_b,
      'presencas', case when v_tem then private.v39_sp_indicator(p_church_id, 'gc_attendance', v_de, v_hoje) end,
      'semChamada', v_c) else jsonb_build_object('valor', null) end);
  end if;

  if v_people or v_cultos then
    -- Visitantes: mesma regra do Planejamento e de v39_event_visitors (presentes como visitante em culto/evento da igreja)
    v_tem := exists (select 1 from app.church_events e where e.church_id = p_church_id and e.ministry_id is null and e.status <> 'cancelled'
                      and (e.starts_at at time zone 'America/Sao_Paulo')::date between v_de and v_hoje);
    v_tem_ant := exists (select 1 from app.church_events e where e.church_id = p_church_id and e.ministry_id is null and e.status <> 'cancelled'
                      and (e.starts_at at time zone 'America/Sao_Paulo')::date between v_ant_de and v_ant_ate);
    with b as (
      select coalesce(pe.merged_into_person_id, pe.id) pid, coalesce(x.notes, '') <> 'visita_igreja' novo,
             (e.starts_at at time zone 'America/Sao_Paulo')::date dia
        from app.church_event_participants x
        join app.church_events e on e.id = x.event_id and e.church_id = p_church_id and e.ministry_id is null
        join app.people pe on pe.id = x.person_id
       where x.participation_role = 'visitante' and x.registration_status <> 'cancelled' and x.attendance_status = 'present'
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between v_de and v_hoje),
    p as (
      select b.pid, bool_or(b.novo) novo, bool_or(not b.novo) voltou from b
       where exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = b.pid and cp.status <> 'closed')
         and (b.novo or not exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
               where gm.person_id = b.pid and g.church_id = p_church_id and gm.role_type = 'participant'
                 and (gm.started_at is null or gm.started_at <= b.dia) and (gm.ended_at is null or gm.ended_at >= b.dia)))
       group by b.pid)
    select count(*) filter (where novo), count(*) filter (where voltou) into v_b, v_c from p;
    v_cards := v_cards || jsonb_build_object('visitantes', case when v_tem then jsonb_build_object(
      'valor', private.v39_sp_indicator(p_church_id, 'unique_visitors', v_de, v_hoje),
      'anterior', case when v_tem_ant then private.v39_sp_indicator(p_church_id, 'unique_visitors', v_ant_de, v_ant_ate) end,
      'novos', v_b, 'voltaram', v_c,
      'fila', private.v39_gab_fila(p_church_id)) else jsonb_build_object('valor', null) end);
  end if;

  if v_cultos then
    -- Cultos: só cultos/eventos da igreja (sem eventos de ministério) com presença lançada
    with c as (
      select e.name, e.starts_at, (e.starts_at at time zone 'America/Sao_Paulo')::date dia, s.attendance_total n
        from app.church_event_summaries s join app.church_events e on e.id = s.record_id and e.church_id = p_church_id
       where s.church_id = p_church_id and e.ministry_id is null and e.status <> 'cancelled' and s.attendance_total > 0
         and (e.starts_at at time zone 'America/Sao_Paulo')::date between v_ant_de and v_hoje)
    select jsonb_build_object(
             'valor', (select round(avg(n), 1) from c where dia >= v_de),
             'anterior', (select round(avg(n), 1) from c where dia <= v_ant_ate),
             'total', (select sum(n) from c where dia >= v_de),
             'quantos', (select count(*) from c where dia >= v_de),
             'ultimo', (select jsonb_build_object('nome', name, 'data', dia, 'presentes', n) from c where dia >= v_de order by starts_at desc limit 1))
      into v_out;
    v_cards := v_cards || jsonb_build_object('cultos', v_out);
  end if;

  -- Financeiro: entidade Igreja (entity_id nulo), regras do Relatório financeiro e do Livro; transferência não entra
  v_fin := private.v39_fin_me() is not null and (private.v39_fin_has(p_church_id, 'financial.reports.view') or private.v39_fin_has(p_church_id, 'financial.book.view'));
  if v_fin then
    select jsonb_build_object(
             'valor', case when count(*) filter (where m.movement_date >= v_de) > 0
                           then coalesce(sum(m.amount * m.result_effect) filter (where m.movement_date >= v_de), 0) end,
             'anterior', case when count(*) filter (where m.movement_date <= v_ant_ate) > 0
                           then coalesce(sum(m.amount * m.result_effect) filter (where m.movement_date <= v_ant_ate), 0) end,
             'entradas', case when count(*) filter (where m.movement_date >= v_de) > 0
                           then coalesce(sum(m.amount * m.result_effect) filter (where m.movement_date >= v_de and c.nature = 'income'), 0) end,
             'saidas', case when count(*) filter (where m.movement_date >= v_de) > 0
                           then coalesce(-sum(m.amount * m.result_effect) filter (where m.movement_date >= v_de and c.nature = 'expense'), 0) end)
      into v_out
      from app.financial_movements m
      join app.financial_categories c on c.id = m.category_id
      join app.financial_accounts a on a.id = m.account_id and a.entity_id is null
     where m.church_id = p_church_id and m.status in ('posted','reconciled','reversed') and m.result_effect <> 0
       and ((m.movement_date between v_de and v_hoje) or (m.movement_date between v_ant_de and v_ant_ate));
    v_out := v_out || jsonb_build_object('saldo', (select sum(m.amount * m.cash_effect) from app.financial_movements m
        join app.financial_accounts a on a.id = m.account_id and a.entity_id is null and a.status <> 'closed'
       where m.church_id = p_church_id and m.status in ('posted','reconciled','reversed')));

    -- contas vencidas: a mesma composição do "A pagar" (parcelas, faturas e despesas aprovadas sem parcela e fora do cartão)
    v_pagar := private.v39_fin_has(p_church_id, 'financial.expenses.view') or private.v39_fin_has(p_church_id, 'financial.book.view');
    if v_pagar then
      with v as (
        select i.amount valor from app.v39_fin_expense_installments i join app.financial_expenses e on e.id = i.expense_id
         where i.church_id = p_church_id and e.entity_id is null and i.status = 'open' and e.status in ('approved','partially_paid') and i.due_on < v_hoje
        union all
        select g.open_amount from app.financial_card_statements s join app.financial_cards k on k.id = s.card_id
          join app.financial_accounts a on a.id = k.settlement_account_id and a.entity_id is null
          join app.financial_card_statement_integrity g on g.card_statement_id = s.id
         where s.church_id = p_church_id and s.status not in ('paid','cancelled') and g.open_amount > 0 and s.due_on < v_hoje
        union all
        select x.saldo from (
          select coalesce(e.approved_amount, e.requested_amount)
                 - coalesce((select sum(p.amount) from app.financial_expense_payments p where p.expense_id = e.id and p.status = 'posted'), 0) saldo
            from app.financial_expenses e
           where e.church_id = p_church_id and e.entity_id is null and e.status in ('approved','partially_paid') and e.due_on < v_hoje
             and not exists (select 1 from app.v39_fin_expense_installments i where i.expense_id = e.id and i.status <> 'cancelled')
             and not exists (select 1 from app.financial_card_purchases p where p.expense_id = e.id)
             and not exists (select 1 from app.v39_fin_expense_card p where p.expense_id = e.id and p.church_id = p_church_id)) x
         where x.saldo > 0)
      select v_out || jsonb_build_object('vencidas', count(*), 'vencidasValor', coalesce(sum(valor), 0)) into v_out from v;
    end if;
    v_cards := v_cards || jsonb_build_object('financeiro', v_out);
  end if;

  -- Hoje
  select coalesce(jsonb_agg(x order by x->>'hora' nulls first), '[]'::jsonb) into v_hojel from (
    select jsonb_build_object('tipo', 'atendimento', 'id', a.id, 'agendaId', a.agenda_id, 'hora', to_char(a.start_time, 'HH24:MI'), 'fim', to_char(a.end_time, 'HH24:MI'),
             'titulo', coalesce(p.full_name, a.person_name, 'Atendimento'), 'sub', 'Atendimento') x
      from app.pastoral_appointments a
      join app.pastoral_agendas g on g.id = a.agenda_id and g.church_id = p_church_id and g.person_id = v_me
      left join app.people p on p.id = a.person_id
     where a.church_id = p_church_id and a.appointment_date = v_hoje and a.status not in ('cancelled','rescheduled')
       and coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false)
    union all
    select jsonb_build_object('tipo', case when e.ministry_id is null then 'culto' else 'ministerio' end, 'id', e.id,
             'hora', case when (e.starts_at at time zone v_tz)::date = v_hoje then to_char(e.starts_at at time zone v_tz, 'HH24:MI') end,
             'fim', case when (e.ends_at at time zone v_tz)::date = v_hoje then to_char(e.ends_at at time zone v_tz, 'HH24:MI') end,
             'titulo', e.name, 'sub', coalesce((select m.name from app.ministries m where m.id = e.ministry_id), e.event_type, 'Evento'))
      from app.church_events e
     where e.church_id = p_church_id and e.status <> 'cancelled'
       and v_hoje between (e.starts_at at time zone v_tz)::date and (coalesce(e.ends_at, e.starts_at) at time zone v_tz)::date
       and private.v39_cal_pode_ver(p_church_id, e.id)
  ) t;
  begin
    select v_hojel || coalesce(jsonb_agg(jsonb_build_object('tipo', 'planejamento', 'id', x->>'id', 'hora', x->>'inicio', 'fim', x->>'fim',
             'titulo', x->>'titulo', 'sub', 'Planejamento')), '[]'::jsonb) into v_hojel
      from jsonb_array_elements(app.v39_sp_calendar(p_church_id, v_hoje, v_hoje)) x where not coalesce((x->>'cancelado')::boolean, false);
  exception when others then raise warning 'GAB_4: planejamento de hoje indisponivel: %', sqlerrm;
  end;

  -- Planejamento: os mesmos números da aba Resultados (v39_sp_panel_json)
  if private.v39_sp_full(p_church_id) then
    begin
      select * into v_plano from app.sp_plans
       where church_id = p_church_id and (status = 'published' or (status = 'draft' and private.v39_sp_manage(p_church_id)))
       order by (status = 'published') desc, (v_hoje between starts_on and ends_on) desc, starts_on desc limit 1;
      if v_plano.id is null then v_plan := jsonb_build_object('plano', null);
      else
        select * into v_ciclo from app.sp_cycles
         where plan_id = v_plano.id and church_id = p_church_id and status <> 'cancelled' and (private.v39_sp_manage(p_church_id) or status <> 'draft')
         order by (status = 'active') desc, (v_hoje between starts_on and ends_on) desc, starts_on limit 1;
        v_pj := private.v39_sp_panel_json(p_church_id, v_plano.id, v_ciclo.id);
        -- em risco: a mesma conta de "Abaixo do ritmo/alvo" da tela
        with m as (
          select (x->>'atingimento')::numeric ating, x->>'periodo' periodo, coalesce(x->>'unidade', '') un, x
            from jsonb_array_elements(v_pj->'metas') x where x->>'atingimento' is not null),
        r as (
          select m.x, m.ating from m
           cross join lateral (select case when m.periodo = 'cycle' and v_ciclo.id is not null then v_ciclo.starts_on else v_plano.starts_on end ini,
                                      case when m.periodo = 'cycle' and v_ciclo.id is not null then v_ciclo.ends_on else v_plano.ends_on end fim) d
           where m.ating < 100 and (m.periodo = 'monthly' or m.un = '%'
              or (v_hoje >= d.ini and m.ating < 0.9 * least(1, (v_hoje - d.ini)::numeric / greatest(1, d.fim - d.ini)) * 100)))
        select jsonb_build_object(
                 'plano', jsonb_build_object('id', v_plano.id, 'titulo', v_plano.title, 'situacao', v_plano.status),
                 'ciclo', case when v_ciclo.id is not null then jsonb_build_object('id', v_ciclo.id, 'titulo', v_ciclo.title, 'inicio', v_ciclo.starts_on, 'fim', v_ciclo.ends_on) end,
                 'metas', jsonb_array_length(v_pj->'metas'),
                 'emRisco', (select count(*) from r),
                 'risco', coalesce((select jsonb_agg(jsonb_build_object('nome', y.x->>'nome', 'atingimento', y.ating)) from (select * from r order by ating limit 3) y), '[]'::jsonb),
                 'atrasadas', coalesce((v_pj->'acoes'->>'atrasadas')::int, 0))
          into v_plan;
      end if;
    exception when others then
      raise warning 'GAB_4: resumo do planejamento indisponivel: %', sqlerrm; v_plan := jsonb_build_object('erro', true);
    end;
  end if;

  -- Mensagem do pastor (a última publicada)
  v_msg := jsonb_build_object(
    'podeEscrever', private.has_active_profile_in_church(p_church_id, array['master','pastor']),
    'paginaAtiva', coalesce((private.v39_pub_cfg(p_church_id)->>'ativa')::boolean, false),
    'ultima', (select jsonb_build_object('titulo', w.title, 'autor', w.author_name, 'publicadoEm', (w.published_at at time zone v_tz)::date,
                       'trecho', left(w.body, 160), 'mais', length(w.body) > 160)
                 from app.public_words w where w.church_id = p_church_id and w.status = 'published' order by w.published_at desc limit 1));

  return jsonb_build_object('hoje', v_hoje, 'periodo', p_periodo,
    'de', v_de, 'ate', v_hoje, 'antDe', v_ant_de, 'antAte', v_ant_ate,
    'agenda', v_hojel, 'cards', v_cards, 'planejamento', v_plan, 'mensagem', v_msg);
end $f$;
-->
-- Relatórios: visitantes da igreja pela mesma regra do Planejamento e do Gabinete (um número só no app)
create or replace function app.v39_rel_visitantes(p_church_id uuid, p_de date, p_ate date, p_ant_de date, p_ant_ate date)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  perform private.v39_gab_me(p_church_id);
  if not (coalesce(private.v39_pode(p_church_id, 'people.view'), false) or coalesce(private.v39_pode(p_church_id, 'worship.view'), false)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  if p_de is null or p_ate is null or p_ant_de is null or p_ant_ate is null or p_ate < p_de or p_ant_ate < p_ant_de
     or p_ate - p_de > 800 or p_ant_ate - p_ant_de > 800 then
    perform app.raise_domain_error('PERIOD_INVALID', 'Periodo invalido'); end if;
  return jsonb_build_object('n', private.v39_sp_indicator(p_church_id, 'unique_visitors', p_de, p_ate),
                            'ant', private.v39_sp_indicator(p_church_id, 'unique_visitors', p_ant_de, p_ant_ate));
end $f$;
-->
revoke all on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) from public, anon, authenticated;
-->
grant execute on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) to authenticated;
-->
notify pgrst, 'reload schema';
