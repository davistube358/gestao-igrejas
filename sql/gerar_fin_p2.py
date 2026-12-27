# Gera FIN_P2_{aplicar,reverter,teste_rollback}.sql (auditoria do Financeiro, pacote 2: F11, F14, F15, F16, F21).
# Uso: python sql/gerar_fin_p2.py
# Mesmo padrão do gerar_fin_crit1.py: trocas pontuais (âncora única) no corpo ATUAL de cada função.
# Se o corpo tiver mudado no banco, a âncora não é achada e nada é aplicado.
# Pré-requisito: FIN_CRIT_1 já aplicado.
import io, os

AQUI = os.path.dirname(os.path.abspath(__file__))
M = '/*FIN_P2*/'

HELPER = """create or replace function pg_temp.p2_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_P2: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;
"""

TROCAS = []  # (rotulo, funcao, antes, depois)

def troca(rot, fn, de, para):
    TROCAS.append((rot, fn, de, para))

def depois(rot, fn, ancora, extra):
    troca(rot, fn, ancora, ancora + extra)

# ───────── F11: compra no cartão não é "conta a pagar"; lista de despesas informa se o cartão foi quitado
REP = 'private.v39_fin_report__d5raw(uuid,integer,integer)'
depois('F11a', REP, 'coalesce(ap.balance_due, 0) > 0',
       f' {M} and not exists (select 1 from app.financial_card_purchases cp where cp.expense_id = ap.expense_id)')

# Quitado = nenhuma fatura das parcelas (nem as que receberam saldo delas) está sem pagar.
depois('F11b', 'private.v39_fin_expenses__d5raw(uuid,text)',
       "'noCartao', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id),", f"""
      {M} 'cartaoQuitado', exists (select 1 from app.financial_card_purchases cp where cp.expense_id = e.id)
        and not exists (with recursive fat(id) as (
              select cp.card_statement_id from app.financial_card_purchases cp where cp.expense_id = e.id
              union
              select r.to_statement_id from app.v39_fin_card_rollovers r join fat on fat.id = r.from_statement_id where r.status = 'posted')
            select 1 from fat join app.financial_card_statements s on s.id = fat.id where s.status <> 'paid'),""")

# ───────── F14: receitas e despesas pela natureza da categoria (estorno abate o que desfez)
OV = 'private.v39_fin_overview__d5raw(uuid,integer,integer)'
troca('F14a', OV, 'coalesce(sum(m.amount) filter (where m.result_effect = 1), 0)',
      f"{M} coalesce(sum(m.amount * m.result_effect) filter (where c.nature = 'income'), 0)")
troca('F14b', OV, 'coalesce(sum(m.amount) filter (where m.result_effect = -1), 0)',
      f"{M} coalesce(-sum(m.amount * m.result_effect) filter (where c.nature = 'expense'), 0)")
depois('F14c', OV, "'lancamentos', count(*))\n       from app.financial_movements m\n",
       f"       {M} left join app.financial_categories c on c.id = m.category_id\n")

for rot, nome, pre, sinal, nat in (('F14d', 'receitas', '', '>', 'income'), ('F14e', 'despesas', '-', '<', 'expense')):
    troca(rot, REP, f"'{nome}', coalesce((select {pre}sum(m.amount * m.result_effect) from app.financial_movements m where",
          f"'{nome}', coalesce((select {pre}sum(m.amount * m.result_effect) from app.financial_movements m {M} join app.financial_categories c on c.id = m.category_id where")
    troca(rot + '2', REP, f'and m.result_effect {sinal} 0', f"{M} and c.nature = '{nat}'")

GR = 'app.v39_fin_group_report(uuid,integer,integer)'
troca('F14f', GR, 'filter (where m.result_effect > 0 and', f"filter (where {M} c.nature = 'income' and")
troca('F14g', GR, 'filter (where m.result_effect < 0 and', f"filter (where {M} c.nature = 'expense' and")
depois('F14h', GR, 'left join app.financial_movements o on o.id = m.reversal_of_movement_id',
       f' {M} left join app.financial_categories c on c.id = m.category_id')

# fluxo de caixa: transferências, saldos iniciais e ajustes pelo tipo do lançamento ORIGINAL
ORIG = f'{M} coalesce((select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), m.movement_type)'
troca('F14i', REP, "and m.movement_type in ('transfer_in','transfer_out')", f"and {ORIG} in ('transfer_in','transfer_out')")
troca('F14j', REP, "'saldosIniciais', coalesce((select sum(m.amount) from",
      f"'saldosIniciais', coalesce((select {M} sum(m.amount * m.cash_effect) from")
troca('F14k', REP, "and m.movement_type = 'opening_balance'", f"and {ORIG} = 'opening_balance'")
troca('F14l', REP, "and m.movement_type = 'adjustment'", f"and {ORIG} = 'adjustment'")
troca('F14m', REP, "where ep.financial_movement_id = m.id and ep.payment_kind = 'card_statement_settlement')), 0),",
      f"where ep.financial_movement_id in (m.id, {M} m.reversal_of_movement_id) and ep.payment_kind = 'card_statement_settlement')), 0),")

# convênio: informa o tipo do lançamento estornado
CV = 'private.v39_fin_grant_report__d5raw(uuid,uuid,date,date)'
OT = f"{M} 'origTipo', (select o.movement_type from app.financial_movements o where o.id = m.reversal_of_movement_id), "
troca('F14n', CV, "'favorecido', coalesce(p.full_name, ''),", OT + "'favorecido', coalesce(p.full_name, ''),")
troca('F14o', CV, "'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, 'comprovante'",
      "'valor', m.amount * m.cash_effect, 'tipo', m.movement_type, " + OT + "'comprovante'")

# ───────── F15: o estorno nunca fica antes do lançamento original
troca('F15', 'app.reverse_financial_movement(uuid,uuid,text)', 'v_reversal_type,v_source.amount,current_date,',
      f'v_reversal_type,v_source.amount,{M} greatest(current_date, v_source.movement_date),')

# ───────── F16: repetir a mesma chave devolve o resultado anterior
FN = 'app.v39_fin_expense_save(uuid,uuid,jsonb)'
depois('F16a', FN, 'v_i int; v_sum numeric; v_min date; r record; v_pdt date; v_pv numeric;', f' {M} v_key text;')
troca('F16b', FN, "private.v39_fin_key(p, 'v39ex'),", f'{M} v_key,')
# a compra por NF (chave 'est-nf-') continua barrada pelo índice único: ela dá entrada no estoque antes
depois('F16c', FN, "perform private.v39_fin_need(p_church_id, 'financial.expenses.create');", f"""
  {M}
  if v_id is null then
    v_key := private.v39_fin_key(p, 'v39ex');
    if v_key not like 'v39ex:est-nf-%' then
      perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
      select id into v_id from app.financial_expenses where church_id = p_church_id and idempotency_key = v_key;
      if v_id is not null then return jsonb_build_object('id', v_id); end if;
    end if;
  end if;""")

depois('F16d', 'app.v39_fin_commitment_create(uuid,jsonb)',
       "perform private.v39_fin_need(p_church_id, 'financial.commitments.create');", f"""
  {M}
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':v39cm:' || (p->>'chave'), 0));
    select h.entity_id into v_id from app.financial_commitment_history h
     where h.church_id = p_church_id and h.entity_type = 'commitment' and h.action = 'v39_create' and h.metadata->>'chave' = p->>'chave' limit 1;
    if v_id is not null then return jsonb_build_object('id', v_id); end if;
  end if;""")

depois('F16e', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)',
       "if e.id is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Despesa nao encontrada'); end if;", f"""
  {M}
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
  end if;""")

depois('F16f', 'app.v39_fin_commitment_receive(uuid,jsonb)', 'perform private.v39_fin_need_treasury(p_church_id);', f"""
  {M}
  if nullif(btrim(p->>'chave'), '') is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_church_id::text || ':' || v_key, 0));
    select id into v_r from app.financial_commitment_receipts where church_id = p_church_id and commitment_id = v_c and idempotency_key = v_key;
    if v_r is not null then return jsonb_build_object('id', v_r, 'categoriaAplicada', true); end if;
  end if;""")

# ───────── F21: o mês de referência da fatura é o do VENCIMENTO
ST = 'private.v39_fin_statement_for(uuid,uuid,date,integer,uuid)'
# pelos dias cadastrados (igual à tela): cada ciclo cai num mês de vencimento diferente, mesmo em mês curto
troca('F21a', ST, 'if v_due < v_close then', f'if k.due_day < k.closing_day then {M}')
troca('F21b', ST, 'reference_year = extract(year from v_ref) and reference_month = extract(month from v_ref);',
      f'reference_year = extract(year from v_due) and reference_month = extract(month from v_due); {M}')
troca('F21c', ST, 'extract(year from v_ref)::int, extract(month from v_ref)::int, v_close',
      f'{M} extract(year from v_due)::int, extract(month from v_due)::int, v_close')

CP = 'app.v39_fin_card_statement_pay(uuid,uuid,jsonb)'
troca('F21d', CP, "v_ref := (make_date(s.reference_year, s.reference_month, 1) + interval '1 month')::date;",
      f'{M} v_ref := s.closing_on + 1;')
depois('F21e', CP, 'v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 0, v_me);', f"""
    {M} if v_next = s.id then v_next := private.v39_fin_statement_for(p_church_id, s.card_id, v_ref, 1, v_me); end if;""")

# importação: o mês sai do vencimento informado
depois('F21f', 'app.v39_fin_invoice_save(uuid,jsonb)', "perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Vencimento invalido'); end;",
       f'\n  {M} if v_due is not null then v_ano := extract(year from v_due)::int; v_mes := extract(month from v_due)::int; end if;')

# Migração dos dados (pode rodar mais de uma vez). Duas etapas para não bater no unique (cartão, ano, mês).
MIG = """do $mig$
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
"""

# Volta à regra antiga (mês do fechamento): faturas pelo closing_on; importadas pelos dias do cartão.
MIG_REV = """do $mig$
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
"""

def q(s):
    return '$x$' + s + '$x$'

def lista(inverso=False):
    for rot, fn, de, para in (reversed(TROCAS) if inverso else TROCAS):
        a, b = (para, de) if inverso else (de, para)
        yield rot, f"select pg_temp.p2_troca('{fn}',\n{q(a)},\n{q(b)})"

def chamadas(inverso=False):
    return '\n'.join(f'-- {rot}\n{s};' for rot, s in lista(inverso)) + '\n'

# O teste é UM único comando (bloco do) que termina sempre em raise: nada persiste, em qualquer cliente.
# As trocas entram uma vez só numa tabela temporária, aplicada para frente e (no fim) para trás.
def funcao_mig(nome, mig):
    return f"create function pg_temp.{nome}() returns void language plpgsql as $mig$" + mig.split('$mig$')[1] + "$mig$;\n"

casos = io.open(os.path.join(AQUI, 'FIN_P2_casos.sql.tpl'), encoding='utf-8').read()
TESTE = ('-- FIN-P2: aplica e testa na igreja Demo dentro de um só bloco; o raise final desfaz tudo. Gerado por gerar_fin_p2.py.\n'
         'do $wrap$\nbegin\n'
         'create temp table p2_t (i serial, fn text, a text, b text) on commit drop;\n'
         'insert into p2_t (fn, a, b) values\n'
         + ',\n'.join(f"('{fn}', {q(de)}, {q(para)})" for _, fn, de, para in TROCAS) + ';\n'
         'create temp table p2_defs on commit drop as\n'
         "  select distinct fn::regprocedure as fn, replace(pg_get_functiondef(fn::regprocedure), chr(13), '') as def from p2_t;\n"
         'execute $h$\n' + HELPER + funcao_mig('p2_mig', MIG) + funcao_mig('p2_mig_rev', MIG_REV) + '$h$;\n'
         'perform pg_temp.p2_troca(t.fn::regprocedure, t.a, t.b) from (select * from p2_t order by i) t;\n'
         'perform pg_temp.p2_mig();\n\n' + casos + 'end $wrap$;\n')

def grava(nome, txt):
    io.open(os.path.join(AQUI, nome), 'w', encoding='utf-8', newline='\n').write(txt)
    print(nome, len(txt))

grava('FIN_P2_aplicar.sql', '-- FIN-P2: F11, F14, F15, F16 e F21 da auditoria do Financeiro. Gerado por gerar_fin_p2.py.\n'
      '-- Publicar JUNTO com o front (mês da fatura = mês do vencimento).\nbegin;\n' + HELPER + '\n' + chamadas() + '\n-- F21: dados\n' + MIG + 'commit;\n')
grava('FIN_P2_reverter.sql', '-- FIN-P2: desfaz. Gerado por gerar_fin_p2.py.\nbegin;\n' + HELPER + '\n' + chamadas(True) + '\n-- F21: dados\n' + MIG_REV + 'commit;\n')
grava('FIN_P2_teste_rollback.sql', TESTE)
