-- FIN-P2: aplica e testa na igreja Demo dentro de um só bloco; o raise final desfaz tudo. Gerado por gerar_fin_p2.py.
do $wrap$
begin
create temp table p2_t (i serial, fn text, a text, b text) on commit drop;
insert into p2_t (fn, a, b) values
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$coalesce(ap.balance_due, 0) > 0$x$, $x$coalesce(ap.balance_due, 0) > 0 /*FIN_P2*/ and not exists (select 1 from app.financial_card_purchases cp where cp.expense_id = ap.expense_id)$x$),
('private.v39_fin_expenses__d5raw(uuid,text)', $x$'noCartao', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id),$x$, $x$'noCartao', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id),
      /*FIN_P2*/ 'cartaoQuitado', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id)
        and not exists (with recursive fat(id) as (
              select cp.card_statement_id from app.financial_card_purchases cp where cp.expense_id = e.id
              union
              select r.to_statement_id from app.v39_fin_card_rollovers r join fat on fat.id = r.from_statement_id where r.status = 'posted')
            select 1 from fat join app.financial_card_statements s on s.id = fat.id where s.status <> 'paid'),$x$),
('private.v39_fin_overview__d5raw(uuid,integer,integer)', $x$coalesce(sum(m.amount) filter (where m.result_effect = 1), 0)$x$, $x$/*FIN_P2*/ coalesce(sum(m.amount * m.result_effect) filter (where c.nature = 'income'), 0)$x$),
('private.v39_fin_overview__d5raw(uuid,integer,integer)', $x$coalesce(sum(m.amount) filter (where m.result_effect = -1), 0)$x$, $x$/*FIN_P2*/ coalesce(-sum(m.amount * m.result_effect) filter (where c.nature = 'expense'), 0)$x$),
('private.v39_fin_overview__d5raw(uuid,integer,integer)', $x$'lancamentos', count(*))
       from app.financial_movements m
$x$, $x$'lancamentos', count(*))
       from app.financial_movements m
       /*FIN_P2*/ left join app.financial_categories c on c.id = m.category_id
$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$'receitas', coalesce((select sum(m.amount * m.result_effect) from app.financial_movements m where$x$, $x$'receitas', coalesce((select sum(m.amount * m.result_effect) from app.financial_movements m /*FIN_P2*/ join app.financial_categories c on c.id = m.category_id where$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$and m.result_effect > 0$x$, $x$/*FIN_P2*/ and c.nature = 'income'$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$'despesas', coalesce((select -sum(m.amount * m.result_effect) from app.financial_movements m where$x$, $x$'despesas', coalesce((select -sum(m.amount * m.result_effect) from app.financial_movements m /*FIN_P2*/ join app.financial_categories c on c.id = m.category_id where$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$and m.result_effect < 0$x$, $x$/*FIN_P2*/ and c.nature = 'expense'$x$),
('app.v39_fin_group_report(uuid,integer,integer)', $x$filter (where m.result_effect > 0 and$x$, $x$filter (where /*FIN_P2*/ c.nature = 'income' and$x$),
('app.v39_fin_group_report(uuid,integer,integer)', $x$filter (where m.result_effect < 0 and$x$, $x$filter (where /*FIN_P2*/ c.nature = 'expense' and$x$),
('app.v39_fin_group_report(uuid,integer,integer)', $x$left join app.financial_movements o on o.id = m.reversal_of_movement_id$x$, $x$left join app.financial_movements o on o.id = m.reversal_of_movement_id /*FIN_P2*/ left join app.financial_categories c on c.id = m.category_id$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$and m.movement_type in ('transfer_in','transfer_out')$x$, $x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) in ('transfer_in','transfer_out')$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$'saldosIniciais', coalesce((select sum(m.amount) from$x$, $x$'saldosIniciais', coalesce((select /*FIN_P2*/ sum(m.amount * m.cash_effect) from$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$and m.movement_type = 'opening_balance'$x$, $x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) = 'opening_balance'$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$and m.movement_type = 'adjustment'$x$, $x$and /*FIN_P2*/ coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type) = 'adjustment'$x$),
('private.v39_fin_report__d5raw(uuid,integer,integer)', $x$where ep.financial_movement_id = m.id and ep.payment_kind = 'card_statement_settlement')), 0),$x$, $x$where ep.financial_movement_id in (m.id, /*FIN_P2*/ m.reversal_of_movement_id) and ep.payment_kind = 'card_statement_settlement')), 0),$x$),
('private.v39_fin_grant_report__d5raw(uuid,uuid,date,date)', $x$'favorecido', coalesce(p.full_name, ''),$x$, $x$/*FIN_P2*/ 'origTipo', (select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), 'favorecido', coalesce(p.full_name, ''),$x$),
('private.v39_fin_grant_report__d5raw(uuid,uuid,date,date)', $x$'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, 'comprovante'$x$, $x$'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, /*FIN_P2*/ 'origTipo', (select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), 'comprovante'$x$),
('app.reverse_financial_movement(uuid,uuid,text)', $x$v_reversal_type,v_source.amount,current_date,$x$, $x$v_reversal_type,v_source.amount,/*FIN_P2*/ greatest(current_date, v_source.movement_date),$x$),
('app.v39_fin_expense_save(uuid,uuid,jsonb)', $x$v_i int; v_sum numeric; v_min date; r record; v_pdt date; v_pv numeric;$x$, $x$v_i int; v_sum numeric; v_min date; r record; v_pdt date; v_pv numeric; /*FIN_P2*/ v_key text;$x$),
('app.v39_fin_expense_save(uuid,uuid,jsonb)', $x$private.v39_fin_key(p, 'v39ex'),$x$, $x$/*FIN_P2*/ v_key,$x$),
('app.v39_fin_expense_save(uuid,uuid,jsonb)', $x$perform private.v39_fin_need(p_church_id, 'financial.expenses.create');$x$, $x$perform private.v39_fin_need(p_church_id, 'financial.expenses.create');
  /*FIN_P2*/
  if v_id is null then
    v_key := private.v39_fin_key(p, 'v39ex');
    if v_key not like 'v39ex:est-nf-%' then
      perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
      select id into v_id from app.financial_expenses where church_id = p_church_id and idempotency_key = v_key;
      if v_id is not null then return jsonb_build_object('id', v_id); end if;
    end if;
  end if;$x$),
('app.v39_fin_commitment_create(uuid,jsonb)', $x$perform private.v39_fin_need(p_church_id, 'financial.commitments.create');$x$, $x$perform private.v39_fin_need(p_church_id, 'financial.commitments.create');
  /*FIN_P2*/
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':v39cm:' || (p->>'chave'), 0));
    select h.entity_id into v_id from app.financial_commitment_history h
     where h.church_id = p_church_id and h.entity_type = 'commitment' and h.action = 'v39_create' and h.metadata->>'chave' = p->>'chave' limit 1;
    if v_id is not null then return jsonb_build_object('id', v_id); end if;
  end if;$x$),
('app.v39_fin_expense_pay(uuid,uuid,jsonb)', $x$if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;$x$, $x$if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;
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
  end if;$x$),
('app.v39_fin_commitment_receive(uuid,jsonb)', $x$perform private.v39_fin_need_treasury(p_church_id);$x$, $x$perform private.v39_fin_need_treasury(p_church_id);
  /*FIN_P2*/
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
    select id into v_r from app.financial_commitment_receipts where church_id = p_church_id and commitment_id = v_c and idempotency_key = v_key;
    if v_r is not null then return jsonb_build_object('id', v_r, 'categoriaAplicada', true); end if;
  end if;$x$),
('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)', $x$if v_due < v_close then$x$, $x$if k.due_day < k.closing_day then /*FIN_P2*/$x$),
('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)', $x$reference_year = extract(year from v_ref) and reference_month = extract(month from v_ref);$x$, $x$reference_year = extract(year from v_due) and reference_month = extract(month from v_due); /*FIN_P2*/$x$),
('private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)', $x$extract(year from v_ref)::int, extract(month from v_ref)::int, v_close$x$, $x$/*FIN_P2*/ extract(year from v_due)::int, extract(month from v_due)::int, v_close$x$),
('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)', $x$v_ref := (make_date(s.reference_year, s.reference_month, 1) + interval '1 month')::date;$x$, $x$/*FIN_P2*/ v_ref := s.closing_on + 1;$x$),
('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)', $x$v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 0, v_me);$x$, $x$v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 0, v_me);
    /*FIN_P2*/ if v_next = s.id then v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 1, v_me); end if;$x$),
('app.v39_fin_invoice_save(uuid,jsonb)', $x$perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Vencimento invalido'); end;$x$, $x$perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Vencimento invalido'); end;
  /*FIN_P2*/ if v_due is not null then v_ano := extract(year from v_due)::int; v_mes := extract(month from v_due)::int; end if;$x$);
create temp table p2_defs on commit drop as
  select distinct fn::regprocedure as fn, replace(pg_get_functiondef(fn::regprocedure), chr(13), '') as def from p2_t;
execute $h$
create or replace function pg_temp.p2_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_P2: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;
create function pg_temp.p2_mig() returns void language plpgsql as $mig$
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
create function pg_temp.p2_mig_rev() returns void language plpgsql as $mig$
begin
  lock table app.financial_card_statements, app.v39_fin_card_invoice in share row exclusive mode;
  if exists (select 1 from app.financial_card_statements
              group by card_id, extract(year from closing_on), extract(month from closing_on) having count(*) > 1) then
    raise exception 'FIN_P2: colisao ao voltar o mes das faturas. Nada foi alterado.'; end if;
  update app.financial_card_statements set reference_year = reference_year + 1000
   where (reference_year, reference_month::int) is distinct from (extract(year from closing_on)::int, extract(month from closing_on)::int);
  update app.financial_card_statements set reference_year = extract(year from closing_on)::int, reference_month = extract(month from closing_on)::int
   where reference_year >= 3000;
  update app.v39_fin_card_invoice i
     set ref_year = extract(year from i.due_on - interval '1 month')::int, ref_month = extract(month from i.due_on - interval '1 month')::int
    from app.financial_cards k
   where k.id = i.card_id and k.due_day < k.closing_day and i.due_on is not null
     and (i.ref_year::int, i.ref_month::int) = (extract(year from i.due_on)::int, extract(month from i.due_on)::int);
end $mig$;
$h$;
perform pg_temp.p2_troca(t.fn::regprocedure, t.a, t.b) from (select * from p2_t order by i) t;
perform pg_temp.p2_mig();

-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
execute $h$
create or replace function pg_temp.p2_as(p_auth uuid) returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', p_auth::text, true);
end $f$;
-- soma de 'valor' de uma lista do fluxo de caixa
create or replace function pg_temp.p2_soma(p jsonb) returns numeric language sql as $f$
  select coalesce(sum((x->>'valor')::numeric), 0) from jsonb_array_elements(p) x
$f$;
-- diferença entre o caixa final e a soma das linhas do fluxo
create or replace function pg_temp.p2_sobra(f jsonb) returns numeric language sql as $f$
  select (f->>'caixaFinal')::numeric - ((f->>'caixaInicial')::numeric + pg_temp.p2_soma(f->'recebimentos') + pg_temp.p2_soma(f->'pagamentos')
       + (f->>'liquidacaoCartao')::numeric + (f->>'transferencias')::numeric + (f->>'saldosIniciais')::numeric + (f->>'ajustes')::numeric)
$f$;
$h$;

declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  me uuid; pessoa uuid; r record; ok text := ''; erro text;
  conta uuid; conta2 uuid := gen_random_uuid(); forma uuid; cat_d uuid; cat_r uuid; ev uuid; path text;
  hoje date := current_date; ano int := extract(year from current_date); mes int := extract(month from current_date);
  ov0 jsonb; ov1 jsonb; an0 jsonb; an1 jsonb; me0 jsonb; me1 jsonb; gr0 jsonb; gr1 jsonb; j jsonb; j2 jsonb;
  mov uuid; e1 uuid; e2 uuid; e3 uuid; e4 uuid; e5 uuid; pid uuid; tr uuid; grant_id uuid; camp uuid; cm uuid;
  card uuid; card2 uuid; card3 uuid; card4 uuid; s1 uuid; s2 uuid; s3 uuid; nx uuid; ch text; n int; n2 int; d date; st record;
  d_m numeric; inv uuid;
begin
  if current_date <> date '2026-12-27' and current_date < date '2026-12-20' then raise exception 'T0: datas do teste exigem hoje >= 20/12/2026'; end if;
  perform pg_temp.p2_as(mst);
  me := private.v39_fin_me(); pessoa := private.v39_fin_me_person();
  if me is null or pessoa is null then raise exception 'T0: usuario Master da Demo sem acesso'; end if;
  select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null limit 1;
  insert into app.financial_accounts
  select (jsonb_populate_record(null::app.financial_accounts, to_jsonb(a) || jsonb_build_object('id', conta2, 'name', 'P2 conta B', 'account_reference', 'p2b'))).*
    from app.financial_accounts a where a.id = conta;
  select id into forma from app.financial_payment_methods
   where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1;
  for r in select id, nature::text as nat from app.financial_categories where church_id = c or church_id is null loop
    if (r.nat = 'expense' and cat_d is null) or (r.nat = 'income' and cat_r is null) then
      begin
        perform private.v39_fin_check_category(c, r.id, r.nat);
        if r.nat = 'expense' then cat_d := r.id; else cat_r := r.id; end if;
      exception when others then null; end;
    end if;
  end loop;
  if conta is null or forma is null or cat_d is null or cat_r is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
  path := c::text || '/finp2-teste.pdf';
  insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
  set local role authenticated;
  ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;

  -- ═════ F14: estornos não viram receita/despesa e o fluxo de caixa fecha ═════
  ov0 := app.v39_fin_overview(c, ano, mes) -> 'totais';
  an0 := (select x from jsonb_array_elements(app.v39_fin_report(c, ano, null) -> 'mensal') x where (x->>'mes')::int = mes);
  me0 := app.v39_fin_report(c, ano, mes) -> 'fluxo';
  gr0 := app.v39_fin_group_report(c, ano, mes) -> 'consolidado';

  -- saldo inicial com estorno (alteração), receita mantida, despesa paga e estornada, transferência estornada, receita estornada
  perform app.v39_fin_opening_balance(c, jsonb_build_object('contaId', conta2, 'valor', 1000, 'comprovanteId', ev));
  perform app.v39_fin_opening_balance_change(c, jsonb_build_object('contaId', conta2, 'valor', 1200, 'motivo', 'teste fin p2'));
  perform app.v39_fin_post_income(c, jsonb_build_object('descricao','P2 receita','categoriaId',cat_r,'valor',500,'data',hoje,
            'contaId',conta,'formaId',forma,'anonimo',true,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  perform app.v39_fin_post_income(c, jsonb_build_object('descricao','P2 receita estornada','categoriaId',cat_r,'valor',40,'data',hoje,
            'contaId',conta,'formaId',forma,'anonimo',true,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  reset role;
  select id into mov from app.financial_movements where church_id = c and description = 'P2 receita estornada' order by created_at desc limit 1;
  set local role authenticated;
  perform app.v39_fin_reverse_movement(c, mov, 'teste estorno receita');
  e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P2 despesa estornada','categoriaId',cat_d,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  reset role;
  update app.financial_expenses set status = 'approved', approved_amount = 100, approved_at = now(), approved_by_user_account_id = me where id = e1;
  set local role authenticated;
  pid := (app.v39_fin_expense_pay(c, e1, jsonb_build_object('data',hoje,'valor',100,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'pagamentoId')::uuid;
  reset role;
  perform app.reverse_financial_expense_payment(pid, me, 'teste estorno despesa');
  set local role authenticated;
  tr := (app.v39_fin_transfer(c, jsonb_build_object('origemId',conta,'destinoId',conta2,'valor',70,'data',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  perform app.v39_fin_transfer_reverse(c, tr, 'teste estorno transferencia');

  ov1 := app.v39_fin_overview(c, ano, mes) -> 'totais';
  an1 := (select x from jsonb_array_elements(app.v39_fin_report(c, ano, null) -> 'mensal') x where (x->>'mes')::int = mes);
  me1 := app.v39_fin_report(c, ano, mes) -> 'fluxo';
  gr1 := app.v39_fin_group_report(c, ano, mes) -> 'consolidado';

  reset role;  -- as funções de apoio (pg_temp) são do dono
  if (ov1->>'entradas')::numeric - (ov0->>'entradas')::numeric <> 500 or (ov1->>'saidas')::numeric - (ov0->>'saidas')::numeric <> 0
     or (ov1->>'resultado')::numeric - (ov0->>'resultado')::numeric <> 500 then
    raise exception 'F14 falhou no Livro: % -> %', ov0, ov1; end if;
  if (an1->>'receitas')::numeric - (an0->>'receitas')::numeric <> 500 or (an1->>'despesas')::numeric - (an0->>'despesas')::numeric <> 0
     or (an1->>'resultado')::numeric - (an0->>'resultado')::numeric <> 500 then
    raise exception 'F14 falhou no mes a mes: % -> %', an0, an1; end if;
  if (gr1->>'receitas')::numeric - (gr0->>'receitas')::numeric <> 500 or (gr1->>'despesas')::numeric - (gr0->>'despesas')::numeric <> 0
     or (gr1->>'superavit')::numeric - (gr0->>'superavit')::numeric <> 500 then
    raise exception 'F14 falhou no consolidado: % -> %', gr0, gr1; end if;
  if pg_temp.p2_sobra(me1) <> pg_temp.p2_sobra(me0) then
    raise exception 'F14 falhou: fluxo de caixa nao fecha (% -> %)', pg_temp.p2_sobra(me0), pg_temp.p2_sobra(me1); end if;
  if (me1->>'transferencias')::numeric <> (me0->>'transferencias')::numeric then raise exception 'F14 falhou: transferencia estornada sobrou no fluxo'; end if;
  if (me1->>'saldosIniciais')::numeric - (me0->>'saldosIniciais')::numeric <> 1200 then
    raise exception 'F14 falhou: saldo inicial no fluxo mudou % (esperado 1200)', (me1->>'saldosIniciais')::numeric - (me0->>'saldosIniciais')::numeric; end if;
  if pg_temp.p2_soma(me1->'recebimentos') - pg_temp.p2_soma(me0->'recebimentos') <> 500
     or pg_temp.p2_soma(me1->'pagamentos') - pg_temp.p2_soma(me0->'pagamentos') <> 0 then raise exception 'F14 falhou: recebimentos/pagamentos do fluxo'; end if;
  ok := ok || 'F14-totais F14-caixa(sobra ' || pg_temp.p2_sobra(me1) || ') ';

  set local role authenticated;
  grant_id := (app.v39_fin_grant_save(c, jsonb_build_object('concedente','Concedente teste','objeto','Objeto do teste','contaId',conta2)) ->> 'id')::uuid;
  j := app.v39_fin_grant_report(c, grant_id, null, null);
  if not exists (select 1 from jsonb_array_elements(j->'movimentos') x where x->>'tipo' = 'reversal' and x->>'origTipo' = 'transfer_in')
     or not exists (select 1 from jsonb_array_elements(j->'movimentos') x where x->>'tipo' = 'reversal' and x->>'origTipo' = 'opening_balance') then
    raise exception 'F14 falhou: convenio sem origTipo: %', left((j->'movimentos')::text, 400); end if;
  ok := ok || 'F14-convenio ';

  -- ═════ F21: mês da fatura = mês do vencimento ═════
  card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P2 cartao 25/5','banco','Banco','final','2505','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
  card2 := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P2 cartao 5/15','banco','Banco','final','0515','fechamento',5,'vencimento',15,'contaId',conta)) ->> 'id')::uuid;
  card3 := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P2 cartao 31/30','banco','Banco','final','3130','fechamento',31,'vencimento',30,'contaId',conta)) ->> 'id')::uuid;
  card4 := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P2 cartao migra','banco','Banco','final','9999','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
  reset role;
  s1 := private.v39_fin_statement_for(c, card, date '2026-12-25', 0, me);
  select * into st from app.financial_card_statements where id = s1;
  if (st.reference_year, st.reference_month, st.closing_on, st.due_on) <> (2027, 1::smallint, date '2026-12-25', date '2027-01-05') then
    raise exception 'F21 falhou (virada de ano): %/% fecha % vence %', st.reference_month, st.reference_year, st.closing_on, st.due_on; end if;
  s2 := private.v39_fin_statement_for(c, card, date '2026-12-26', 0, me);
  select * into st from app.financial_card_statements where id = s2;
  if (st.reference_year, st.reference_month, st.due_on) <> (2027, 2::smallint, date '2027-02-05') then
    raise exception 'F21 falhou (depois do fechamento): %/% vence %', st.reference_month, st.reference_year, st.due_on; end if;
  if private.v39_fin_statement_for(c, card, date '2026-12-20', 0, me) <> s1 or private.v39_fin_statement_for(c, card, date '2026-12-20', 1, me) <> s2 then
    raise exception 'F21 falhou: a mesma fatura nao foi reaproveitada'; end if;
  if private.v39_fin_statement_for(c, card3, date '2027-03-15', 0, me) = private.v39_fin_statement_for(c, card3, date '2027-04-15', 0, me) then
    raise exception 'F21 falhou: ciclos diferentes cairam na mesma fatura (mes curto)'; end if;
  ok := ok || 'F21-referencia ';

  -- ═════ F11: compra no cartão fora de contas a pagar; cartaoQuitado ═════
  set local role authenticated;
  e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P2 no cartao virada','categoriaId',cat_d,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P2 sem cartao','categoriaId',cat_d,'valor',80,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  e4 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P2 cartao ano novo','categoriaId',cat_d,'valor',60,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  reset role;
  update app.financial_expenses set status = 'approved', approved_amount = requested_amount, approved_at = now(), approved_by_user_account_id = me where id in (e2, e3, e4);
  set local role authenticated;
  perform app.v39_fin_expense_pay(c, e2, jsonb_build_object('cartaoId',card,'data',date '2026-12-20','valor',100,'chave',gen_random_uuid()::text));
  ch := gen_random_uuid()::text;
  j := app.v39_fin_expense_pay(c, e4, jsonb_build_object('cartaoId',card2,'data',date '2026-12-02','valor',60,'chave',ch));
  -- F16 no cartão: repetir a chave não duplica nem dá erro
  j2 := app.v39_fin_expense_pay(c, e4, jsonb_build_object('cartaoId',card2,'data',date '2026-12-02','valor',60,'chave',ch));
  reset role;
  select count(*) into n from app.financial_card_purchases where expense_id = e4;
  if n <> 1 or j2 <> j then raise exception 'F16 falhou no cartao: % compras, % / %', n, j, j2; end if;
  select cp.card_statement_id into s3 from app.financial_card_purchases cp where cp.expense_id = e4;
  if not exists (select 1 from app.financial_accounts_payable ap where ap.expense_id = e2 and ap.balance_due > 0 and ap.status in ('approved','partially_paid','pending_approval')) then
    ok := ok || '(aviso: a view ja nao listava a compra) '; end if;
  set local role authenticated;
  j := app.v39_fin_report(c, ano, mes) -> 'contasPagar';
  if exists (select 1 from jsonb_array_elements(j) x where x->>'descricao' in ('P2 no cartao virada', 'P2 cartao ano novo')) then
    raise exception 'F11 falhou: compra no cartao em contas a pagar'; end if;
  if not exists (select 1 from jsonb_array_elements(j) x where x->>'descricao' = 'P2 sem cartao') then
    raise exception 'F11 falhou: despesa comum sumiu de contas a pagar'; end if;
  j := app.v39_fin_expenses(c, 'todas');
  if exists (select 1 from jsonb_array_elements(j) x where x->>'id' in (e2::text, e3::text, e4::text) and coalesce(x->>'cartaoQuitado', '') <> 'false') then
    raise exception 'F11 falhou: cartaoQuitado deveria ser false antes de pagar'; end if;
  ok := ok || 'F11-contas ';

  -- pagamento parcial: o saldo passa para o mês de vencimento seguinte, virando o ano
  perform app.v39_fin_card_statement_pay(c, s3, jsonb_build_object('data',hoje,'valor',25,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  reset role;
  select s.* into st from app.v39_fin_card_rollovers ro join app.financial_card_statements s on s.id = ro.to_statement_id where ro.from_statement_id = s3 and ro.status = 'posted';
  if (st.reference_year, st.reference_month, st.due_on) is distinct from (2027, 1::smallint, date '2027-01-15') or st.id = s3 then
    raise exception 'F21 falhou: saldo foi para %/% vence %', st.reference_month, st.reference_year, st.due_on; end if;
  nx := st.id;
  set local role authenticated;
  j := app.v39_fin_expenses(c, 'todas');
  if exists (select 1 from jsonb_array_elements(j) x where x->>'id' = e4::text and x->>'cartaoQuitado' <> 'false') then
    raise exception 'F11 falhou: quitado com saldo na fatura seguinte'; end if;
  perform app.v39_fin_card_statement_pay(c, nx, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  j := app.v39_fin_expenses(c, 'todas');
  if not exists (select 1 from jsonb_array_elements(j) x where x->>'id' = e4::text and x->>'cartaoQuitado' = 'true')
     or not exists (select 1 from jsonb_array_elements(j) x where x->>'id' = e2::text and x->>'cartaoQuitado' = 'false') then
    raise exception 'F11 falhou: cartaoQuitado depois de pagar'; end if;
  ok := ok || 'F11-quitado F21-saldo-virada ';

  -- importação grava o mês do vencimento, mesmo que a tela mande o mês do fechamento
  inv := (app.v39_fin_invoice_save(c, jsonb_build_object('cartaoId',card,'ano',2026,'mes',12,'vencimento','2027-01-05','total',100)) ->> 'id')::uuid;
  reset role;
  if (select (ref_year::int, ref_month::int) <> (2027, 1) from app.v39_fin_card_invoice where id = inv) then raise exception 'F21 falhou: fatura importada no mes errado'; end if;
  ok := ok || 'F21-importacao ';

  -- migração: duas faturas na regra antiga, em meses seguidos (colidiriam numa troca linha a linha); idempotente
  insert into app.financial_card_statements (church_id, card_id, reference_year, reference_month, closing_on, due_on, status)
  values (c, card4, 2026, 11, '2026-11-25', '2026-12-05', 'open'), (c, card4, 2026, 12, '2026-12-25', '2027-01-05', 'open');
  insert into app.v39_fin_card_invoice (church_id, card_id, ref_year, ref_month, due_on, total_amount, source, created_by_user_account_id)
  values (c, card4, 2026, 12, '2027-01-05', 10, 'manual', me);
  for n2 in 1 .. 2 loop
    perform pg_temp.p2_mig();
    if (select string_agg(reference_year || '-' || reference_month, ',' order by due_on) from app.financial_card_statements where card_id = card4) <> '2026-12,2027-1'
       or (select string_agg(ref_year || '-' || ref_month, ',') from app.v39_fin_card_invoice where card_id = card4) <> '2027-1' then
      raise exception 'F21 falhou: migracao, rodada %', n2; end if;
  end loop;
  begin
    insert into app.financial_card_statements (church_id, card_id, reference_year, reference_month, closing_on, due_on, status)
    values (c, card4, 2030, 1, '2026-12-26', '2027-01-20', 'open');
    perform pg_temp.p2_mig();
    erro := null;
  exception when others then erro := sqlerrm; end;
  if erro is null or erro !~ 'FIN_P2' then raise exception 'F21 falhou: colisao nao detectada (%)', erro; end if;
  ok := ok || 'F21-migracao ';

  -- ═════ F15: estorno de lançamento futuro fica na data dele; de lançamento passado, hoje ═════
  select m.id, m.movement_date into mov, d from app.financial_card_purchases cp join app.financial_movements m on m.id = cp.financial_movement_id
   where cp.expense_id = e2;
  if d <= current_date then raise exception 'F15: a parcela de teste deveria ser futura (%)', d; end if;
  pid := app.reverse_financial_movement(mov, me, 'teste estorno futuro');
  if (select movement_date from app.financial_movements where id = pid) <> d then raise exception 'F15 falhou: estorno antes do original'; end if;
  set local role authenticated;
  perform app.v39_fin_post_income(c, jsonb_build_object('descricao','P2 receita antiga','categoriaId',cat_r,'valor',15,'data',date '2026-12-10',
            'contaId',conta,'formaId',forma,'anonimo',true,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  reset role;
  select id into mov from app.financial_movements where church_id = c and description = 'P2 receita antiga' order by created_at desc limit 1;
  pid := app.reverse_financial_movement(mov, me, 'teste estorno passado');
  if (select movement_date from app.financial_movements where id = pid) <> current_date then raise exception 'F15 falhou: estorno de data passada nao ficou hoje'; end if;
  -- o saldo inicial alterado (FIN_CRIT_1) continua estornado na data do original
  if exists (select 1 from app.financial_movements x join app.financial_movements o on o.id = x.reversal_of_movement_id
              where o.account_id = conta2 and o.movement_type = 'opening_balance' and x.movement_date <> o.movement_date) then
    raise exception 'F15 falhou: estorno do saldo inicial mudou de data'; end if;
  ok := ok || 'F15 ';

  -- ═════ F16: a mesma chave não duplica nem dá erro ═════
  set local role authenticated;
  ch := gen_random_uuid()::text;
  j := jsonb_build_object('descricao','P2 repetida','categoriaId',cat_d,'valor',55,'vencimento',hoje,'comprovanteId',ev,'chave',ch);
  e5 := (app.v39_fin_expense_save(c, null, j) ->> 'id')::uuid;
  if (app.v39_fin_expense_save(c, null, j) ->> 'id')::uuid <> e5 then raise exception 'F16 falhou: expense_save devolveu outro id'; end if;
  reset role;
  select count(*) into n from app.financial_expenses where church_id = c and description = 'P2 repetida';
  if n <> 1 then raise exception 'F16 falhou: % despesas', n; end if;
  update app.financial_expenses set status = 'approved', approved_amount = 55, approved_at = now(), approved_by_user_account_id = me where id = e5;
  set local role authenticated;
  j := jsonb_build_object('data',hoje,'valor',55,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text);
  pid := (app.v39_fin_expense_pay(c, e5, j) ->> 'pagamentoId')::uuid;
  if (app.v39_fin_expense_pay(c, e5, j) ->> 'pagamentoId')::uuid is distinct from pid then raise exception 'F16 falhou: expense_pay devolveu outro pagamento'; end if;
  begin
    perform app.v39_fin_expense_pay(c, e5, j || jsonb_build_object('chave', gen_random_uuid()::text));
    erro := null;
  exception when others then erro := sqlerrm; end;
  if erro is null then raise exception 'F16 falhou: chave nova pagou despesa ja paga'; end if;
  reset role;
  select count(*) into n from app.financial_expense_payments where expense_id = e5;
  if n <> 1 then raise exception 'F16 falhou: % pagamentos', n; end if;
  ok := ok || 'F16-despesa F16-pagamento F16-cartao ';

  set local role authenticated;
  camp := (app.v39_fin_campaign_save(c, null, jsonb_build_object('nome','P2 campanha','objetivo','Teste de repeticao')) ->> 'id')::uuid;
  j := jsonb_build_object('campanhaId',camp,'pessoaId',pessoa,'total',300,'parcelas',3,'primeiroVencimento',hoje,'chave',gen_random_uuid()::text);
  cm := (app.v39_fin_commitment_create(c, j) ->> 'id')::uuid;
  if (app.v39_fin_commitment_create(c, j) ->> 'id')::uuid <> cm then raise exception 'F16 falhou: commitment_create devolveu outro id'; end if;
  reset role;
  select count(*) into n from app.financial_commitments where campaign_id = camp;
  select count(*) into n2 from app.financial_commitment_installments where commitment_id = cm;
  if n <> 1 or n2 <> 3 then raise exception 'F16 falhou: % compromissos, % parcelas', n, n2; end if;
  set local role authenticated;
  j := jsonb_build_object('compromissoId',cm,'valor',300,'data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text);
  pid := (app.v39_fin_commitment_receive(c, j) ->> 'id')::uuid;
  if (app.v39_fin_commitment_receive(c, j) ->> 'id')::uuid is distinct from pid then raise exception 'F16 falhou: receive devolveu outro recibo'; end if;
  reset role;
  select count(*) into n from app.financial_commitment_receipts where commitment_id = cm;
  if n <> 1 then raise exception 'F16 falhou: % recebimentos', n; end if;
  ok := ok || 'F16-compromisso F16-recebimento ';

  -- a permissão continua sendo conferida antes de devolver o resultado anterior
  perform pg_temp.p2_as(gen_random_uuid());
  set local role authenticated;
  begin
    perform app.v39_fin_commitment_receive(c, j);
    erro := null;
  exception when others then erro := sqlerrm; end;
  if erro is null then raise exception 'F16 falhou: usuario sem acesso recebeu o resultado repetido'; end if;
  reset role;
  perform pg_temp.p2_as(mst);
  ok := ok || 'F16-permissao ';

  -- ═════ reverter devolve as funções exatamente como estavam ═════
  for r in select t.fn, t.a, t.b from p2_t t order by t.i desc loop perform pg_temp.p2_troca(r.fn::regprocedure, r.b, r.a); end loop;
  select count(*) into n from p2_defs x where replace(pg_get_functiondef(x.fn), chr(13), '') <> x.def;
  if n <> 0 then raise exception 'REVERTER falhou: % funcoes diferentes', n; end if;
  perform pg_temp.p2_mig_rev();
  if (select string_agg(reference_year || '-' || reference_month, ',' order by due_on) from app.financial_card_statements where card_id = card4) <> '2026-11,2026-12'
     or (select string_agg(ref_year || '-' || ref_month, ',') from app.v39_fin_card_invoice where card_id = card4) <> '2026-12' then
    raise exception 'REVERTER falhou: meses das faturas'; end if;
  ok := ok || 'REVERTER';

  raise exception 'TESTE FIN_P2 CONCLUIDO (nada foi gravado): %', ok;
end;
end $wrap$;
