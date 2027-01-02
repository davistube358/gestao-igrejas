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
