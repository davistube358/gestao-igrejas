-- Gerado por sql/gerar_fin_fatura1.py. Não editar à mão.
-- Um único comando que termina sempre em erro: nada é gravado.
do $wrap$
-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
-- Roda os mesmos cenários ANTES e DEPOIS da correção; cada rodada é desfeita por uma subtransação.
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  antes text; depois text; d_pay text; d_rev text; n int;
begin
execute $h$
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_FATURA_1: ancora encontrada % vez(es) em %', n, p_fn; end if;
  execute replace(d, p_de, p_para);
end $f$;
$h$;
execute $h$
create or replace function pg_temp.f_cenarios() returns text language plpgsql as $f$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  me uuid; r record; conta uuid; forma uuid; cat uuid; ev uuid; path text; hoje date := current_date;
  card uuid; card2 uuid; e1 uuid; e2 uuid; e3 uuid; s1 uuid; s2 uuid; s3 uuid; pid uuid; res text := ''; a text; b text; st text;
begin
  me := private.v39_fin_me();
  if me is null then raise exception 'T0: usuario Master da Demo sem acesso'; end if;
  select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null limit 1;
  select id into forma from app.financial_payment_methods
   where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1;
  for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'expense' loop
    begin perform private.v39_fin_check_category(c, r.id, 'expense'); cat := r.id; exit; exception when others then null; end;
  end loop;
  if conta is null or forma is null or cat is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
  begin
    path := c::text || '/finfatura1-teste.pdf';
    insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
    set local role authenticated;
    ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
    card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','F1 valor','banco','Banco','final','1111','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
    card2 := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','F1 situacao','banco','Banco','final','2222','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
    e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','F1 compra 1','categoriaId',cat,'valor',40,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
    e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','F1 compra 2','categoriaId',cat,'valor',60,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
    e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','F1 em 2x','categoriaId',cat,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
    reset role;
    update app.financial_expenses set status = 'approved', approved_amount = requested_amount, approved_at = now(), approved_by_user_account_id = me where id in (e1, e2, e3);

    -- cenário A: pagar, estornar, lançar outra compra na mesma fatura e pagar o total
    set local role authenticated;
    perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('cartaoId',card,'data',hoje,'valor',40,'chave',gen_random_uuid()::text));
    reset role;
    select cp.card_statement_id into s1 from app.financial_card_purchases cp where cp.expense_id = e1;
    set local role authenticated;
    pid := (app.v39_fin_card_statement_pay(c, s1, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'pagamentoId')::uuid;
    perform app.v39_fin_card_payment_reverse(c, pid, 'teste fatura 1');
    perform app.v39_fin_expense_pay(c, e2, jsonb_build_object('cartaoId',card,'data',hoje,'valor',60,'chave',gen_random_uuid()::text));
    begin
      perform app.v39_fin_card_statement_pay(c, s1, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
      a := 'ok';
    exception when others then a := sqlerrm; end;
    reset role;
    if a = 'ok' then
      select s.status || ' valor=' || s.statement_amount || ' aberto=' || i.open_amount into st
        from app.financial_card_statements s join app.financial_card_statement_integrity i on i.card_statement_id = s.id where s.id = s1;
      a := 'ok (' || st || ')';
    end if;

    -- cenário B: pagar e estornar a 2a fatura; depois pagar em parte a 1a
    set local role authenticated;
    perform app.v39_fin_expense_pay(c, e3, jsonb_build_object('cartaoId',card2,'data',hoje,'valor',100,'parcelas',2,'chave',gen_random_uuid()::text));
    reset role;
    select s.id into s2 from app.financial_card_statements s where s.card_id = card2 order by s.due_on limit 1;
    select s.id into s3 from app.financial_card_statements s where s.card_id = card2 order by s.due_on offset 1 limit 1;
    if s3 is null then raise exception 'T0: a compra em 2x nao gerou duas faturas'; end if;
    set local role authenticated;
    pid := (app.v39_fin_card_statement_pay(c, s3, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'pagamentoId')::uuid;
    perform app.v39_fin_card_payment_reverse(c, pid, 'teste fatura 1');
    reset role;
    select status into st from app.financial_card_statements where id = s3;
    set local role authenticated;
    begin
      perform app.v39_fin_card_statement_pay(c, s2, jsonb_build_object('data',hoje,'valor',20,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
      b := 'ok';
    exception when others then b := sqlerrm; end;
    reset role;
    raise exception 'DESFAZER|A: % | B: apos estorno=% pagamento parcial=%', a, st, b;
  exception when others then
    if sqlerrm like 'DESFAZER|%' then res := substr(sqlerrm, 10); else raise; end if;
  end;
  return res;
end $f$;
$h$;

perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true),
        set_config('request.jwt.claim.sub', mst::text, true);
d_pay := pg_get_functiondef('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)'::regprocedure);
d_rev := pg_get_functiondef('app.v39_fin_card_payment_reverse(uuid,uuid,text)'::regprocedure);

antes := pg_temp.f_cenarios();

perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$,
$x$  /*FIN_FATURA_1*/ update app.financial_card_statements set statement_amount =
    (select purchase_amount from app.financial_card_statement_integrity where card_statement_id = s.id)
   where id = s.id;
  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$);
perform pg_temp.f_troca('app.v39_fin_card_payment_reverse(uuid,uuid,text)',
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
$x$,
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
  /*FIN_FATURA_1*/ update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now(), updated_by_user_account_id = v_me
   where x.id = pay.card_statement_id and x.status = 'closed'
     and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
$x$);
update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now()
 where x.status = 'closed'
   and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');

depois := pg_temp.f_cenarios();
if depois not like 'A: ok (paid valor=100.00 aberto=0.00)%' then raise exception 'A falhou depois da correcao: %', depois; end if;
if depois not like '%B: apos estorno=open pagamento parcial=ok' then raise exception 'B falhou depois da correcao: %', depois; end if;
select count(*) into n from app.financial_card_statements x where x.status = 'closed'
   and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
if n <> 0 then raise exception 'C falhou: % fatura(s) ainda presas', n; end if;

perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  /*FIN_FATURA_1*/ update app.financial_card_statements set statement_amount =
    (select purchase_amount from app.financial_card_statement_integrity where card_statement_id = s.id)
   where id = s.id;
  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$,
$x$  if s.status = 'open' then
    update app.financial_card_statements set status = 'closed'$x$);
perform pg_temp.f_troca('app.v39_fin_card_payment_reverse(uuid,uuid,text)',
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
  /*FIN_FATURA_1*/ update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now(), updated_by_user_account_id = v_me
   where x.id = pay.card_statement_id and x.status = 'closed'
     and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
$x$,
$x$  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;
$x$);

if replace(pg_get_functiondef('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)'::regprocedure), chr(13), '') <> replace(d_pay, chr(13), '')
   or replace(pg_get_functiondef('app.v39_fin_card_payment_reverse(uuid,uuid,text)'::regprocedure), chr(13), '') <> replace(d_rev, chr(13), '') then
  raise exception 'REVERTER falhou: corpo diferente do original'; end if;

raise exception 'TESTE FIN_FATURA_1 CONCLUIDO (nada foi gravado) || ANTES: % || DEPOIS: %', antes, depois;
end $wrap$;
