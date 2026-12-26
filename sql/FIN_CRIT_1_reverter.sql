-- FIN-CRIT-1: desfaz. Gerado por gerar_fin_crit1.py.
begin;
create or replace function pg_temp.fc_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_CRIT_1: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;

-- F06b
select pg_temp.fc_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$left join app.people p on p.id = m.person_id
         /*FIN_CRIT_1*/ left join app.financial_movements o on o.id = m.reversal_of_movement_id$x$,
$x$left join app.people p on p.id = m.person_id$x$);
-- F06a
select pg_temp.fc_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$/*FIN_CRIT_1*/ 'origTipo', o.movement_type,
         'fatura', coalesce(coalesce(o.source_entity_type, m.source_entity_type) = 'financial_card_statement_payment', false),
         'manual', (m.transfer_id is null$x$,
$x$'manual', (m.transfer_id is null$x$);
-- F04
select pg_temp.fc_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$v_st := /*FIN_CRIT_1*/ private.v39_fin_statement_open(p_church_id, v_card, v_dt, v_i - 1, v_me);$x$,
$x$v_st := private.v39_fin_statement_for(p_church_id, v_card, v_dt, v_i - 1, v_me);$x$);
-- F03c
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$'v39_cancel', e.status, 'cancelled', v_r, /*FIN_CRIT_1*/ case when v_cards = '[]'::jsonb then null else jsonb_build_object('comprasCartaoDesfeitas', v_cards) end);$x$,
$x$'v39_cancel', e.status, 'cancelled', v_r, null);$x$);
-- F03b
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$/*FIN_CRIT_1*/
  if exists (select 1 from app.financial_card_purchases where expense_id = p_id) then
    if not v_tes then perform app.raise_domain_error('PERMISSION_DENIED', 'Despesa lancada no cartao: somente a tesouraria cancela'); end if;
    perform private.v39_fin_need(p_church_id, 'financial.expenses.reverse');
    perform 1 from app.financial_card_statements s join app.financial_card_purchases cp on cp.card_statement_id = s.id
      where cp.expense_id = p_id for update of s;
    if exists (select 1 from app.financial_card_purchases cp join app.financial_card_statements s on s.id = cp.card_statement_id
                where cp.expense_id = p_id and s.status in ('paid', 'partially_paid')) then
      perform app.raise_domain_error('FIN_STATEMENT_PAID', 'A fatura desta compra ja foi paga: estorne o pagamento da fatura antes'); end if;
    for pr in select * from app.financial_card_purchases where expense_id = p_id order by installment_number loop
      v_rev := null;
      if pr.financial_movement_id is not null then
        v_rev := app.reverse_financial_movement(pr.financial_movement_id, v_me, 'Cancelamento da despesa: ' || v_r);
        -- o estorno nunca fica antes da compra (parcela futura)
        update app.financial_movements m set movement_date = greatest(m.movement_date, o.movement_date)
          from app.financial_movements o where m.id = v_rev and o.id = pr.financial_movement_id;
      end if;
      v_cards := v_cards || jsonb_build_object('parcela', pr.installment_number, 'valor', pr.amount, 'fatura', pr.card_statement_id,
                   'movimento', pr.financial_movement_id, 'estorno', v_rev);
      delete from app.financial_card_purchases where id = pr.id;
    end loop;
  end if;
  if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then$x$,
$x$if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then$x$);
-- F03a
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$v_r text := private.v39_fin_reason(p_reason); v_tes boolean; /*FIN_CRIT_1*/ pr record; v_cards jsonb := '[]'::jsonb; v_rev uuid;$x$,
$x$v_r text := private.v39_fin_reason(p_reason); v_tes boolean;$x$);
-- F02
select pg_temp.fc_troca('app.v39_fin_opening_balance_change(uuid,jsonb)',
$x$perform app.reverse_financial_movement(mv.id, v_me, 'Alteracao do saldo inicial: ' || v_rs);
    /*FIN_CRIT_1*/
    update app.financial_movements set movement_date = mv.movement_date where reversal_of_movement_id = mv.id;$x$,
$x$perform app.reverse_financial_movement(mv.id, v_me, 'Alteracao do saldo inicial: ' || v_rs);$x$);
-- F01
select pg_temp.fc_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$if v_closed then perform private.v39_fin_need_treasury(p_church_id); end if;
  /*FIN_CRIT_1*/
  if v_change and (v_np > 0 or v_nc > 0) then
    perform private.v39_fin_need(p_church_id, 'financial.expenses.reverse');
    perform private.v39_fin_need_treasury(p_church_id);
  end if;$x$,
$x$if v_closed then perform private.v39_fin_need_treasury(p_church_id); end if;$x$);

-- F05
create or replace function app.v39_fin_source_pending(p_church_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$

declare v_ini date := private.v39_fin_start(p_church_id); v_out jsonb := '[]'::jsonb; v_j jsonb; r record;
begin
  perform private.v39_fin_need(p_church_id, 'financial.sources.view');
  if v_ini is null then return jsonb_build_object('inicio', null, 'itens', '[]'::jsonb); end if;
  -- GC (valores que o líder registra no encontro)
  select coalesce(jsonb_agg(jsonb_build_object('tipo', 'gc', 'entidadeId', e.id, 'data', e.encounter_date,
           'titulo', coalesce(g.name, 'GC'), 'dizimo', coalesce(e.tithes, 0), 'oferta', coalesce(e.offerings, 0), 'outras', 0)
           order by e.encounter_date), '[]'::jsonb) into v_out
    from app.growth_group_encounters e left join app.growth_groups g on g.id = e.growth_group_id
   where e.church_id = p_church_id and e.encounter_date >= v_ini and e.encounter_date <= current_date
     and (coalesce(e.tithes, 0) > 0 or coalesce(e.offerings, 0) > 0)
     and not exists (select 1 from app.financial_source_batches b where b.church_id = p_church_id
                      and b.source_entity_id = e.id and b.status in ('submitted','posted'));
  -- Cultos/eventos: lê os campos de valor que existirem na ficha (nomes variam entre versões)
  for r in select x.tbl from (values ('church_events'), ('worship_services')) x(tbl) where to_regclass('app.' || x.tbl) is not null loop
    for v_j in execute format('select to_jsonb(t) from app.%I t', r.tbl) loop
      continue when v_j->>'church_id' is distinct from p_church_id::text;
      continue when coalesce((v_j->>'deleted')::boolean, false) or coalesce(v_j->>'status', '') in ('cancelled','canceled','deleted');
      declare v_dt date; v_d numeric; v_o numeric; v_x numeric; v_id uuid := (v_j->>'id')::uuid;
      begin
        begin v_dt := coalesce(v_j->>'event_date', v_j->>'service_date', v_j->>'worship_date', v_j->>'held_on', v_j->>'scheduled_on', left(v_j->>'starts_at', 10), left(v_j->>'scheduled_at', 10))::date;
        exception when others then v_dt := null; end;
        continue when v_dt is null or v_dt < v_ini or v_dt > current_date;
        begin
          v_d := coalesce(nullif(v_j->>'tithes', '')::numeric, nullif(v_j->>'tithe_amount', '')::numeric, nullif(v_j->>'dizimo', '')::numeric, 0);
          v_o := coalesce(nullif(v_j->>'offerings', '')::numeric, nullif(v_j->>'offering_amount', '')::numeric, nullif(v_j->>'oferta', '')::numeric, 0);
          v_x := coalesce(nullif(v_j->>'other_income', '')::numeric, nullif(v_j->>'other_amount', '')::numeric, nullif(v_j->>'outras', '')::numeric, 0);
        exception when others then v_d := 0; v_o := 0; v_x := 0; end;
        continue when v_d + v_o + v_x <= 0;
        continue when exists (select 1 from app.financial_source_batches b where b.church_id = p_church_id
                               and b.source_entity_id = v_id and b.status in ('submitted','posted'));
        v_out := v_out || jsonb_build_array(jsonb_build_object('tipo', 'culto', 'entidadeId', v_id, 'data', v_dt,
                   'titulo', coalesce(v_j->>'title', v_j->>'name', v_j->>'theme', 'Culto'), 'dizimo', v_d, 'oferta', v_o, 'outras', v_x));
      end;
    end loop;
  end loop;
  return jsonb_build_object('inicio', v_ini, 'itens', v_out);
end
$function$;

drop function if exists private.v39_fin_statement_open(uuid, uuid, date, int, uuid);
commit;
