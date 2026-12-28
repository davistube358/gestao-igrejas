# Gera FIN_FATURA_1_{aplicar,reverter,teste_rollback}.sql
# Uso: python sql/gerar_fin_fatura1.py
# 1) o valor gravado na fatura é recalculado antes de registrar o pagamento (senão, depois de um estorno,
#    uma compra nova faz o pagamento total falhar com "Pagamento excede o valor da fatura");
# 2) estorno que deixa a fatura sem pagamento devolve a situação "aberta" (hoje fica "fechada" e
#    bloqueia o pagamento parcial da fatura anterior);
# 3) reabre faturas já presas em "fechada" sem nenhum pagamento (o reverter não desfaz este passo).
# Mesmo padrão do gerar_fin_p2.py: trocas pontuais (âncora única) no corpo ATUAL das funções.
import io, os

AQUI = os.path.dirname(os.path.abspath(__file__))
M = '/*FIN_FATURA_1*/'
PAY = 'app.v39_fin_card_statement_pay(uuid,uuid,jsonb)'
REV = 'app.v39_fin_card_payment_reverse(uuid,uuid,text)'

A1 = "  if s.status = 'open' then\n    update app.financial_card_statements set status = 'closed'"
N1 = ("  " + M + " update app.financial_card_statements set statement_amount =\n"
      "    (select purchase_amount from app.financial_card_statement_integrity where card_statement_id = s.id)\n"
      "   where id = s.id;\n")
A2 = "  update app.financial_card_statements set statement_amount = v_net where id = pay.card_statement_id;\n"
N2 = ("  " + M + " update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now(), updated_by_user_account_id = v_me\n"
      "   where x.id = pay.card_statement_id and x.status = 'closed'\n"
      "     and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');\n")
TROCAS = [(PAY, A1, N1 + A1), (REV, A2, A2 + N2)]

DADOS = """update app.financial_card_statements x set status = 'open', closed_at = null, updated_at = now()
 where x.status = 'closed'
   and not exists (select 1 from app.financial_expense_payments y where y.card_statement_id = x.id and y.status = 'posted');
"""

HELPER = """create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_FATURA_1: ancora encontrada % vez(es) em %', n, p_fn; end if;
  execute replace(d, p_de, p_para);
end $f$;
"""

def chamadas(inverso=False):
    out = ''
    for fn, de, para in TROCAS:
        a, b = (para, de) if inverso else (de, para)
        out += f"select pg_temp.f_troca('{fn}',\n$x${a}$x$,\n$x${b}$x$);\n"
    return out

def troca_plpgsql(inverso=False):
    return chamadas(inverso).replace('select pg_temp.f_troca', 'perform pg_temp.f_troca')

CAB = "-- Gerado por sql/gerar_fin_fatura1.py. Não editar à mão.\n"
APLICAR = CAB + "begin;\n" + HELPER + chamadas() + "-- reabre as faturas presas em 'fechada' sem pagamento\n" + DADOS + "commit;\n"
REVERTER = CAB + "begin;\n" + HELPER + chamadas(True) + "commit;\n"

casos = io.open(os.path.join(AQUI, 'FIN_FATURA_1_casos.sql.tpl'), encoding='utf-8').read()
TESTE = (CAB + "-- Um único comando que termina sempre em erro: nada é gravado.\n"
         "do $wrap$\n" + casos
         .replace('--@HELPER', "execute $h$\n" + HELPER + "$h$;")
         .replace('--@APLICAR', troca_plpgsql() + DADOS)
         .replace('--@REVERTER', troca_plpgsql(True))
         + "end $wrap$;\n")

for nome, txt in (('FIN_FATURA_1_aplicar.sql', APLICAR), ('FIN_FATURA_1_reverter.sql', REVERTER), ('FIN_FATURA_1_teste_rollback.sql', TESTE)):
    io.open(os.path.join(AQUI, nome), 'w', encoding='utf-8', newline='\n').write(txt)
print('ok')
