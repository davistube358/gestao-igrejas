-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  me uuid; conta uuid; inst_ent uuid; inst uuid; forma uuid; cat uuid; r record; ev uuid; path text; forn uuid; card uuid;
  e1 uuid; e2 uuid; e3 uuid; s1 uuid; culto uuid; j jsonb; src jsonb; lote uuid; msg text; res text := ''; hoje date := current_date;
  ini date := date_trunc('month', current_date)::date; venc date; mov uuid; e4 uuid; pessoa uuid; jd jsonb; d_antes text; d_depois text;
begin
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true),
        set_config('request.jwt.claim.sub', mst::text, true);
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_antes from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname in ('app', 'private') and (p.proname like 'v39\_fin\_%' or p.proname = 'post_financial_card_purchase');

--@APLICAR
execute $h$
create or replace function pg_temp.f_tenta(p_sql text) returns text language plpgsql as $f$
declare m text; d text;
begin
  execute p_sql; return 'ok';
exception when others then
  get stacked diagnostics m = message_text, d = pg_exception_detail;
  return m || ' ' || coalesce(d, '');
end $f$;
$h$;

me := private.v39_fin_me();
if me is null then raise exception 'T0: Master da Demo sem acesso'; end if;
if private.v39_fin_start(c) is null or private.v39_fin_start(c) > ini then raise exception 'T0: inicio do Financeiro da Demo depois do mes atual'; end if;
select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null order by id limit 1;
select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null
 order by (private.v39_fin_method_type(c, id) = 'cash') desc limit 1;
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'expense' loop
  begin perform private.v39_fin_check_category(c, r.id, 'expense'); cat := r.id; exit; exception when others then null; end;
end loop;
if conta is null or forma is null or cat is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
path := c::text || '/finp4-teste.pdf';
insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
forn := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P4 fornecedor')) ->> 'id')::uuid;

-- F31/F34: culto com valor informado; estorno permite relançar, e só uma vez
-- culto criado agora: os antigos da Demo estao travados para edicao (24h)
insert into app.church_events (church_id, name, event_type, starts_at)
select c, 'P4 culto', e.event_type, now() - interval '1 hour' from app.church_events e where e.church_id = c limit 1 returning id into culto;
if culto is null then raise exception 'T0: Demo sem culto para copiar o tipo'; end if;
insert into app.church_event_summaries (source, record_id, church_id, tithe_amount, offering_amount, other_amount) values ('church_events', culto, c, 5, 0, 0);
src := jsonb_build_object('tipo','culto','entidadeId',culto,'data',hoje,'contaId',conta,'formaId',forma,'titulo','P4 culto',
         'itens', jsonb_build_array(jsonb_build_object('rotulo','dizimo','valor',4)));
msg := pg_temp.f_tenta(format('select app.v39_fin_source_post(%L,%L::jsonb)', c, src));
if msg not like '%FIN_SOURCE_DIFF%' then raise exception 'F34a diferenca: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_source_post(%L,%L::jsonb)', c, src || jsonb_build_object('entidadeId', gen_random_uuid())));
if msg not like '%FIN_SOURCE_INVALID%' then raise exception 'F34b origem: %', msg; end if;
lote := (app.v39_fin_source_post(c, src || jsonb_build_object('obs','contado quatro')) ->> 'id')::uuid;
if not exists (select 1 from app.financial_source_batch_items where batch_id = lote and (metadata->>'informado')::numeric = 5) then raise exception 'F34c informado'; end if;
perform app.v39_fin_source_reverse(c, lote, 'teste p4 estorno');
perform app.v39_fin_rules_save(c, jsonb_build_object('comprovanteContagem', true));
src := src || jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('rotulo','dizimo','valor',5)));
msg := pg_temp.f_tenta(format('select app.v39_fin_source_post(%L,%L::jsonb)', c, src));
if msg not like '%FIN_EVIDENCE_REQUIRED%' then raise exception 'F34d comprovante: %', msg; end if;
lote := (app.v39_fin_source_post(c, src || jsonb_build_object('comprovanteId', ev)) ->> 'id')::uuid;
msg := pg_temp.f_tenta(format('select app.v39_fin_source_post(%L,%L::jsonb)', c, src || jsonb_build_object('comprovanteId', ev)));
if msg not like '%FIN_SOURCE_DONE%' then raise exception 'F31 duplicado: %', msg; end if;
perform app.v39_fin_rules_save(c, jsonb_build_object('comprovanteContagem', false));
-- F34: dizimista, sem passar do dizimo lançado
select person_id into pessoa from app.church_people where church_id = c limit 1;
jd := app.v39_fin_donor_add(c, lote, pessoa, 3);
if jsonb_array_length(jd->'itens') <> 1 then raise exception 'F34e: %', jd; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_donor_add(%L,%L,%L,3)', c, lote, pessoa));
if msg not like '%FIN_DONOR_EXCEEDS%' then raise exception 'F34f: %', msg; end if;
jd := app.v39_fin_donor_remove(c, (jd->'itens'->0->>'id')::uuid);
if jsonb_array_length(jd->'itens') <> 0 then raise exception 'F34g: %', jd; end if;
res := res || 'F31 ok; F34 ok; ';

-- F33: fatura nao se paga com conta do Instituto
insert into app.v39_fin_entities (church_id, kind, legal_name) values (c, 'institute', 'P4 Instituto') returning id into inst_ent;
perform app.v39_fin_save_account(c, null, jsonb_build_object('nome', 'P4 conta instituto'));
select id into inst from app.financial_accounts where church_id = c and name = 'P4 conta instituto';
update app.financial_accounts set entity_id = inst_ent where id = inst;
card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P4 cartao','banco','Banco','final','4444','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P4 cartao 1','categoriaId',cat,'valor',30,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P4 compra antiga','categoriaId',cat,'valor',20,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P4 dinheiro','categoriaId',cat,'valor',7,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = requested_amount, approved_at = now(), approved_by_user_account_id = me where id in (e1, e2, e3);
perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('cartaoId',card,'data',hoje,'chave',gen_random_uuid()::text,'valor',30));
select cp.card_statement_id into s1 from app.financial_card_purchases cp where cp.expense_id = e1;
j := jsonb_build_object('data',hoje,'contaId',inst,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text,'justificativaNegativo','teste p4 saldo');
msg := pg_temp.f_tenta(format('select app.v39_fin_card_statement_pay(%L,%L,%L::jsonb)', c, s1, j));
if msg not like '%FIN_ENTITY_MISMATCH%' then raise exception 'F33a: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_card_statement_pay(%L,%L,%L::jsonb)', c, s1, j || jsonb_build_object('contaId', conta)));
if msg <> 'ok' then raise exception 'F33b conta certa: %', msg; end if;
-- F33 (suspeita): transferencia entre entidades
msg := pg_temp.f_tenta(format('select app.v39_fin_transfer(%L,%L::jsonb)', c,
         jsonb_build_object('origemId',conta,'destinoId',inst,'data',hoje,'valor',1,'chave',gen_random_uuid()::text,'justificativaNegativo','teste p4 saldo')));
res := res || 'F33 ok (transferencia Igreja->Instituto: ' || left(msg, 40) || '); ';

-- F25: mes passado fechado pela data; reabrir abre, fechar fecha de novo
if not private.v39_fin_period_closed(c, (ini - interval '1 month')::date) or private.v39_fin_period_closed(c, ini) then raise exception 'F25a'; end if;
perform app.v39_fin_reopen_period(c, extract(year from ini - interval '1 month')::int, extract(month from ini - interval '1 month')::int, 'teste p4 reabrir');
if private.v39_fin_period_closed(c, (ini - interval '1 month')::date) then raise exception 'F25b: nao reabriu'; end if;
perform app.v39_fin_close_period(c, 2000, 1, null);
perform app.v39_fin_reopen_period(c, 2000, 1, 'teste p4 reabrir');
-- aviso para fechar: sai na reabertura, uma vez por dia, e some ao fechar
if not exists (select 1 from app.notifications where church_id = c and source_type = 'fin_periodo' and status = 'unread') then raise exception 'F25g: sem aviso'; end if;
if private.v39_fin_reopen_remind(c) <> 0 then raise exception 'F25h: aviso repetido no mesmo dia'; end if;
if jsonb_array_length(app.v39_fin_overview(c, 2000, 1)->'periodo'->'reabertos') < 1 then raise exception 'F25i: lista de reabertos'; end if;
perform app.v39_fin_close_period(c, 2000, 1, null);
if exists (select 1 from app.notifications n join app.financial_periods p on p.id = n.source_id
            where n.church_id = c and n.source_type = 'fin_periodo' and n.status = 'unread' and p.period_year = 2000) then raise exception 'F25j: aviso ficou'; end if;
if not exists (select 1 from app.financial_periods p, jsonb_array_elements(p.log) x where p.church_id = c and p.period_year = 2000 and x ? 'anterior')
  then raise exception 'F25c: sem retrato anterior'; end if;
perform app.v39_fin_reopen_period(c, 2000, 1, 'teste p4 reabrir');
if app.v39_fin_overview(c, 2000, 1)->'periodo'->>'status' <> 'open' then raise exception 'F25d: overview'; end if;
update app.financial_periods set status = 'closed', closed_at = now(), closed_by_user_account_id = me
 where church_id = c and period_year = extract(year from ini - interval '1 month')::int and period_month = extract(month from ini - interval '1 month')::int;
msg := pg_temp.f_tenta(format('select app.v39_fin_recon_close(%L,%L,%s,%s,0,%L)', c, conta,
         extract(year from ini - interval '1 month')::int, extract(month from ini - interval '1 month')::int, 'teste p4'));
if msg not like '%PERIOD_CLOSED%' then raise exception 'F25e conciliar o mes: %', msg; end if;
select id into mov from app.financial_movements where church_id = c and status = 'posted' and cash_effect <> 0 and movement_date < ini limit 1;
if mov is not null then
  msg := pg_temp.f_tenta(format('select app.v39_fin_reconcile(%L,%L,true,null)', c, mov));
  if msg not like '%PERIOD_CLOSED%' then raise exception 'F25f conciliar lancamento: %', msg; end if;
end if;
-- fecha o mes atual para o F32
insert into app.financial_periods (church_id, period_year, period_month, status, closed_at, closed_by_user_account_id, snapshot, log)
values (c, extract(year from ini)::int, extract(month from ini)::int, 'closed', now(), me, '{}'::jsonb, '[]'::jsonb);
res := res || 'F25 ok; ';

-- F32: com o mes atual fechado, compra no cartao com vencimento no mes seguinte entra; dinheiro nao
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e3,
         jsonb_build_object('data',ini,'contaId',conta,'formaId',forma,'comprovanteId',ev,'valor',7,'chave',gen_random_uuid()::text,'justificativaNegativo','teste p4 saldo')));
if msg not like '%PERIOD_CLOSED%' then raise exception 'F32a dinheiro: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e2,
         jsonb_build_object('cartaoId',card,'data',ini,'valor',20,'chave',gen_random_uuid()::text)));
if msg <> 'ok' then raise exception 'F32b cartao: %', msg; end if;
select s.due_on into venc from app.financial_card_purchases cp join app.financial_card_statements s on s.id = cp.card_statement_id where cp.expense_id = e2;
if venc < (ini + interval '1 month')::date then raise exception 'F32c: vencimento % nao e do mes seguinte', venc; end if;
if not exists (select 1 from app.financial_card_purchases cp join app.financial_movements m on m.id = cp.financial_movement_id
                where cp.expense_id = e2 and m.movement_date = venc and cp.purchase_date = ini) then raise exception 'F32d: data do movimento'; end if;
-- F32: compra antiga, com a fatura ja fechada, vai para a proxima aberta
e4 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P4 compra de dois meses','categoriaId',cat,'valor',9,'vencimento',(ini + interval '1 month')::date,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 9, approved_at = now(), approved_by_user_account_id = me where id = e4;
update app.v39_fin_config set start_date = (ini - interval '3 months')::date where church_id = c;   -- so no teste
if private.v39_fin_start(c) <= (ini - interval '2 months')::date then
  perform app.v39_fin_expense_pay(c, e4, jsonb_build_object('cartaoId',card,'data',(ini - interval '2 months')::date,'valor',9,'chave',gen_random_uuid()::text));
  if not exists (select 1 from app.financial_card_purchases cp join app.financial_card_statements s on s.id = cp.card_statement_id
                  where cp.expense_id = e4 and s.due_on >= (ini + interval '1 month')::date) then raise exception 'F32e: nao foi para a fatura aberta'; end if;
  res := res || 'F32 compra antiga ok; ';
end if;
res := res || 'F32 ok; ';

-- o reverter recria o indice antigo, que nao aceita origem relancada: so no teste, tira o culto de teste do caminho
update app.financial_source_batches set source_entity_id = gen_random_uuid() where source_entity_id = culto and status = 'reversed';

--@REVERTER
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_depois from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname in ('app', 'private') and (p.proname like 'v39\_fin\_%' or p.proname = 'post_financial_card_purchase');
if replace(d_antes, chr(13), '') <> replace(d_depois, chr(13), '') then raise exception 'REVERTER falhou: corpos diferentes'; end if;
raise exception 'TESTE FIN_P4 CONCLUIDO (nada foi gravado) || % reverter ok', res;
