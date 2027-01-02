-- FIN_EXPORT_1: teste com rollback na igreja Demo. Termina SEMPRE em erro, desfazendo tudo.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  u_fora uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';  -- discípulo, sem Financeiro
  me uuid; r record; conta uuid; forma uuid; cat uuid; cat2 uuid; ev uuid; path text; hoje date := current_date;
  card uuid; e1 uuid; e2 uuid; s1 uuid; s2 uuid; p1 uuid; j jsonb; j0 jsonb; n int; a numeric; b numeric; msg text;
begin
  execute $d$
-- FIN_EXPORT_1: exportação para o contador (opção A da auditoria): livro caixa em regime de caixa.
-- Cria: código contábil das contas financeiras (tabela própria) e duas funções de leitura/gravação.
-- Não altera nenhuma tabela, função ou dado existente. Reverter: FIN_EXPORT_1_reverter.sql.

create table if not exists app.v39_fin_account_code (
  account_id uuid primary key references app.financial_accounts(id),
  church_id uuid not null references app.churches(id),
  accounting_code text,
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid
);
alter table app.v39_fin_account_code enable row level security;
revoke all on app.v39_fin_account_code from public, anon, authenticated;

create or replace function app.v39_fin_account_code_set(p_church_id uuid, p_account uuid, p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_me uuid; v_code text := nullif(btrim(coalesce(p_code, '')), ''); v_old text;
begin
  perform private.v39_fin_need(p_church_id, 'financial.accounts.manage');
  v_me := private.v39_fin_me();
  if not exists (select 1 from app.financial_accounts a where a.id = p_account and a.church_id = p_church_id) then
    perform app.raise_domain_error('FIN_ACCOUNT_INVALID', 'Conta invalida'); end if;
  if length(v_code) > 30 then perform app.raise_domain_error('FIN_ACCOUNT_INVALID', 'Codigo com mais de 30 caracteres'); end if;
  select x.accounting_code into v_old from app.v39_fin_account_code x where x.account_id = p_account;
  insert into app.v39_fin_account_code (account_id, church_id, accounting_code, updated_at, updated_by_user_account_id)
  values (p_account, p_church_id, v_code, now(), v_me)
  on conflict (account_id) do update set accounting_code = excluded.accounting_code, updated_at = now(), updated_by_user_account_id = v_me;
  insert into app.financial_history (church_id, entity_type, entity_id, action, performed_by_user_account_id, occurred_at, metadata)
  values (p_church_id, 'account', p_account, 'updated', v_me, now(), jsonb_build_object('codigoContabilAntes', v_old, 'codigoContabil', v_code));
  return jsonb_build_object('ok', true);
end $f$;

-- composição do saldo ainda aberto de uma fatura, por compra (segue o "saldo anterior" até a origem)
create or replace function private.v39_fin_export_composicao(p_statement uuid, p_nivel int)
returns table (purchase_id uuid, valor numeric) language plpgsql stable security definer set search_path = '' as $f$
declare r record;
begin
  if p_nivel > 36 then return; end if;
  return query
    select p.id, p.amount - coalesce(x.pago, 0)
      from app.financial_card_purchases p
      left join app.financial_movements m on m.id = p.financial_movement_id
      left join lateral (select sum(si.amount) pago from app.v39_fin_card_settlement_items si
        join app.financial_expense_payments ep on ep.id = si.payment_id and ep.status = 'posted'
       where si.purchase_id = p.id) x on true
     where p.card_statement_id = p_statement and m.status is distinct from 'reversed' and p.amount - coalesce(x.pago, 0) > 0;
  for r in
    select ro.from_statement_id as origem, ro.amount - coalesce(x.pago, 0) as resta
      from app.v39_fin_card_rollovers ro
      left join lateral (select sum(si.amount) pago from app.v39_fin_card_settlement_items si
        join app.financial_expense_payments ep on ep.id = si.payment_id and ep.status = 'posted'
       where si.rollover_id = ro.id) x on true
     where ro.to_statement_id = p_statement and ro.status = 'posted' and ro.amount - coalesce(x.pago, 0) > 0
  loop
    return query select c.purchase_id, r.resta * c.valor / sum(c.valor) over ()
      from private.v39_fin_export_composicao(r.origem, p_nivel + 1) c;
  end loop;
end $f$;

-- um pagamento de fatura dividido pelas compras; a soma é sempre o valor do pagamento (compra nula = sem detalhamento)
create or replace function private.v39_fin_export_rateio(p_payment uuid, p_total numeric)
returns table (purchase_id uuid, valor numeric) language plpgsql stable security definer set search_path = '' as $f$
declare v_ids uuid[]; v_vals numeric[]; v_dif numeric; i int; v_maior int := 1;
begin
  select array_agg(t.pid order by t.pid), array_agg(round(t.v, 2) order by t.pid) into v_ids, v_vals
    from (
      select u.pid, sum(u.v) v from (
        select si.purchase_id as pid, si.amount as v from app.v39_fin_card_settlement_items si
         where si.payment_id = p_payment and si.purchase_id is not null
        union all
        select c.purchase_id, si.amount * c.valor / sum(c.valor) over (partition by si.id)
          from app.v39_fin_card_settlement_items si
          join app.v39_fin_card_rollovers ro on ro.id = si.rollover_id
          cross join lateral private.v39_fin_export_composicao(ro.from_statement_id, 1) c
         where si.payment_id = p_payment
      ) u group by u.pid
    ) t;
  if v_ids is null then purchase_id := null; valor := p_total; return next; return; end if;
  select p_total - sum(x) into v_dif from unnest(v_vals) x;
  if v_dif <> 0 and abs(v_dif) <= 0.05 then
    for i in 2 .. cardinality(v_vals) loop if v_vals[i] > v_vals[v_maior] then v_maior := i; end if; end loop;
    v_vals[v_maior] := v_vals[v_maior] + v_dif; v_dif := 0;
  end if;
  for i in 1 .. cardinality(v_ids) loop purchase_id := v_ids[i]; valor := v_vals[i]; return next; end loop;
  if v_dif <> 0 then purchase_id := null; valor := v_dif; return next; end if;
end $f$;

create or replace function private.v39_fin_export_contabil__raw(p_church_id uuid, p_de date, p_ate date)
returns jsonb language plpgsql stable security definer set search_path = '' as $f$
declare v_ok text[] := array['posted','reconciled','reversed']; v_ent uuid := private.v39_fin_target_entity();
  v_doc jsonb; v_linhas jsonb; v_contas jsonb; v_plano jsonb;
begin
  if p_de is null or p_ate is null or p_de > p_ate or p_ate - p_de > 366 then
    perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Informe um periodo de ate um ano'); end if;
  if v_ent is null then v_doc := private.v39_fin_church_doc(p_church_id) || jsonb_build_object('tipo', 'Igreja');
  else select jsonb_build_object('nome', e.legal_name, 'cnpj', coalesce(e.cnpj, ''), 'tipo', 'Instituto') into v_doc
         from app.v39_fin_entities e where e.id = v_ent and e.church_id = p_church_id;
  end if;
  if v_doc is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Entidade de outra igreja'); end if;

  with mov as (
    select m.*, coalesce(o.id, m.id) as orig_id, coalesce(o.movement_type, m.movement_type) as orig_tipo,
           coalesce(o.source_entity_type, m.source_entity_type) as orig_fonte, (o.id is not null) as estorno
      from app.financial_movements m
      left join app.financial_movements o on o.id = m.reversal_of_movement_id
     where m.church_id = p_church_id and m.status = any (v_ok) and m.cash_effect <> 0
       and m.movement_date between p_de and p_ate and private.v39_fin_ent_ok(m.account_id)
  ), partes as (
    -- todo lançamento que não é pagamento de fatura: uma linha
    select mv.id, 0 as n, mv.amount * mv.cash_effect as valor,
           case when mv.orig_tipo in ('transfer_in', 'transfer_out', 'opening_balance') then null else mv.category_id end as categoria_id,
           ep.expense_id, null::uuid as compra_id, null::date as data_compra
      from mov mv
      left join app.financial_expense_payments ep on ep.financial_movement_id = mv.orig_id and ep.expense_id is not null
     where mv.orig_fonte is distinct from 'financial_card_statement_payment'
    union all
    -- pagamento de fatura: uma linha por compra, na conta contábil da compra
    select mv.id, row_number() over (partition by mv.id order by r.purchase_id), r.valor * mv.cash_effect,
           coalesce(pm.category_id, ex.category_id), p.expense_id, p.id, p.purchase_date
      from mov mv
      left join app.financial_expense_payments pg on pg.financial_movement_id = mv.orig_id
      cross join lateral private.v39_fin_export_rateio(pg.id, mv.amount) r
      left join app.financial_card_purchases p on p.id = r.purchase_id
      left join app.financial_movements pm on pm.id = p.financial_movement_id
      left join app.financial_expenses ex on ex.id = p.expense_id
     where mv.orig_fonte = 'financial_card_statement_payment'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', case when l.n = 0 then mv.id::text else mv.id::text || '/' || l.n end,
      'data', mv.movement_date,
      'tipo', case when mv.estorno then 'estorno' when mv.movement_type in ('transfer_in', 'transfer_out') then 'transferência'
                   when mv.movement_type = 'opening_balance' then 'saldo inicial' when l.valor >= 0 then 'entrada' else 'saída' end,
      'valor', l.valor,
      'codigo', case when l.categoria_id is null then '' else coalesce(private.v39_fin_cat_code(p_church_id, l.categoria_id), '') end,
      'categoriaId', l.categoria_id,
      'codigoConta', coalesce(ac.accounting_code, ''), 'contaId', a.id, 'conta', a.name,
      -- entradas não levam a descrição livre: ela pode trazer o nome do doador
      'historico', case
          when l.compra_id is not null then coalesce(ex.description, 'Compra no cartão') || ' (cartão, compra de ' || to_char(l.data_compra, 'DD/MM/YYYY') || ')'
          when mv.orig_fonte = 'financial_card_statement_payment' then 'Fatura de cartão sem detalhamento'
          when mv.orig_tipo = 'income' then 'Receita' || coalesce(' - ' || c.name, '')
          when mv.orig_tipo in ('transfer_in', 'transfer_out') then 'Transferência entre contas'
          when mv.orig_tipo = 'opening_balance' then 'Saldo inicial'
          else coalesce(ex.description, mv.description, c.name, '') end,
      'favorecido', case when l.valor < 0 or mv.orig_tipo = 'expense' then coalesce(py.legal_name, '') else '' end,
      'forma', coalesce(f.name, ''),
      'comprovante', (mv.evidence_file_id is not null or mv.metadata ? 'v39_evid' or ex.evidence_file_id is not null),
      'conciliado', mv.status = 'reconciled',
      'estornoDe', mv.reversal_of_movement_id
    ) order by mv.movement_date, mv.created_at, mv.id, l.n), '[]'::jsonb)
    into v_linhas
    from partes l
    join mov mv on mv.id = l.id
    join app.financial_accounts a on a.id = mv.account_id
    left join app.v39_fin_account_code ac on ac.account_id = a.id
    left join app.financial_categories c on c.id = l.categoria_id
    left join app.financial_expenses ex on ex.id = l.expense_id
    left join app.financial_payees py on py.id = ex.payee_id
    left join app.financial_payment_methods f on f.id = mv.payment_method_id;

  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'nome', a.name, 'tipo', a.account_type, 'codigo', coalesce(ac.accounting_code, ''),
      'saldoAnterior', s.antes, 'saldoFinal', s.fim) order by a.name), '[]'::jsonb)
    into v_contas
    from app.financial_accounts a
    left join app.v39_fin_account_code ac on ac.account_id = a.id
    cross join lateral (select coalesce(sum(m.amount * m.cash_effect) filter (where m.movement_date < p_de), 0) antes,
                               coalesce(sum(m.amount * m.cash_effect), 0) fim
                          from app.financial_movements m where m.account_id = a.id and m.status = any (v_ok) and m.movement_date <= p_ate) s
   where a.church_id = p_church_id and private.v39_fin_ent_ok(a.id);

  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'codigo', coalesce(private.v39_fin_cat_code(p_church_id, t.id), ''), 'nome', c.name,
      'caminho', t.caminho, 'natureza', t.natureza, 'grupo', t.grupo) order by t.natureza desc, t.ordem), '[]'::jsonb)
    into v_plano
    from private.v39_fin_cat_arvore(p_church_id) t join app.financial_categories c on c.id = t.id
   where c.is_active or exists (select 1 from jsonb_array_elements(v_linhas) j where j ->> 'categoriaId' = t.id::text);

  return jsonb_build_object('entidade', v_doc, 'periodo', jsonb_build_object('de', p_de, 'ate', p_ate),
    'previa', not private.v39_fin_period_closed(p_church_id, p_ate),
    'linhas', v_linhas, 'contas', v_contas, 'plano', v_plano);
end $f$;

create or replace function app.v39_fin_export_contabil(p_church_id uuid, p_de date, p_ate date)
returns jsonb language plpgsql security definer set search_path = '' as $f$
begin
  perform private.v39_fin_need(p_church_id, 'financial.reports.view');
  return private.v39_lgpd_mascarar_ig(p_church_id, private.v39_fin_export_contabil__raw(p_church_id, p_de, p_ate));
end $f$;

revoke all on function private.v39_fin_export_composicao(uuid, int) from public, anon, authenticated;
revoke all on function private.v39_fin_export_rateio(uuid, numeric) from public, anon, authenticated;
revoke all on function private.v39_fin_export_contabil__raw(uuid, date, date) from public, anon, authenticated;
revoke all on function app.v39_fin_export_contabil(uuid, date, date) from public, anon;
revoke all on function app.v39_fin_account_code_set(uuid, uuid, text) from public, anon;
grant execute on function app.v39_fin_export_contabil(uuid, date, date) to authenticated;
grant execute on function app.v39_fin_account_code_set(uuid, uuid, text) to authenticated;
notify pgrst, 'reload schema';
$d$;
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', mst::text, true);
  me := private.v39_fin_me();
  if me is null then raise exception 'T0: usuario Master da Demo sem acesso'; end if;
  select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null limit 1;
  select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1;
  for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature = 'expense' and is_active loop
    begin perform private.v39_fin_check_category(c, r.id, 'expense');
      if cat is null then cat := r.id; else cat2 := r.id; exit; end if;
    exception when others then null; end;
  end loop;
  if conta is null or forma is null or cat is null or cat2 is null then raise exception 'T0: falta conta/forma/2 categorias na Demo'; end if;
  j0 := app.v39_fin_export_contabil(c, hoje, hoje);

  path := c::text || '/teste-export/a.pdf';
  insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
  ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
  card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','EXP teste','banco','Banco','final','9999','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
  e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','EXP compra A','categoriaId',cat,'valor',40,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','EXP compra B','categoriaId',cat2,'valor',60,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  update app.financial_expenses set status = 'approved', approved_amount = requested_amount, approved_at = now(), approved_by_user_account_id = me where id in (e1, e2);
  perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('cartaoId',card,'data',hoje,'valor',40,'chave',gen_random_uuid()::text));
  perform app.v39_fin_expense_pay(c, e2, jsonb_build_object('cartaoId',card,'data',hoje,'valor',60,'chave',gen_random_uuid()::text));
  select cp.card_statement_id into s1 from app.financial_card_purchases cp where cp.expense_id = e1;

  -- T1: compra no cartão não paga não entra
  j := app.v39_fin_export_contabil(c, hoje, hoje);
  if jsonb_array_length(j->'linhas') <> jsonb_array_length(j0->'linhas') then raise exception 'T1: compra sem pagamento entrou no caixa'; end if;

  -- T2: pagamento parcial de 70 = 40 (A) + 30 (B), cada um na sua conta contábil
  p1 := (app.v39_fin_card_statement_pay(c, s1, jsonb_build_object('data',hoje,'valor',70,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text,'justificativaNegativo','teste de exportacao')) ->> 'pagamentoId')::uuid;
  j := app.v39_fin_export_contabil(c, hoje, hoje);
  select -coalesce(sum((x->>'valor')::numeric) filter (where x->>'categoriaId' = cat::text and x->>'historico' like 'EXP compra A%'), 0),
         -coalesce(sum((x->>'valor')::numeric) filter (where x->>'categoriaId' = cat2::text and x->>'historico' like 'EXP compra B%'), 0)
    into a, b from jsonb_array_elements(j->'linhas') x;
  -- a ordem de quitacao e a do proprio Financeiro: a exportacao tem de bater com os itens gravados no pagamento
  select count(*) into n from app.financial_card_purchases cp
    join app.financial_expenses e on e.id = cp.expense_id
   where cp.expense_id in (e1, e2)
     and coalesce((select sum(si.amount) from app.v39_fin_card_settlement_items si where si.payment_id = p1 and si.purchase_id = cp.id), 0)
         <> case when cp.expense_id = e1 then a else b end;
  if n <> 0 or a + b <> 70 then raise exception 'T2: rateio A=% B=%', a, b; end if;

  -- T3: o saldo anterior pago na fatura seguinte volta para a compra B
  select to_statement_id into s2 from app.v39_fin_card_rollovers where payment_id = p1;
  perform app.v39_fin_card_statement_pay(c, s2, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text,'justificativaNegativo','teste de exportacao'));
  j := app.v39_fin_export_contabil(c, hoje, hoje);
  select -coalesce(sum((x->>'valor')::numeric) filter (where x->>'historico' like 'EXP compra A%'), 0),
         -coalesce(sum((x->>'valor')::numeric) filter (where x->>'historico' like 'EXP compra B%'), 0)
    into a, b from jsonb_array_elements(j->'linhas') x;
  if a <> 40 or b <> 60 then raise exception 'T3: compras somaram A=% B=% (esperado 40 e 60)', a, b; end if;

  -- T4: saldo anterior + linhas = saldo final, conta a conta
  select count(*) into n from jsonb_array_elements(j->'contas') k
   where (k->>'saldoAnterior')::numeric + coalesce((select sum((x->>'valor')::numeric) from jsonb_array_elements(j->'linhas') x where x->>'contaId' = k->>'id'), 0)
         <> (k->>'saldoFinal')::numeric;
  if n <> 0 then raise exception 'T4: % conta(s) sem fechar', n; end if;

  -- T5: ano inteiro fecha, identificadores não repetem e entrada não leva favorecido
  j := app.v39_fin_export_contabil(c, hoje - 366, hoje);
  select count(*) - count(distinct x->>'id'), count(*) filter (where x->>'tipo' = 'entrada' and x->>'favorecido' <> '') into n, a from jsonb_array_elements(j->'linhas') x;
  if n <> 0 or a <> 0 then raise exception 'T5: ids repetidos=% entradas com favorecido=%', n, a; end if;
  select count(*) into n from jsonb_array_elements(j->'contas') k
   where (k->>'saldoAnterior')::numeric + coalesce((select sum((x->>'valor')::numeric) from jsonb_array_elements(j->'linhas') x where x->>'contaId' = k->>'id'), 0)
         <> (k->>'saldoFinal')::numeric;
  if n <> 0 then raise exception 'T5: % conta(s) sem fechar no ano', n; end if;

  -- T6: código da conta financeira
  perform app.v39_fin_account_code_set(c, conta, ' 1.1.01 ');
  j := app.v39_fin_export_contabil(c, hoje, hoje);
  if not exists (select 1 from jsonb_array_elements(j->'contas') k where k->>'id' = conta::text and k->>'codigo' = '1.1.01') then raise exception 'T6: codigo nao gravou'; end if;

  -- T7: período inválido, quem não tem Financeiro e anônimo são recusados
  begin perform app.v39_fin_export_contabil(c, hoje, hoje - 1); raise exception 'T7: periodo invertido aceito';
  exception when others then if sqlerrm like 'T7%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u_fora, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_fora::text, true);
  begin perform app.v39_fin_export_contabil(c, hoje, hoje); raise exception 'T7: sem permissao exportou';
  exception when others then if sqlerrm like 'T7%' then raise; end if; end;
  begin perform app.v39_fin_account_code_set(c, conta, 'x'); raise exception 'T7: sem permissao gravou codigo';
  exception when others then if sqlerrm like 'T7%' then raise; end if; end;
  if has_function_privilege('anon', 'app.v39_fin_export_contabil(uuid,date,date)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_fin_export_contabil__raw(uuid,date,date)', 'execute')
     or has_table_privilege('authenticated', 'app.v39_fin_account_code', 'select') then raise exception 'T7: acesso aberto demais'; end if;

  raise exception 'TESTE FIN_EXPORT_1 CONCLUIDO (nada foi gravado): T1 a T7 ok';
end $t$;
