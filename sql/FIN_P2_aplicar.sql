-- FIN-P2: F11, F14, F15, F16 e F21 da auditoria do Financeiro. Gerado por gerar_fin_p2.py.
-- Publicar JUNTO com o front (mês da fatura = mês do vencimento).
begin;
create or replace function pg_temp.p2_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_P2: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;

-- F11a
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$coalesce(ap.balance_due, 0) > 0$x$,
$x$coalesce(ap.balance_due, 0) > 0 /*FIN_P2*/ and not exists (select 1 from app.financial_card_purchases cp where cp.expense_id = ap.expense_id)$x$);
-- F11b
select pg_temp.p2_troca('private.v39_fin_expenses__d5raw(uuid,text)',
$x$'noCartao', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id),$x$,
$x$'noCartao', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id),
      /*FIN_P2*/ 'cartaoQuitado', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id)
        and not exists (with recursive fat(id) as (
              select cp.card_statement_id from app.financial_card_purchases cp where cp.expense_id = e.id
              union
              select r.to_statement_id from app.v39_fin_card_rollovers r join fat on fat.id = r.from_statement_id where r.status = 'posted')
            select 1 from fat join app.financial_card_statements s on s.id = fat.id where s.status <> 'paid'),$x$);
-- F14a
select pg_temp.p2_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$coalesce(sum(m.amount) filter (where m.result_effect = 1), 0)$x$,
$x$/*FIN_P2*/ coalesce(sum(m.amount * m.result_effect) filter (where c.nature = 'income'), 0)$x$);
-- F14b
select pg_temp.p2_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$coalesce(sum(m.amount) filter (where m.result_effect = -1), 0)$x$,
$x$/*FIN_P2*/ coalesce(-sum(m.amount * m.result_effect) filter (where c.nature = 'expense'), 0)$x$);
-- F14c
select pg_temp.p2_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$'lancamentos', count(*))
       from app.financial_movements m
$x$,
$x$'lancamentos', count(*))
       from app.financial_movements m
       /*FIN_P2*/ left join app.financial_categories c on c.id = m.category_id
$x$);
-- F14d
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$'receitas', coalesce((select sum(m.amount * m.result_effect) from app.financial_movements m where$x$,
$x$'receitas', coalesce((select sum(m.amount * m.result_effect) from app.financial_movements m /*FIN_P2*/ join app.financial_categories c on c.id = m.category_id where$x$);
-- F14d2
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$and m.result_effect > 0$x$,
$x$/*FIN_P2*/ and c.nature = 'income'$x$);
-- F14e
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$'despesas', coalesce((select -sum(m.amount * m.result_effect) from app.financial_movements m where$x$,
$x$'despesas', coalesce((select -sum(m.amount * m.result_effect) from app.financial_movements m /*FIN_P2*/ join app.financial_categories c on c.id = m.category_id where$x$);
-- F14e2
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$and m.result_effect < 0$x$,
$x$/*FIN_P2*/ and c.nature = 'expense'$x$);
-- F14f
select pg_temp.p2_troca('app.v39_fin_group_report(uuid,integer,integer)',
$x$filter (where m.result_effect > 0 and$x$,
$x$filter (where /*FIN_P2*/ c.nature = 'income' and$x$);
-- F14g
select pg_temp.p2_troca('app.v39_fin_group_report(uuid,integer,integer)',
$x$filter (where m.result_effect < 0 and$x$,
$x$filter (where /*FIN_P2*/ c.nature = 'expense' and$x$);
-- F14h
select pg_temp.p2_troca('app.v39_fin_group_report(uuid,integer,integer)',
$x$left join app.financial_movements o on o.id = m.reversal_of_movement_id$x$,
$x$left join app.financial_movements o on o.id = m.reversal_of_movement_id /*FIN_P2*/ left join app.financial_categories c on c.id = m.category_id$x$);
-- F14i
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$and m.movement_type in ('transfer_in','transfer_out')$x$,
$x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) in ('transfer_in','transfer_out')$x$);
-- F14j
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$'saldosIniciais', coalesce((select sum(m.amount) from$x$,
$x$'saldosIniciais', coalesce((select /*FIN_P2*/ sum(m.amount * m.cash_effect) from$x$);
-- F14k
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$and m.movement_type = 'opening_balance'$x$,
$x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) = 'opening_balance'$x$);
-- F14l
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$and m.movement_type = 'adjustment'$x$,
$x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) = 'adjustment'$x$);
-- F14m
select pg_temp.p2_troca('private.v39_fin_report__d5raw(uuid,integer,integer)',
$x$where ep.financial_movement_id = m.id and ep.payment_kind = 'card_statement_settlement')), 0),$x$,
$x$where ep.financial_movement_id in (m.id, /*FIN_P2*/ m.reversal_of_movement_id) and ep.payment_kind = 'card_statement_settlement')), 0),$x$);
-- F14n
select pg_temp.p2_troca('private.v39_fin_grant_report__d5raw(uuid,uuid,date,date)',
$x$'favorecido', coalesce(p.full_name, ''),$x$,
$x$/*FIN_P2*/ 'origTipo', (select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), 'favorecido', coalesce(p.full_name, ''),$x$);
-- F14o
select pg_temp.p2_troca('private.v39_fin_grant_report__d5raw(uuid,uuid,date,date)',
$x$'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, 'comprovante'$x$,
$x$'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, /*FIN_P2*/ 'origTipo', (select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), 'comprovante'$x$);
-- F15
select pg_temp.p2_troca('app.reverse_financial_movement(uuid,uuid,text)',
$x$v_reversal_type,v_source.amount,current_date,$x$,
$x$v_reversal_type,v_source.amount,/*FIN_P2*/ greatest(current_date, v_source.movement_date),$x$);
-- F16a
select pg_temp.p2_troca('app.v39_fin_expense_save(uuid,uuid,jsonb)',
$x$v_i int; v_sum numeric; v_min date; r record; v_pdt date; v_pv numeric;$x$,
$x$v_i int; v_sum numeric; v_min date; r record; v_pdt date; v_pv numeric; /*FIN_P2*/ v_key text;$x$);
-- F16b
select pg_temp.p2_troca('app.v39_fin_expense_save(uuid,uuid,jsonb)',
$x$private.v39_fin_key(p, 'v39ex'),$x$,
$x$/*FIN_P2*/ v_key,$x$);
-- F16c
select pg_temp.p2_troca('app.v39_fin_expense_save(uuid,uuid,jsonb)',
$x$perform private.v39_fin_need(p_church_id, 'financial.expenses.create');$x$,
$x$perform private.v39_fin_need(p_church_id, 'financial.expenses.create');
  /*FIN_P2*/
  if v_id is null then
    v_key := private.v39_fin_key(p, 'v39ex');
    if v_key not like 'v39ex:est-nf-%' then
      perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
      select id into v_id from app.financial_expenses where church_id = p_church_id and idempotency_key = v_key;
      if v_id is not null then return jsonb_build_object('id', v_id); end if;
    end if;
  end if;$x$);
-- F16d
select pg_temp.p2_troca('app.v39_fin_commitment_create(uuid,jsonb)',
$x$perform private.v39_fin_need(p_church_id, 'financial.commitments.create');$x$,
$x$perform private.v39_fin_need(p_church_id, 'financial.commitments.create');
  /*FIN_P2*/
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':v39cm:' || (p->>'chave'), 0));
    select h.entity_id into v_id from app.financial_commitment_history h
     where h.church_id = p_church_id and h.entity_type = 'commitment' and h.action = 'v39_create' and h.metadata->>'chave' = p->>'chave' limit 1;
    if v_id is not null then return jsonb_build_object('id', v_id); end if;
  end if;$x$);
-- F16e
select pg_temp.p2_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;$x$,
$x$if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
  /*FIN_P2*/
  if nullif(btrim(p->>'chave'), '') is not null then
    v_key := private.v39_fin_key(p, 'v39pay');
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
    select id into v_pid from app.financial_expense_payments where church_id = p_church_id and expense_id = p_id and idempotency_key = v_key;
    if v_pid is not null then return jsonb_build_object('ok', true, 'pagamentoId', v_pid); end if;
    -- cartão não gera pagamento: a chave fica no histórico da despesa
    if exists (select 1 from app.financial_expense_history h where h.church_id = p_church_id and h.entity_id = p_id
                and h.action = 'v39_card_purchase' and h.metadata->>'chave' = p->>'chave')
       and exists (select 1 from app.financial_card_purchases where expense_id = p_id) then
      return jsonb_build_object('ok', true, 'cartao', true); end if;
  end if;$x$);
-- F16f
select pg_temp.p2_troca('app.v39_fin_commitment_receive(uuid,jsonb)',
$x$perform private.v39_fin_need_treasury(p_church_id);$x$,
$x$perform private.v39_fin_need_treasury(p_church_id);
  /*FIN_P2*/
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
    select id into v_r from app.financial_commitment_receipts where church_id = p_church_id and commitment_id = v_c and idempotency_key = v_key;
    if v_r is not null then return jsonb_build_object('id', v_r, 'categoriaAplicada', true); end if;
  end if;$x$);
-- F21a
select pg_temp.p2_troca('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)',
$x$if v_due < v_close then$x$,
$x$if k.due_day < k.closing_day then /*FIN_P2*/$x$);
-- F21b
select pg_temp.p2_troca('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)',
$x$reference_year = extract(year from v_ref) and reference_month = extract(month from v_ref);$x$,
$x$reference_year = extract(year from v_due) and reference_month = extract(month from v_due); /*FIN_P2*/$x$);
-- F21c
select pg_temp.p2_troca('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)',
$x$extract(year from v_ref)::int, extract(month from v_ref)::int, v_close$x$,
$x$/*FIN_P2*/ extract(year from v_due)::int, extract(month from v_due)::int, v_close$x$);
-- F21d
select pg_temp.p2_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$v_ref := (make_date(s.reference_year, s.reference_month, 1) + interval '1 month')::date;$x$,
$x$/*FIN_P2*/ v_ref := s.closing_on + 1;$x$);
-- F21e
select pg_temp.p2_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 0, v_me);$x$,
$x$v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 0, v_me);
    /*FIN_P2*/ if v_next = s.id then v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 1, v_me); end if;$x$);
-- F21f
select pg_temp.p2_troca('app.v39_fin_invoice_save(uuid,jsonb)',
$x$perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Vencimento invalido'); end;$x$,
$x$perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Vencimento invalido'); end;
  /*FIN_P2*/ if v_due is not null then v_ano := extract(year from v_due)::int; v_mes := extract(month from v_due)::int; end if;$x$);

-- F21: dados
do $mig$
begin
  lock table app.financial_card_statements, app.v39_fin_card_invoice in share row exclusive mode;
  if exists (select 1 from app.financial_card_statements
              group by card_id, extract(year from due_on), extract(month from due_on) having count(*) > 1) then
    raise exception 'FIN_P2: duas faturas do mesmo cartao vencem no mesmo mes. Nada foi alterado.'; end if;
  if exists (select 1 from app.v39_fin_card_invoice where status = 'active' and due_on is not null
              group by church_id, card_id, extract(year from due_on), extract(month from due_on) having count(*) > 1) then
    raise exception 'FIN_P2: duas faturas importadas ativas vencem no mesmo mes. Nada foi alterado.'; end if;
  update app.financial_card_statements set reference_year = reference_year + 1000
   where (reference_year, reference_month::int) is distinct from (extract(year from due_on)::int, extract(month from due_on)::int);
  update app.financial_card_statements set reference_year = extract(year from due_on)::int, reference_month = extract(month from due_on)::int
   where reference_year >= 3000;
  update app.v39_fin_card_invoice set ref_year = extract(year from due_on)::int, ref_month = extract(month from due_on)::int
   where due_on is not null and (ref_year::int, ref_month::int) is distinct from (extract(year from due_on)::int, extract(month from due_on)::int);
end $mig$;
commit;
