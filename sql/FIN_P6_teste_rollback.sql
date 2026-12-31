-- Gerado por sql/gerar_fin_p6.py. Não editar à mão.
-- Um único comando que termina sempre em erro: nada é gravado.
do $wrap$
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

execute $b$
create table if not exists app.v39_fin_p6_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
$b$;
execute $b$
alter table app.v39_fin_p6_backup enable row level security;
$b$;
execute $b$
revoke all on app.v39_fin_p6_backup from public, anon, authenticated;
$b$;
execute $b$
insert into app.v39_fin_p6_backup (fn, def)
select x, pg_get_functiondef(x::regprocedure) from unnest(array['app.v39_fin_income_correction_decide(uuid,uuid,text,text)', 'app.v39_fin_recurrence_generate(uuid,uuid)', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'private.v39_fin_check_date(uuid,date)']) x
on conflict (fn) do nothing;
$b$;
execute $h$
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_P6: ancora encontrada % vez(es) em % :: %', n, p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
$h$;
if exists (select 1 from unnest(array['app.v39_fin_income_correction_decide(uuid,uuid,text,text)', 'app.v39_fin_recurrence_generate(uuid,uuid)',
    'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'private.v39_fin_check_date(uuid,date)']) x where pg_get_functiondef(x::regprocedure) like '%FIN_P6%') then
  raise exception 'FIN_P6 ja aplicado';
end if;

-- F41: a correcao de valor leva o vinculo do convenio para o lancamento novo (o antigo fica como retirado)
perform pg_temp.f_troca('app.v39_fin_income_correction_decide(uuid,uuid,text,text)',
$x$update app.v39_fin_income_corrections set status = 'approved'$x$,
$x$/*FIN_P6 F41*/
  with antigo as (
    update app.v39_fin_grant_items set status = 'removed', removed_at = now(), removed_by_user_account_id = v_me, removal_reason = 'Correção de valor aprovada'
     where church_id = p_church_id and movement_id = m.id and status = 'active' returning grant_id)
  insert into app.v39_fin_grant_items (church_id, grant_id, movement_id, created_by_user_account_id)
  select p_church_id, grant_id, v_new, v_me from antigo;
  update app.v39_fin_income_corrections set status = 'approved'$x$);

-- F46: respeita a data final e mantem o dia do primeiro vencimento (31 volta a ser 31 depois de fevereiro)
perform pg_temp.f_troca('app.v39_fin_recurrence_generate(uuid,uuid)',
$x$v_exp := app.generate_financial_expense_occurrence(p_id, r.next_due_on, v_me);$x$,
$x$/*FIN_P6 F46*/ if r.ends_on is not null and r.next_due_on > r.ends_on then
    perform app.raise_domain_error('FIN_RECURRENCE_ENDED', 'Esta conta fixa terminou em ' || to_char(r.ends_on, 'DD/MM/YYYY') || '. Mude a data final para gerar de novo.'); end if;
  v_exp := app.generate_financial_expense_occurrence(p_id, r.next_due_on, v_me);$x$);
perform pg_temp.f_troca('app.v39_fin_recurrence_generate(uuid,uuid)',
$x$update app.financial_expense_recurrences set next_due_on = (r.next_due_on + make_interval(months =>
       case r.recurrence_type when 'monthly' then 1 when 'quarterly' then 3 when 'semiannual' then 6 when 'annual' then 12 else coalesce(r.interval_months, 1) end))::date,
       updated_at = now() where id = p_id;$x$,
$x$update app.financial_expense_recurrences set next_due_on = (
       select (m.ini + (least(extract(day from r.starts_on)::int, extract(day from (m.ini + interval '1 month - 1 day'))::int) - 1) * interval '1 day')::date
         from (select date_trunc('month', r.next_due_on) + make_interval(months =>
                 case r.recurrence_type when 'monthly' then 1 when 'quarterly' then 3 when 'semiannual' then 6 when 'annual' then 12 else coalesce(r.interval_months, 1) end) as ini) m),
       updated_at = now() where id = p_id;$x$);

-- F47: despesa ja paga responde "ja foi paga", nao "nao aprovada"
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$if e.status not in ('approved','partially_paid') then$x$,
$x$/*FIN_P6 F47*/ if e.status = 'paid' then perform app.raise_domain_error('FIN_ALREADY_PAID', 'Esta despesa já foi paga. Atualize a tela.'); end if;
  if e.status not in ('approved','partially_paid') then$x$);

-- F48: data de amanha deixa de ser aceita (o banco esta em America/Sao_Paulo)
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$if v_dt > current_date + 1 then$x$, $x$/*FIN_P6 F48*/ if v_dt > current_date then$x$);
perform pg_temp.f_troca('private.v39_fin_check_date(uuid,date)',
$x$if p_date > current_date + 1 then$x$, $x$/*FIN_P6 F48*/ if p_date > current_date then$x$);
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

for r in select def from app.v39_fin_p6_backup loop execute r.def; end loop;
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_depois from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname in ('app', 'private') and p.proname like 'v39\_fin\_%';
if replace(d_antes, chr(13), '') <> replace(d_depois, chr(13), '') then raise exception 'REVERTER falhou: corpos diferentes'; end if;
raise exception 'TESTE FIN_P6 CONCLUIDO (nada foi gravado) || % reverter ok', res;
end
$wrap$;
