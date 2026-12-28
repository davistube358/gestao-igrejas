# Gera FIN_P3_{aplicar,reverter,teste_rollback}.sql  (auditoria do Financeiro, pacote 3: F07-F10, F22, F26-F30)
# Uso: python sql/gerar_fin_p3.py
# Mesmo padrao do FIN_P2: trocas pontuais (ancora unica) no corpo ATUAL das funcoes.
# O aplicar guarda o corpo original em app.v39_fin_p3_backup; o reverter restaura a partir dele.
import io, os

AQUI = os.path.dirname(os.path.abspath(__file__))
def ler(n): return io.open(os.path.join(AQUI, n), encoding='utf-8').read().replace('\r', '')
M = '/*FIN_P3*/'
def f(n, args): return f'app.v39_fin_{n}({args})'
CORRECT = f('expense_correct', 'uuid,uuid,jsonb')
STPAY = f('card_statement_pay', 'uuid,uuid,jsonb')
CPREV = f('card_payment_reverse', 'uuid,uuid,text')
DECIDE = f('expense_decide', 'uuid,uuid,text,numeric,text')
PAY = f('expense_pay', 'uuid,uuid,jsonb')
TRANSF = f('transfer', 'uuid,jsonb')
REPASSE = f('repasse', 'uuid,jsonb')
INCOME = f('post_income', 'uuid,jsonb')
UPDMOV = f('update_movement', 'uuid,uuid,jsonb')
INCCOR = f('income_correct', 'uuid,uuid,jsonb')
REVMOV = f('reverse_movement', 'uuid,uuid,text')
ITEMS = f('expense_items_set', 'uuid,uuid,jsonb')
SUBMIT = f('expense_submit', 'uuid,uuid')
RECON = 'app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric)'
FUNCS = [CORRECT, STPAY, CPREV, DECIDE, PAY, TRANSF, REPASSE, INCOME, UPDMOV, INCCOR, REVMOV, ITEMS, SUBMIT]

T = []  # (funcao, de, para)
def troca(fn, de, para): T.append((fn, de, para))
def antes(fn, ancora, novo): troca(fn, ancora, novo + ancora)

# ── F07: mudanca material volta para aprovacao
troca(CORRECT, "  v_removed jsonb := '[]'::jsonb;", "  " + M + " v_mat boolean := false; v_reap boolean := false;\n  v_removed jsonb := '[]'::jsonb;")
antes(CORRECT, "  if v_change then\n    -- compras no cartao: fatura ja paga nao pode ser desfeita aqui\n", """  /*FIN_P3*/
  v_mat := not v_change and (v_payee is distinct from e.payee_id or v_cat <> e.category_id
             or (e.evidence_file_id is not null and v_evnew is distinct from e.evidence_file_id));
  if not v_change and (v_np > 0 or v_nc > 0) then
    if e.payee_id is not null and v_payee is distinct from e.payee_id then
      perform app.raise_domain_error('FIN_PAYEE_PAID', 'Despesa ja paga ou no cartao: estorne antes de trocar o favorecido'); end if;
    v_mat := false;
  end if;
  if v_comp is distinct from e.competence_date and private.v39_fin_period_closed(p_church_id, v_comp) then
    perform app.raise_domain_error('PERIOD_CLOSED', 'A competencia informada cai em mes fechado'); end if;
  v_reap := v_change or v_mat;
""")
BLOCO = """     status = case when v_change then 'pending_approval' else status end,
     approved_amount = case when v_change then null else approved_amount end,
     approved_at = case when v_change then null else approved_at end,
     approved_by_user_account_id = case when v_change then null else approved_by_user_account_id end,
     paid_at = case when v_change then null else paid_at end,
     submitted_at = case when v_change then now() else submitted_at end,
     submitted_by_user_account_id = case when v_change then v_me else submitted_by_user_account_id end,
"""
troca(CORRECT, BLOCO, BLOCO.replace('when v_change', 'when v_reap'))
troca(CORRECT, "     case when v_change then 'pending_approval' else e.status end, v_reason,", "     case when v_reap then 'pending_approval' else e.status end, v_reason,")
troca(CORRECT, "'aprovacao', v_change,", "'aprovacao', v_reap,")

# ── F08: juros com categoria fixa, teto de 20% do saldo e aprovacao normal
antes(STPAY, "  -- pagamento parcial: o restante vai para a fatura do mes seguinte (precisa estar aberta)\n",
      "  " + M + " if v_juros > round(v_roll * 0.20, 2) then perform app.raise_domain_error('FIN_INTEREST_LIMIT', 'Juros acima de 20% do saldo transferido'); end if;\n")
CAT_MEIO = ("\n          where c.nature = 'expense' and (c.church_id is null or c.church_id = p_church_id)\n"
            "            and translate(lower(c.name), 'áàâãéêíóôõúç', 'aaaaeeiooouc') = 'juros e encargos do cartao'\n"
            "          order by c.church_id nulls last limit 1)")
troca(STPAY, "      v_cat := coalesce(private.v39_fin_uuid(p, 'categoriaJurosId'),\n        (select c.id from app.financial_categories c" + CAT_MEIO + ");",
      "      v_cat := " + M + " (select c.id from app.financial_categories c" + CAT_MEIO + ";")
JUROS_DE = """      update app.financial_expenses set status = 'approved', approved_amount = v_juros, approved_at = now(), approved_by_user_account_id = v_me,
             evidence_file_id = coalesce(evidence_file_id, v_link), updated_at = now(), updated_by_user_account_id = v_me where id = v_exp;
      insert into app.financial_card_purchases (id, card_statement_id, expense_id, purchase_date, amount, installment_number, installment_count, merchant_reference, created_at)
      values (gen_random_uuid(), ns.id, v_exp, v_dt, v_juros, 1, 1, 'Juros e encargos', now()) returning id into v_pur;
      perform app.post_financial_card_purchase(v_pur, v_me);
      update app.financial_movements m
         set movement_date = ns.due_on,
             metadata = coalesce(m.metadata, '{}'::jsonb) || jsonb_build_object('purchase_date', v_dt, 'statement_due_on', ns.due_on, 'interest_of_statement', s.id)
       where m.id = (select cp.financial_movement_id from app.financial_card_purchases cp where cp.id = v_pur);
      update app.v39_fin_card_rollovers set interest_expense_id = v_exp, interest_purchase_id = v_pur where id = v_rid;
"""
troca(STPAY, JUROS_DE, """      /*FIN_P3*/ update app.financial_expenses set status = 'pending_approval', submitted_at = now(), submitted_by_user_account_id = v_me,
             evidence_file_id = coalesce(evidence_file_id, v_link), updated_at = now(), updated_by_user_account_id = v_me where id = v_exp;
      insert into app.v39_fin_expense_card (expense_id, church_id, card_id, purchase_date, installments, created_by_user_account_id)
      values (v_exp, p_church_id, s.card_id, s.closing_on + 1, 1, v_me);
      update app.v39_fin_card_rollovers set interest_expense_id = v_exp where id = v_rid;
""")
antes(CPREV, "    update app.v39_fin_card_rollovers set status = 'reversed'", """    /*FIN_P3*/
    if r.interest_purchase_id is null and r.interest_expense_id is not null then
      if exists (select 1 from app.financial_card_purchases cp join app.financial_card_statements st on st.id = cp.card_statement_id
                  where cp.expense_id = r.interest_expense_id and st.status in ('paid', 'partially_paid')) then
        perform app.raise_domain_error('FIN_NEXT_STATEMENT_PAID', 'A fatura que recebeu os juros ja foi paga: estorne antes o pagamento dela'); end if;
      for pr in select * from app.financial_card_purchases where expense_id = r.interest_expense_id loop
        if pr.financial_movement_id is not null then
          perform app.reverse_financial_movement(pr.financial_movement_id, v_me, 'Estorno de juros: ' || v_reason); end if;
        delete from app.financial_card_purchases where id = pr.id;
      end loop;
      update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me,
             cancellation_reason = 'Estorno do pagamento parcial da fatura: ' || v_reason,
             updated_at = now(), updated_by_user_account_id = v_me where id = r.interest_expense_id;
    end if;
""")

# ── F09: quem alterou nao aprova; segunda aprovacao e pagador diferente (configuraveis, desligados)
troca(DECIDE, "e record;\n", "e record; " + M + " v_lim numeric; v_valor numeric;\n")
antes(DECIDE, "    perform app.approve_financial_expense(p_id, v_me, coalesce(round(p_amount, 2), e.requested_amount));\n", """    /*FIN_P3*/
    if exists (select 1 from app.financial_expense_history h where h.church_id = p_church_id and h.entity_id = p_id
                and h.action in ('v39_update', 'v39_correct', 'v39_correct_value') and h.performed_by_user_account_id = v_me) then
      perform app.raise_domain_error('FIN_EDITOR_APPROVAL', 'Quem alterou a despesa nao pode aprova-la'); end if;
    v_valor := coalesce(round(p_amount, 2), e.requested_amount);
    select second_approval_above into v_lim from app.v39_fin_config where church_id = p_church_id;
    if v_lim is not null and v_valor > v_lim then
      perform pg_advisory_xact_lock(hashtextextended('v39apr:' || p_id::text, 0));
      if exists (select 1 from app.v39_fin_approvals a where a.expense_id = p_id and a.voided_at is null and a.user_account_id = v_me) then
        perform app.raise_domain_error('FIN_SECOND_APPROVER', 'Voce ja fez a 1a aprovacao: a 2a precisa ser de outra pessoa'); end if;
      if not exists (select 1 from app.v39_fin_approvals a where a.expense_id = p_id and a.voided_at is null and a.amount = v_valor) then
        update app.v39_fin_approvals set voided_at = now() where expense_id = p_id and voided_at is null;
        insert into app.v39_fin_approvals (church_id, expense_id, user_account_id, amount) values (p_church_id, p_id, v_me, v_valor);
        perform private.v39_fin_exp_log(p_church_id, p_id, 'v39_first_approval', e.status, e.status, null, jsonb_build_object('valor', v_valor));
        return jsonb_build_object('ok', true, 'aguardandoSegunda', true);
      end if;
      insert into app.v39_fin_approvals (church_id, expense_id, user_account_id, amount) values (p_church_id, p_id, v_me, v_valor);
    end if;
""")
antes(PAY, "  perform private.v39_fin_check_date(p_church_id, v_dt);\n", """  /*FIN_P3*/
  if exists (select 1 from app.v39_fin_config cf where cf.church_id = p_church_id and cf.payer_not_approver)
     and (e.approved_by_user_account_id = v_me
          or exists (select 1 from app.v39_fin_approvals a where a.expense_id = p_id and a.voided_at is null and a.user_account_id = v_me)) then
    perform app.raise_domain_error('FIN_PAYER_IS_APPROVER', 'Quem aprovou nao pode pagar esta despesa'); end if;
""")

# ── F10: saldo negativo so com justificativa
NEG = "v_neg jsonb := '{}'::jsonb;"
troca(PAY, "v_par uuid; pr record;\n", "v_par uuid; pr record; " + M + " " + NEG + "\n")
troca(PAY, "  if v_pid is null then\n    insert into app.financial_expense_payments (id, church_id, expense_id,",
      "  if v_pid is null then\n    " + M + " v_neg := private.v39_fin_check_balance(p_church_id, private.v39_fin_uuid(p, 'contaId'), v_val, v_dt, p->>'justificativaNegativo');\n    insert into app.financial_expense_payments (id, church_id, expense_id,")
troca(PAY, "jsonb_build_object('v39_evid', v_evid)\n", "jsonb_build_object('v39_evid', v_evid) || v_neg\n")
troca(STPAY, "v_take numeric; v_roll numeric := 0;\n", "v_take numeric; v_roll numeric := 0; " + M + " " + NEG + "\n")
antes(STPAY, "  -- pagamento (mesma mecanica de antes)\n",
      "  " + M + " v_neg := private.v39_fin_check_balance(p_church_id, private.v39_fin_uuid(p, 'contaId'), v_val, v_dt, p->>'justificativaNegativo');\n")
troca(STPAY, "'interest_amount', v_juros)\n", "'interest_amount', v_juros) || v_neg\n")
troca(TRANSF, "v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId');\nbegin\n", "v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId'); " + M + " " + NEG + "\nbegin\n")
troca(TRANSF, "  if v_id is null then\n    insert into app.financial_transfers",
      "  if v_id is null then\n    " + M + " v_neg := private.v39_fin_check_balance(p_church_id, v_o, v_val, v_dt, p->>'justificativaNegativo');\n    insert into app.financial_transfers")
troca(TRANSF, "    perform app.post_financial_transfer(v_id, v_me);\n",
      "    perform app.post_financial_transfer(v_id, v_me);\n    " + M + " if v_neg <> '{}'::jsonb then update app.financial_movements set metadata = coalesce(metadata, '{}'::jsonb) || v_neg where transfer_id = v_id; end if;\n")
troca(REPASSE, "v_nd text; v_meta jsonb;\n", "v_nd text; v_meta jsonb; " + M + " " + NEG + "\n")
antes(REPASSE, "  v_id := gen_random_uuid();\n", "  " + M + " v_neg := private.v39_fin_check_balance(p_church_id, v_o, v_val, v_dt, p->>'justificativaNegativo');\n")
troca(REPASSE, "'contaDestino', v_d));\n", "'contaDestino', v_d)) || v_neg;\n")

# ── F29: comprovante informado precisa existir
EVID = "  " + M + " if v_evid is not null and not exists (select 1 from app.v39_fin_evidence where id = v_evid and church_id = p_church_id) then\n    perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;\n"
ANON = "  if not v_anon and v_pes is null then v_anon := true; end if;\n"
antes(INCOME, ANON, EVID)
antes(UPDMOV, ANON, EVID)
antes(INCCOR, "  v_reason := private.v39_fin_reason(p->>'motivo');\n", EVID.replace('v_evid is not null', "private.v39_fin_uuid(p, 'comprovanteId') is not null").replace('id = v_evid', "id = private.v39_fin_uuid(p, 'comprovanteId')"))
antes(TRANSF, "  if v_o = v_d then", EVID)

# ── F30: saldo inicial nao se estorna pelo estorno generico
antes(REVMOV, "  if m.transfer_id is not null\n",
      "  " + M + " if m.movement_type = 'opening_balance' then perform app.raise_domain_error('FIN_OPENING_USE_CHANGE', 'Saldo inicial se corrige pela opcao de alterar o saldo inicial'); end if;\n")

# ── F28: itens so em rascunho, e a soma precisa bater
troca(ITEMS, "if e.status in ('rejected', 'cancelled', 'reversed') then", M + " if e.status not in ('draft', 'correction_requested') then")
antes(ITEMS, "  return jsonb_build_object('ok', true, 'itens', v_n);", "  " + M + " perform private.v39_fin_check_items(p_expense_id);\n")
antes(SUBMIT, "perform app.submit_financial_expense(p_id, v_me);", M + " perform private.v39_fin_check_items(p_id);\n  ")

HELPER = """create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_P3: ancora encontrada % vez(es) em % :: %', n, p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
"""
def q(s): return "$x$" + s + "$x$"
def chamadas(verbo):
    return ''.join(f"{verbo} pg_temp.f_troca('{fn}',\n{q(de)},\n{q(para)});\n" for fn, de, para in T)

ESTRUTURA = ler('FIN_P3_estrutura.sql.tpl')
DESFAZER = ler('FIN_P3_desfazer.sql.tpl')
BACKUP = ("insert into app.v39_fin_p3_backup (fn, def)\nselect x, pg_get_functiondef(x::regprocedure) from unnest(array["
          + ', '.join(f"'{x}'" for x in FUNCS + [RECON]) + "]) x\non conflict (fn) do nothing;\n")
CAB = "-- Gerado por sql/gerar_fin_p3.py. Não editar à mão.\n"
APLICAR = CAB + "begin;\n" + ESTRUTURA.replace('--@BACKUP', BACKUP) + HELPER + chamadas('select') + f"drop function {RECON};\ncommit;\n"
REVERTER = CAB + "begin;\n" + DESFAZER + "commit;\n"
def dentro(sql): return "execute $h$\n" + sql + "$h$;\n"
TESTE = (CAB + "-- Um único comando que termina sempre em erro: nada é gravado.\ndo $wrap$\n" + ler('FIN_P3_casos.sql.tpl')
         .replace('--@APLICAR', dentro(ESTRUTURA.replace('--@BACKUP', BACKUP)) + dentro(HELPER) + chamadas('perform') + f"drop function {RECON};\n")
         .replace('--@REVERTER', dentro(DESFAZER)) + "end $wrap$;\n")
for nome, txt in (('FIN_P3_aplicar.sql', APLICAR), ('FIN_P3_reverter.sql', REVERTER), ('FIN_P3_teste_rollback.sql', TESTE)):
    io.open(os.path.join(AQUI, nome), 'w', encoding='utf-8', newline='\n').write(txt)
print('ok', len(T), 'trocas')
