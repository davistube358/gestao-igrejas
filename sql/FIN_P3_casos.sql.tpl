-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  ap2 uuid := '19333104-cb1f-4aa1-aa1b-4138067e7d5a';
  me uuid; r record; conta uuid; conta2 uuid; forma uuid; cat uuid; cat2 uuid; ev uuid; path text; hoje date := current_date;
  card uuid; forn uuid; forn2 uuid; e1 uuid; e2 uuid; e3 uuid; s1 uuid; pid uuid; j jsonb; res text := ''; msg text; det text; n int; mov uuid; fora uuid; saldo numeric;
  d_antes text; d_depois text;
begin
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true),
        set_config('request.jwt.claim.sub', mst::text, true);
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_antes from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname = 'app' and p.proname like 'v39\_fin\_%';

--@APLICAR
execute $h$
create or replace function pg_temp.f_tenta(p_sql text) returns text language plpgsql as $f$
declare m text; d text; h text;
begin
  execute p_sql; return 'ok';
exception when others then
  get stacked diagnostics m = message_text, d = pg_exception_detail, h = pg_exception_hint;
  return m || ' ' || coalesce(d, '') || ' ' || coalesce(h, '');
end $f$;
$h$;

me := private.v39_fin_me();
if me is null then raise exception 'T0: Master da Demo sem acesso'; end if;
select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null order by id limit 1;
perform app.v39_fin_save_account(c, null, jsonb_build_object('nome', 'P3 conta 2'));
select id into conta2 from app.financial_accounts where church_id = c and status = 'active' and entity_id is null and id <> conta order by id limit 1;
select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) = 'cash' limit 1;
if forma is null then select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1; end if;
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'expense' loop
  begin perform private.v39_fin_check_category(c, r.id, 'expense'); if cat is null then cat := r.id; elsif cat2 is null then cat2 := r.id; exit; end if; exception when others then null; end;
end loop;
if conta is null or conta2 is null or forma is null or cat2 is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
path := c::text || '/finp3-teste.pdf';
insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
forn := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P3 fornecedor A')) ->> 'id')::uuid;
forn2 := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P3 fornecedor B')) ->> 'id')::uuid;
e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 aprovada','categoriaId',cat,'valor',10,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 10, approved_at = now(), approved_by_user_account_id = me where id = e1;

-- F07: trocar o favorecido de despesa aprovada volta para aprovacao
j := app.v39_fin_expense_correct(c, e1, jsonb_build_object('fornecedorId', forn2, 'motivo', 'teste p3 favorecido'));
select status::text into msg from app.financial_expenses where id = e1;
if not (j->>'aprovacao')::boolean or msg <> 'pending_approval' then raise exception 'F07a: % %', j, msg; end if;
-- F09: quem alterou nao aprova
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_decide(%L,%L,''approve'',null,null)', c, e1));
if msg not ilike '%alterou%' and msg not ilike '%EDITOR%' and msg not ilike '%solicitou%' then raise exception 'F09a: %', msg; end if;
res := res || 'F07 ok; F09 editor ok; ';

-- F10: saldo negativo exige justificativa
update app.financial_expenses set status = 'approved', approved_amount = 10, approved_at = now(), approved_by_user_account_id = me where id = e1;
select coalesce(sum(amount * cash_effect), 0) into saldo from app.financial_movements where account_id = conta and status in ('posted','reconciled','reversed') and movement_date <= hoje;
saldo := greatest(saldo, 0) + 100;
msg := pg_temp.f_tenta(format('select app.v39_fin_transfer(%L,%L::jsonb)', c, jsonb_build_object('origemId',conta,'destinoId',conta2,'data',hoje,'valor',saldo,'chave',gen_random_uuid()::text)));
if msg not ilike '%insuficiente%' then raise exception 'F10a: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_transfer(%L,%L::jsonb)', c, jsonb_build_object('origemId',conta,'destinoId',conta2,'data',hoje,'valor',saldo,'justificativaNegativo','cheque especial combinado','chave',gen_random_uuid()::text)));
if msg <> 'ok' then raise exception 'F10b: %', msg; end if;
select count(*) into n from app.financial_movements where church_id = c and metadata->>'saldo_negativo' = 'cheque especial combinado';
if n < 1 then raise exception 'F10c: justificativa nao gravada'; end if;
res := res || 'F10 ok; ';

-- F09: quem aprovou nao paga (regra ligada) e segunda aprovacao
perform app.v39_fin_rules_save(c, jsonb_build_object('segundaAcimaDe', 50, 'pagadorNaoAprova', true));
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e1, jsonb_build_object('data',hoje,'valor',10,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text)));
if msg not ilike '%aprovou%' then raise exception 'F09b: %', msg; end if;
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 alcada','categoriaId',cat,'valor',80,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
perform app.v39_fin_expense_submit(c, e2);
perform set_config('request.jwt.claims', json_build_object('sub', ap2, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', ap2::text, true);
j := app.v39_fin_expense_decide(c, e2, 'approve', null, null);
if not coalesce((j->>'aguardandoSegunda')::boolean, false) then raise exception 'F09c: %', j; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_decide(%L,%L,''approve'',null,null)', c, e2));
if msg not ilike '%outra pessoa%' then raise exception 'F09d: %', msg; end if;
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'pending_approval' then raise exception 'F09e: %', msg; end if;
perform set_config('request.jwt.claims', json_build_object('sub', '762073ae-1722-487e-a45f-ff102758cbb5', 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', '762073ae-1722-487e-a45f-ff102758cbb5', true);
perform app.v39_fin_expense_decide(c, e2, 'approve', null, null);
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'approved' then raise exception 'F09f: %', msg; end if;
res := res || 'F09 pagador e dupla aprovacao ok; ';
perform app.v39_fin_rules_save(c, jsonb_build_object('segundaAcimaDe', null, 'pagadorNaoAprova', false));

-- F07b: despesa paga nao troca favorecido; F26 conciliado nao estorna
perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('data',hoje,'valor',10,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text));
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_correct(%L,%L,%L::jsonb)', c, e1, jsonb_build_object('fornecedorId', forn, 'motivo', 'teste p3 pago')));
if msg not ilike '%favorecido%' then raise exception 'F07b: %', msg; end if;
select financial_movement_id, id into mov, pid from app.financial_expense_payments where expense_id = e1 and status = 'posted';
perform app.v39_fin_reconcile(c, mov, true, hoje);
msg := pg_temp.f_tenta(format('select app.v39_fin_payment_reverse(%L,%L,''teste p3 conciliado'')', c, pid));
if msg not ilike '%concilia%' then raise exception 'F26a: %', msg; end if;
perform app.v39_fin_reconcile(c, mov, false, null);
perform app.v39_fin_payment_reverse(c, pid, 'teste p3 desconciliado');
msg := pg_temp.f_tenta(format('select app.v39_fin_recon_close(%L,%L,%s,%s,123456.78)', c, conta, extract(year from hoje)::int, extract(month from hoje)::int));
if msg not ilike '%difere%' then raise exception 'F26b: %', msg; end if;
j := app.v39_fin_recon_close(c, conta, extract(year from hoje)::int, extract(month from hoje)::int, 123456.78, 'extrato de teste p3');
if not (j->>'ok')::boolean then raise exception 'F26c: %', j; end if;
res := res || 'F26 ok; ';

-- F08: juros acima do teto recusado; dentro do teto fica aguardando aprovacao; estorno cancela
perform app.v39_fin_save_category(c, null, jsonb_build_object('nome', 'Juros e encargos do cartao', 'codigo', 'P3-JUROS', 'natureza', 'expense'));
card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P3 cartao','banco','Banco','final','3333','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 cartao','categoriaId',cat,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 100, approved_at = now(), approved_by_user_account_id = me where id = e3;
perform app.v39_fin_expense_pay(c, e3, jsonb_build_object('cartaoId',card,'data',hoje,'valor',100,'chave',gen_random_uuid()::text));
select card_statement_id into s1 from app.financial_card_purchases where expense_id = e3;
j := jsonb_build_object('data',hoje,'valor',40,'juros',30,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text);
msg := pg_temp.f_tenta(format('select app.v39_fin_card_statement_pay(%L,%L,%L::jsonb)', c, s1, j));
if msg not ilike '%20%' then raise exception 'F08a: %', msg; end if;
j := app.v39_fin_card_statement_pay(c, s1, j || jsonb_build_object('juros', 5, 'categoriaJurosId', cat2));
pid := (j->>'pagamentoId')::uuid;
select ex.id, ex.status::text into e2, msg from app.v39_fin_card_rollovers ro join app.financial_expenses ex on ex.id = ro.interest_expense_id where ro.payment_id = pid;
if msg is distinct from 'pending_approval' then raise exception 'F08b: %', msg; end if;
if exists (select 1 from app.financial_expenses where id = e2 and category_id = cat2) then raise exception 'F08c: categoria veio do navegador'; end if;
perform app.v39_fin_card_payment_reverse(c, pid, 'teste p3 juros');
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'cancelled' then raise exception 'F08d: %', msg; end if;
res := res || 'F08 ok; ';

-- F27: excluir compra no cartao deixa copia
select count(*) into n from app.v39_fin_deleted_rows;
perform app.v39_fin_expense_cancel(c, e3, 'teste p3 copia');
if (select count(*) from app.v39_fin_deleted_rows) <= n then raise exception 'F27: sem copia'; end if;
res := res || 'F27 ok; ';

-- F28: soma dos itens
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 itens','categoriaId',cat,'valor',10,'vencimento',hoje,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_items_set(%L,%L,%L::jsonb)', c, e2, '[{"descricao":"x","qtd":2,"valorUnit":9}]'));
if msg not ilike '%soma dos itens%' then raise exception 'F28a: %', msg; end if;
perform app.v39_fin_expense_items_set(c, e2, '[{"descricao":"x","qtd":2,"valorUnit":5}]');
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_items_set(%L,%L,''[]''::jsonb)', c, e1));
if msg not ilike '%nao pode mais%' then raise exception 'F28b: %', msg; end if;
res := res || 'F28 ok; ';

-- F29 e F22
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'income' loop
  begin perform private.v39_fin_check_category(c, r.id, 'income'); cat2 := r.id; exit; exception when others then null; end;
end loop;
j := jsonb_build_object('contaId',conta,'categoriaId',cat2,'formaId',forma,'data',hoje,'valor',5,'anonimo',true,'chave',gen_random_uuid()::text);
msg := pg_temp.f_tenta(format('select app.v39_fin_post_income(%L,%L::jsonb)', c, j || jsonb_build_object('comprovanteId', gen_random_uuid())));
if msg not ilike '%Comprovante nao encontrado%' then raise exception 'F29: %', msg; end if;
select p.id into fora from app.people p where not exists (select 1 from app.church_people cp where cp.church_id = c and cp.person_id = p.id) limit 1;
if fora is null then res := res || 'F22 sem pessoa de outra igreja para testar; ';
else
  msg := pg_temp.f_tenta(format('select app.v39_fin_post_income(%L,%L::jsonb)', c, j || jsonb_build_object('anonimo', false, 'pessoaId', fora)));
  if msg not ilike '%nao pertence%' then raise exception 'F22: %', msg; end if;
  res := res || 'F22 ok; ';
end if;
perform app.v39_fin_post_income(c, j);
res := res || 'F29 ok; ';

-- F30: saldo inicial
perform app.v39_fin_save_account(c, null, jsonb_build_object('nome', 'P3 conta saldo'));
perform app.v39_fin_opening_balance(c, jsonb_build_object('contaId', (select id from app.financial_accounts where church_id = c and name = 'P3 conta saldo'), 'valor', 100));
select id into mov from app.financial_movements where church_id = c and movement_type::text = 'opening_balance' and status::text = 'posted' limit 1;
if mov is null then res := res || 'F30 sem saldo inicial na Demo para testar; ';
else
  msg := pg_temp.f_tenta(format('select app.v39_fin_reverse_movement(%L,%L,''teste p3 saldo inicial'')', c, mov));
  if msg not ilike '%alterar o saldo inicial%' then raise exception 'F30: %', msg; end if;
  res := res || 'F30 ok; ';
end if;

--@REVERTER
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_depois from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname = 'app' and p.proname like 'v39\_fin\_%';
if replace(d_antes, chr(13), '') <> replace(d_depois, chr(13), '') then raise exception 'REVERTER falhou: corpos diferentes'; end if;
raise exception 'TESTE FIN_P3 CONCLUIDO (nada foi gravado) || % reverter ok', res;
