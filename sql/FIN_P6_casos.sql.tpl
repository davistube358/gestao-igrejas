declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  me uuid; outro uuid; conta uuid; forma uuid; cat uuid; cati uuid; forn uuid; ev uuid; ev2 uuid; path text; r record;
  e1 uuid; e2 uuid; rec uuid; conv uuid; mov uuid; novo uuid; corr uuid; j jsonb; msg text; res text := ''; hoje date := current_date;
  d_antes text; d_depois text; d date; chave text := gen_random_uuid()::text;
begin
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true),
        set_config('request.jwt.claim.sub', mst::text, true);
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_antes from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname in ('app', 'private') and p.proname like 'v39\_fin\_%';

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
select id into outro from app.user_accounts where id <> me order by id limit 1;
select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null order by id limit 1;
select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null
 order by (private.v39_fin_method_type(c, id) = 'cash') desc limit 1;
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'expense' loop
  begin perform private.v39_fin_check_category(c, r.id, 'expense'); cat := r.id; exit; exception when others then null; end;
end loop;
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'income' loop
  begin perform private.v39_fin_check_category(c, r.id, 'income'); cati := r.id; exit; exception when others then null; end;
end loop;
if conta is null or forma is null or cat is null or cati is null or outro is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
path := c::text || '/finp6-teste.pdf';
insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
path := c::text || '/finp6-teste2.pdf';
insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
ev2 := (app.v39_fin_evidence_register(c, path, 'teste2.pdf', 'application/pdf', 100) ->> 'id')::uuid;
forn := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P6 fornecedor')) ->> 'id')::uuid;

-- F41
mov := (app.v39_fin_post_income(c, jsonb_build_object('data', hoje, 'valor', 500, 'categoriaId', cati, 'contaId', conta, 'formaId', forma, 'anonimo', true, 'descricao', 'P6 repasse', 'chave', gen_random_uuid()::text)) ->> 'id')::uuid;
insert into app.v39_fin_grants (church_id, source_kind, instrument, grantor_name, object, status) values (c, 'private', 'outro', 'P6', 'teste', 'active') returning id into conv;
perform app.v39_fin_grant_link(c, jsonb_build_object('convenioId', conv, 'lancamentoId', mov));
corr := (app.v39_fin_income_correct(c, mov, jsonb_build_object('valor', 600, 'motivo', 'teste de correcao p6')) ->> 'id')::uuid;
update app.v39_fin_income_corrections set requested_by = outro where id = corr;   -- so no teste: quem pediu nao pode decidir
novo := (app.v39_fin_income_correction_decide(c, corr, 'approve', 'teste p6') ->> 'novoMovimento')::uuid;
if not exists (select 1 from app.v39_fin_grant_items where grant_id = conv and movement_id = novo and status = 'active') then raise exception 'F41a: vinculo nao foi para o novo'; end if;
if not exists (select 1 from app.v39_fin_grant_items where grant_id = conv and movement_id = mov and status = 'removed') then raise exception 'F41b: antigo nao ficou retirado'; end if;
if (select count(*) from app.v39_fin_grant_items where grant_id = conv and status = 'active') <> 1 then raise exception 'F41c: mais de um vinculo ativo'; end if;
res := res || 'F41 ok; ';

-- F46
rec := (app.v39_fin_recurrence_save(c, null, jsonb_build_object('nome', 'P6 aluguel', 'categoriaId', cat, 'fornecedorId', forn, 'valor', 10, 'tipo', 'monthly',
          'periodicidade', 'monthly', 'inicio', '2027-01-31', 'fim', '2027-03-31')) ->> 'id')::uuid;
if rec is null then raise exception 'F46: recorrencia nao criada'; end if;
perform app.v39_fin_recurrence_generate(c, rec);
select next_due_on into d from app.financial_expense_recurrences where id = rec;
if d <> date '2027-02-28' then raise exception 'F46a: proximo %', d; end if;
perform app.v39_fin_recurrence_generate(c, rec);
select next_due_on into d from app.financial_expense_recurrences where id = rec;
if d <> date '2027-03-31' then raise exception 'F46b: proximo %', d; end if;
perform app.v39_fin_recurrence_generate(c, rec);
msg := pg_temp.f_tenta(format('select app.v39_fin_recurrence_generate(%L,%L)', c, rec));
if msg not like '%FIN_RECURRENCE_ENDED%' then raise exception 'F46c data final: %', msg; end if;
res := res || 'F46 ok; ';

-- F47
e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P6 despesa','categoriaId',cat,'valor',9,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev)) ->> 'id')::uuid;
j := jsonb_build_object('contaId', conta, 'formaId', forma, 'data', hoje, 'valor', 9, 'comprovanteId', ev2);
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e1, j || jsonb_build_object('chave', gen_random_uuid()::text)));
if msg not like '%FIN_NOT_APPROVED%' then raise exception 'F47a rascunho: %', msg; end if;
update app.financial_expenses set status = 'approved', approved_amount = 9, approved_at = now(), approved_by_user_account_id = me where id = e1;
update app.v39_fin_config set payer_not_approver = false where church_id = c;   -- so no teste
perform app.v39_fin_expense_pay(c, e1, j || jsonb_build_object('chave', chave));
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e1, j || jsonb_build_object('chave', chave)));
if msg <> 'ok' then raise exception 'F47b mesma chave: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e1, j || jsonb_build_object('chave', gen_random_uuid()::text)));
if msg not like '%FIN_ALREADY_PAID%' then raise exception 'F47c ja paga: %', msg; end if;
res := res || 'F47 ok; ';

-- F48
msg := pg_temp.f_tenta(format('select private.v39_fin_check_date(%L,%L::date)', c, hoje + 1));
if msg not like '%FIN_FUTURE_DATE%' then raise exception 'F48a amanha: %', msg; end if;
perform private.v39_fin_check_date(c, hoje);
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P6 cartao','categoriaId',cat,'valor',5,'vencimento',hoje,'fornecedorId',forn)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 5, approved_at = now(), approved_by_user_account_id = me where id = e2;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e2, jsonb_build_object('cartaoId', gen_random_uuid(), 'data', hoje + 1, 'valor', 5, 'chave', gen_random_uuid()::text)));
if msg not like '%FIN_FUTURE_DATE%' then raise exception 'F48b cartao amanha: %', msg; end if;
res := res || 'F48 ok; ';

--@REVERTER
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_depois from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname in ('app', 'private') and p.proname like 'v39\_fin\_%';
if replace(d_antes, chr(13), '') <> replace(d_depois, chr(13), '') then raise exception 'REVERTER falhou: corpos diferentes'; end if;
raise exception 'TESTE FIN_P6 CONCLUIDO (nada foi gravado) || % reverter ok', res;
end
