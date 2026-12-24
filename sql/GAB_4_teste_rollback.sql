-- GAB_4 · teste com rollback (gerado do aplicar e do reverter). Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  acc uuid[]; au uuid[]; pe uuid[]; cua uuid[]; outra uuid; r jsonb; b0 jsonb; b1 jsonb; q0 jsonb; q1 jsonb;
  ok text := ''; s text; i int; n int; hoje date; de date; p1 uuid; p2 uuid; ev uuid; ev2 uuid; mi uuid; ct uuid;
begin
  set local lock_timeout = '3s';
  execute $c$create function pg_temp.g4_as(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', coalesce(a::text, ''), true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.g4_err(q text) returns text language plpgsql as $x$ begin execute q; return 'OK'; exception when others then return sqlerrm; end $x$$c$;
  execute $c$create function pg_temp.g4_chk(cond boolean, m text) returns void language plpgsql as $x$ begin if cond is not true then raise exception 'FALHOU %', m; end if; end $x$$c$;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create or replace function private.v39_gab_fila(p_church_id uuid)
returns int language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select case when private.has_active_profile_in_church(p_church_id, array['master','pastor']) then (
    select count(*)::int from app.person_gc_routing r
     where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'pastor'
       and exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = r.person_id and cp.status not in ('closed','inactive','transferred'))
       and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                        where g.church_id = p_church_id and m.person_id = r.person_id and m.status = 'active' and m.ended_at is null)) end
$f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_fila(uuid) from public, anon, authenticated
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) from public, anon, authenticated
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) to authenticated
$cmd$;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create or replace function private.v39_gab_fila(p_church_id uuid)
returns int language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select case when private.has_active_profile_in_church(p_church_id, array['master','pastor']) then (
    select count(*)::int from app.person_gc_routing r
     where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'pastor'
       and exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = r.person_id and cp.status not in ('closed','inactive','transferred'))
       and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                        where g.church_id = p_church_id and m.person_id = r.person_id and m.status = 'active' and m.ended_at is null)) end
$f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_fila(uuid) from public, anon, authenticated
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) from public, anon, authenticated
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_pending(uuid), app.v39_gab_panel(uuid,text), app.v39_rel_visitantes(uuid,date,date,date,date) to authenticated
$cmd$;
  ok := ok || 'aplicar-2x,';

  -- 1 pastor, 2 secretaria, 3 master, 4 líder, 5 discípulo, 6 voluntário do Instituto
  select array_agg(z.id), array_agg(z.auth_user_id), array_agg(z.person_id), array_agg(z.cua) into acc, au, pe, cua from (
    select ua.id, ua.auth_user_id, ua.person_id, a.id as cua from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
     where ua.status = 'active' and a.ended_at is null and ua.suspended_at is null and not coalesce(ua.must_change_password, false) order by ua.id limit 6) z;
  perform pg_temp.g4_chk(array_length(acc, 1) = 6 and (select count(distinct x) from unnest(pe) x) = 6, '6 contas');
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id = any (cua) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[1], revocation_reason = 'teste' where church_user_access_id = any (cua) and revoked_at is null;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select cua[v.i], p.id, now() - interval '1 second', 'teste' from (values (1,'pastor'),(2,'secretary'),(3,'master'),(4,'leader'),(5,'disciple'),(6,'institute_volunteer')) v(i, code)
    join app.access_profiles p on p.code = v.code and p.church_id is null;
  -- as contas de teste não podem herdar permissão de equipe de ministério
  update app.ministries set status = 'inactive' where church_id = c and status = 'active';
  hoje := (now() at time zone private.v39_cal_tz(c))::date;

  -- quem vê: pastor e Master; os demais recusados
  foreach i in array array[1,3] loop
    perform pg_temp.g4_as(au[i]);
    r := app.v39_gab_panel(c, 'mes');
    perform pg_temp.g4_chk(r->'cards' ?& array['pessoas','gcs','visitantes','cultos','financeiro'], 'cartoes do perfil ' || i);
    perform pg_temp.g4_chk(app.v39_gab_pending(c) ? 'itens', 'pendencias do perfil ' || i);
  end loop;
  foreach i in array array[2,4,5,6] loop
    perform pg_temp.g4_as(au[i]);
    perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_panel(%L, ''mes'')', c)) <> 'OK', 'painel negado ao perfil ' || i);
    perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_pending(%L)', c)) <> 'OK', 'pendencias negadas ao perfil ' || i);
    perform pg_temp.g4_chk((pg_temp.g4_err(format('select app.v39_rel_visitantes(%L, %L, %L, %L, %L)', c, hoje - 30, hoje, hoje - 61, hoje - 31)) = 'OK')
      = coalesce(private.v39_pode(c, 'people.view') or private.v39_pode(c, 'worship.view'), false), 'relatorios segue a permissao, perfil ' || i);
  end loop;
  ok := ok || 'perfis,';
  select id into outra from app.churches ch where ch.id <> c and not exists (select 1 from app.church_user_access a where a.church_id = ch.id and a.user_account_id = acc[1] and a.status = 'active') limit 1;
  if outra is null then insert into app.churches (name, slug) values ('Zz Igreja Ficticia G4', 'zz-gab4-teste') returning id into outra; end if;
  perform pg_temp.g4_as(au[1]);
  perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_panel(%L, ''mes'')', outra)) <> 'OK', 'outra igreja: painel');
  perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_pending(%L)', outra)) <> 'OK', 'outra igreja: pendencias');
  perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_rel_visitantes(%L, %L, %L, %L, %L)', outra, hoje - 30, hoje, hoje - 61, hoje - 31)) <> 'OK', 'outra igreja: visitantes');
  perform pg_temp.g4_as(null);
  perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_panel(%L, ''mes'')', c)) <> 'OK', 'sem sessao');
  perform pg_temp.g4_chk(pg_temp.g4_err(format('select app.v39_gab_panel(%L, ''xx'')', c)) <> 'OK', 'periodo invalido');
  perform pg_temp.g4_chk(not has_function_privilege('anon', 'app.v39_gab_panel(uuid,text)', 'execute') and not has_function_privilege('anon', 'app.v39_gab_pending(uuid)', 'execute')
    and not has_function_privilege('anon', 'app.v39_rel_visitantes(uuid,date,date,date,date)', 'execute'), 'anon sem execute');
  ok := ok || 'outra-igreja,';

  -- antes das fichas fictícias
  perform pg_temp.g4_as(au[1]);
  b0 := app.v39_gab_panel(c, 'mes'); q0 := app.v39_gab_pending(c);

  insert into app.people (full_name) values ('Zz Visitante Novo Ficticio') returning id into p1;
  insert into app.people (full_name) values ('Zz Visitante Volta Ficticio') returning id into p2;
  insert into app.church_people (church_id, person_id, status, started_at) values (c, p1, 'visiting', hoje), (c, p2, 'visiting', hoje);
  insert into app.church_events (church_id, name, event_type, status, starts_at) values (c, 'Zz Culto Ficticio G4', 'Culto', 'planned', (hoje + time '00:01') at time zone 'America/Sao_Paulo') returning id into ev;
  insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status, checked_in_at, notes)
    values (ev, p1, 'visitante', 'registered', 'present', now(), null), (ev, p2, 'visitante', 'registered', 'present', now(), 'visita_igreja');
  insert into app.church_event_summaries (source, record_id, church_id, attendance_total) values ('church_events', ev, c, 40);
  insert into app.ministries (church_id, name, status, created_by_user_account_id) values (c, 'Zz Ministerio Ficticio G4', 'active', acc[3]) returning id into mi;
  insert into app.church_events (church_id, name, event_type, status, ministry_id, starts_at) values (c, 'Zz Ensaio Ficticio G4', 'Outro', 'planned', mi, (hoje + time '00:02') at time zone 'America/Sao_Paulo') returning id into ev2;
  insert into app.church_event_summaries (source, record_id, church_id, attendance_total) values ('church_events', ev2, c, 500);

  -- financeiro: igreja; transferência e conta do Instituto ficam fora
  perform pg_temp.g4_as(au[3]); perform set_config('v39.fin_entity', 'igreja', true);
  update app.financial_settings set require_evidence_for_income = false, require_evidence_for_expense = false where church_id = c;
  if not found then insert into app.financial_settings (church_id, require_evidence_for_income, require_evidence_for_expense) values (c, false, false); end if;
  insert into app.financial_accounts (church_id, name, account_type) values (c, 'Zz Conta Ficticia G4', 'checking') returning id into ct;
  update app.financial_accounts set entity_id = null where id = ct;
  insert into app.financial_movements (church_id, account_id, category_id, movement_type, amount, movement_date, description, source_module, idempotency_key, created_by_user_account_id, status, posted_at)
  select c, ct, k.id, v.t, v.a, hoje, 'Zz teste G4', 'teste', 'zz-gab4-' || v.t, acc[3], 'posted', now()
    from (values ('income', 'tithe', 1000), ('expense', 'operational_expense', 300), ('transfer_out', 'transfer', 5000)) v(t, cod, a)
    join app.financial_categories k on k.code = v.cod and k.church_id is null;
  insert into app.financial_expenses (church_id, category_id, description, requested_amount, approved_amount, due_on, status, submitted_at, approved_at, approved_by_user_account_id, idempotency_key, created_by_user_account_id)
  select c, k.id, 'Zz vencida G4', 200, 200, hoje - 3, 'approved', now(), now(), acc[1], 'zz-gab4-venc', acc[3] from app.financial_categories k where k.code = 'operational_expense' and k.church_id is null;
  insert into app.financial_expenses (church_id, category_id, description, requested_amount, status, submitted_at, submitted_by_user_account_id, idempotency_key, created_by_user_account_id)
  select c, k.id, 'Zz para aprovar G4', 90, 'pending_approval', now(), acc[3], 'zz-gab4-apr', acc[3] from app.financial_categories k where k.code = 'operational_expense' and k.church_id is null;

  -- visitante novo na fila do pastor, sem GC
  update app.person_gc_routing set queue = 'pastor', status = 'pending' where church_id = c and person_id = p1;
  if not found then insert into app.person_gc_routing (church_id, person_id, queue, reason) values (c, p1, 'pastor', 'teste G4'); end if;

  perform pg_temp.g4_as(au[1]);
  b1 := app.v39_gab_panel(c, 'mes'); q1 := app.v39_gab_pending(c);
  de := (b1->>'de')::date;

  -- visitantes: mesma regra do Planejamento e do quadro do evento
  perform pg_temp.g4_chk((b1#>>'{cards,visitantes,valor}')::numeric = private.v39_sp_indicator(c, 'unique_visitors', de, hoje), 'visitantes = indicador do planejamento');
  perform pg_temp.g4_chk((b1#>>'{cards,visitantes,valor}')::numeric - coalesce((b0#>>'{cards,visitantes,valor}')::numeric, 0) = 2, 'visitantes +2');
  perform pg_temp.g4_chk((b1#>>'{cards,visitantes,novos}')::int - coalesce((b0#>>'{cards,visitantes,novos}')::int, 0) = 1, 'novos +1');
  perform pg_temp.g4_chk((b1#>>'{cards,visitantes,voltaram}')::int - coalesce((b0#>>'{cards,visitantes,voltaram}')::int, 0) = 1, 'voltaram +1');
  r := app.v39_rel_visitantes(c, de, hoje, (b1->>'antDe')::date, (b1->>'antAte')::date);
  perform pg_temp.g4_chk((r->>'n')::numeric = (b1#>>'{cards,visitantes,valor}')::numeric, 'relatorios = gabinete');
  perform pg_temp.g4_chk(app.v39_event_visitors(c)::text like '%Zz Visitante Novo Ficticio%' and app.v39_event_visitors(c)::text like '%Zz Visitante Volta Ficticio%', 'mesmas pessoas no quadro do evento');
  n := coalesce((select (x->>'n')::int from jsonb_array_elements(q1->'itens') x where x->>'k' = 'fila'), 0);
  perform pg_temp.g4_chk((b1#>>'{cards,visitantes,fila}')::int = n, 'fila do cartao = pendencia');
  perform pg_temp.g4_chk(n - coalesce((select (x->>'n')::int from jsonb_array_elements(q0->'itens') x where x->>'k' = 'fila'), 0) = 1, 'fila +1');
  perform pg_temp.g4_chk(q1->'falhas' = '[]'::jsonb, 'sem falhas');
  ok := ok || 'visitantes,fila,';
  -- cultos: evento de ministério fora
  perform pg_temp.g4_chk((b1#>>'{cards,cultos,total}')::int - coalesce((b0#>>'{cards,cultos,total}')::int, 0) = 40, 'cultos sem ministerio');
  -- pessoas e GCs iguais às fontes
  perform pg_temp.g4_chk((b1#>>'{cards,pessoas,valor}')::numeric = private.v39_sp_indicator(c, 'active_members', de, hoje), 'pessoas = indicador');
  perform pg_temp.g4_chk(coalesce((b1#>>'{cards,gcs,valor}')::numeric, -1) = case when exists (select 1 from app.growth_groups where church_id = c and status = 'active')
     then private.v39_sp_indicator(c, 'gc_participation', de, hoje) else -1 end, 'gcs = indicador');
  ok := ok || 'indicadores,';
  -- financeiro
  perform pg_temp.g4_chk((b1#>>'{cards,financeiro,entradas}')::numeric - coalesce((b0#>>'{cards,financeiro,entradas}')::numeric, 0) = 1000, 'entradas');
  perform pg_temp.g4_chk((b1#>>'{cards,financeiro,saidas}')::numeric - coalesce((b0#>>'{cards,financeiro,saidas}')::numeric, 0) = 300, 'saidas');
  perform pg_temp.g4_chk((b1#>>'{cards,financeiro,valor}')::numeric - coalesce((b0#>>'{cards,financeiro,valor}')::numeric, 0) = 700, 'resultado sem transferencia');
  perform pg_temp.g4_chk((b1#>>'{cards,financeiro,saldo}')::numeric - coalesce((b0#>>'{cards,financeiro,saldo}')::numeric, 0) = -4300, 'saldo com a saida da transferencia');
  perform pg_temp.g4_chk((b1#>>'{cards,financeiro,vencidas}')::int - coalesce((b0#>>'{cards,financeiro,vencidas}')::int, 0) = 1, 'uma vencida');
  perform pg_temp.g4_chk(coalesce((select (x->>'n')::int from jsonb_array_elements(q1->'itens') x where x->>'k' = 'despesas'), 0)
    - coalesce((select (x->>'n')::int from jsonb_array_elements(q0->'itens') x where x->>'k' = 'despesas'), 0) = 1, 'despesa para aprovar');
  ok := ok || 'financeiro,';
  -- pendências iguais às telas de destino
  perform pg_temp.g4_chk(coalesce((select (x->>'n')::int from jsonb_array_elements(q1->'itens') x where x->>'k' = 'eventos'), 0) = jsonb_array_length(app.v39_cal_aprovacoes(c)), 'eventos = tela');
  perform pg_temp.g4_chk(coalesce((select (x->>'n')::int from jsonb_array_elements(q1->'itens') x where x->>'k' = 'pedidos'), 0)
    = (select count(*) from jsonb_array_elements(app.v39_public_requests_list(c)->'itens') y where y->>'situacao' = 'novo'), 'pedidos = tela');
  perform pg_temp.g4_chk(exists (select 1 from jsonb_array_elements(b1->'agenda') x where x->>'id' = ev::text), 'culto de hoje aparece');
  foreach s in array array['mes','tri','ano'] loop
    r := app.v39_gab_panel(c, s);
    perform pg_temp.g4_chk((r->>'antAte')::date < (r->>'de')::date and (r->>'de')::date <= hoje, 'datas ' || s);
    perform pg_temp.g4_chk(not coalesce((r#>>'{planejamento,erro}')::boolean, false), 'planejamento sem erro ' || s);
  end loop;
  ok := ok || 'pendencias,periodos,';
  -- ninguém vê valor sem permissão financeira: Secretaria com o Gabinete liberado não recebe a chave
  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, granted_by_user_account_id)
    select cua[2], p.id, 'allow', 'church', c, 'teste G4', now() - interval '1 second', acc[1] from app.permissions p where p.code = 'pastoral.cabinet.view';
  perform pg_temp.g4_as(au[2]);
  r := app.v39_gab_panel(c, 'mes');
  perform pg_temp.g4_chk(not (r->'cards' ? 'financeiro') and r->'planejamento' = 'null'::jsonb, 'sem financeiro nem planejamento');
  perform pg_temp.g4_chk(not exists (select 1 from jsonb_array_elements(app.v39_gab_pending(c)->'itens') x where x->>'k' in ('despesas','fila','atendimentos')), 'sem pendencias alheias');
  ok := ok || 'sem-permissao,';
  -- um bloco que falha vai para a lista e não derruba os outros
  execute $x$create or replace function app.v39_cal_aprovacoes(p_church_id uuid) returns jsonb language plpgsql stable as $y$ begin raise exception 'falha de teste'; end $y$$x$;
  perform pg_temp.g4_as(au[1]);
  r := app.v39_gab_pending(c);
  perform pg_temp.g4_chk(r->'falhas' ? 'eventos' and exists (select 1 from jsonb_array_elements(r->'itens') x where x->>'k' = 'despesas'), 'falha isolada');
  ok := ok || 'falhas,';
  perform pg_temp.g4_as(null);
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
drop function if exists app.v39_gab_pending(uuid)
$cmd$;
execute $cmd$
drop function if exists app.v39_gab_panel(uuid,text)
$cmd$;
execute $cmd$
drop function if exists app.v39_rel_visitantes(uuid,date,date,date,date)
$cmd$;
execute $cmd$
drop function if exists private.v39_gab_fila(uuid)
$cmd$;
  perform pg_temp.g4_chk(not exists (select 1 from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname in ('app','private') and p.proname in ('v39_gab_panel','v39_gab_pending','v39_rel_visitantes','v39_gab_fila')), 'reverter tira as funcoes');
  ok := ok || 'reverter,';
  raise exception 'TESTE GAB_4 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
