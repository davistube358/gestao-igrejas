# Gera FIN_P4_{aplicar,reverter,teste_rollback}.sql  (auditoria do Financeiro, pacote 4A: F25, F31, F32, F33, F34)
# Uso: python sql/gerar_fin_p4.py
# Mesmo padrao do FIN_P3: trocas pontuais (ancora unica) no corpo ATUAL das funcoes; o original
# fica em app.v39_fin_p4_backup e o reverter restaura a partir dele.
import io, os

AQUI = os.path.dirname(os.path.abspath(__file__))
def ler(n): return io.open(os.path.join(AQUI, n), encoding='utf-8').read().replace('\r', '')
M = '/*FIN_P4*/'
CLOSED = 'private.v39_fin_period_closed(uuid,date)'
CLOSE = 'app.v39_fin_close_period(uuid,integer,integer,text)'
PAY = 'app.v39_fin_expense_pay(uuid,uuid,jsonb)'
CARDPOST = 'app.post_financial_card_purchase(uuid,uuid)'
STPAY = 'app.v39_fin_card_statement_pay(uuid,uuid,jsonb)'
SOURCE = 'app.v39_fin_source_post(uuid,jsonb)'
PENDING = 'app.v39_fin_source_pending(uuid)'
GUARD = 'private.v39_fin_guard_period()'
OPEN1 = 'app.v39_fin_opening_balance(uuid,jsonb)'
OPEN2 = 'app.v39_fin_opening_balance_change(uuid,jsonb)'
RECCLOSE = 'app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text)'
OVER = 'private.v39_fin_overview__d5raw(uuid,integer,integer)'
STOPEN = 'private.v39_fin_statement_open(uuid,uuid,date,integer,uuid)'
OUTRAS = ['app.v39_fin_reopen_period(uuid,integer,integer,text)', 'app.v39_fin_rules_get(uuid)', 'app.v39_fin_rules_save(uuid,jsonb)']
FUNCS = [CLOSED, CLOSE, PAY, CARDPOST, STPAY, SOURCE, PENDING, GUARD, OPEN1, OPEN2, RECCLOSE, OVER, STOPEN] + OUTRAS

T = []  # (funcao, de, para)
TODAS = []  # trocas que valem para todas as ocorrencias
def troca(fn, de, para): T.append((fn, de, para))

# ── F25: fechar o mes atual tambem pode; fechar de novo guarda o retrato anterior
troca(CLOSE, "if v_fim >= current_date then perform app.raise_domain_error('PERIOD_NOT_ENDED', 'O mes ainda nao terminou'); end if;",
      M + " if v_ini > current_date then perform app.raise_domain_error('PERIOD_NOT_ENDED', 'O mes ainda nao comecou'); end if;")
troca(CLOSE, "if private.v39_fin_period_closed(p_church_id, v_ini) then", "if " + M + " private.v39_fin_period_locked(p_church_id, v_ini) then")
troca(CLOSE, "         log = app.financial_periods.log || jsonb_build_object('acao', 'fechar', 'em', now(), 'por', v_me);",
      "         log = app.financial_periods.log || jsonb_build_object('acao', 'fechar', 'em', now(), 'por', v_me, " + M + " 'anterior', app.financial_periods.snapshot);")
# saldo inicial e cadastro de partida: so o fechamento feito na mao o trava
for lado in ('old', 'new'):
    troca(GUARD, f"if private.v39_fin_period_closed({lado}.church_id, {lado}.movement_date) then",
          f"if private.v39_fin_period_closed({lado}.church_id, {lado}.movement_date) " + M +
          f" and ({lado}.movement_type::text <> 'opening_balance' or private.v39_fin_period_locked({lado}.church_id, {lado}.movement_date)) then")
troca(OPEN1, "private.v39_fin_period_closed(p_church_id, v_ini)", M + " private.v39_fin_period_locked(p_church_id, v_ini)")
troca(OPEN2, "private.v39_fin_period_closed(p_church_id, ob.balance_date)", M + " private.v39_fin_period_locked(p_church_id, ob.balance_date)")
# conciliar o mes tambem respeita o fechamento (conciliar lancamento e vinculo de convenio ja usam a regra geral)
RS = "  v_s := private.v39_fin_recon_session(p_church_id, p_account, v_ini, v_me);"
troca(RECCLOSE, RS, "  " + M + " if private.v39_fin_period_closed(p_church_id, v_ini) then perform app.raise_domain_error('PERIOD_CLOSED', 'Mes fechado'); end if;\n" + RS)
# aviso de mes reaberto: fechar o mes encerra os lembretes
RET = "  return app.v39_fin_overview(p_church_id, p_year, p_month);"
troca(CLOSE, RET, """  /*FIN_P4*/ update app.notifications set status = 'read', read_at = now() where church_id = p_church_id and source_type = 'fin_periodo' and status = 'unread'
     and source_id = (select id from app.financial_periods where church_id = p_church_id and period_year = p_year and period_month = p_month);
""" + RET)
# a tela do Livro mostra o mes passado como fechado e diz quem pode reabrir
troca(OVER, "'status', coalesce((select status from app.financial_periods where church_id = p_church_id and period_year = p_year and period_month = p_month), 'open'),",
      M + """ 'status', case when private.v39_fin_period_closed(p_church_id, make_date(p_year, p_month, 1)) then 'closed' else 'open' end,
      'formal', private.v39_fin_period_locked(p_church_id, make_date(p_year, p_month, 1)),
      'reabertos', (select coalesce(jsonb_agg(jsonb_build_object('ano', period_year, 'mes', period_month, 'em', reopened_at) order by period_year, period_month), '[]'::jsonb)
                      from app.financial_periods where church_id = p_church_id and status = 'open' and reopened_at is not null),
      'podeReabrir', private.v39_fin_treasury(p_church_id) and (private.has_active_profile_in_church(p_church_id, array['master'])
                       or make_date(p_year, p_month, 1) >= (date_trunc('month', current_date) - interval '1 month')::date),""")
# ── F32: compra cuja fatura caiu em mes fechado vai para a proxima fatura aberta
troca(STOPEN, "status in ('paid', 'cancelled')) then v_n",
      M + "(status in ('paid', 'cancelled') or private.v39_fin_period_closed(p_church, due_on))) then v_n")

# ── F32: no cartao, a data da compra pode cair em mes fechado; quem manda e o vencimento da fatura
troca(PAY, "  perform private.v39_fin_check_date(p_church_id, v_dt);\n", """  /*FIN_P4*/
  if v_card is null then
    perform private.v39_fin_check_date(p_church_id, v_dt);
  else
    if v_dt is null then perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Informe a data'); end if;
    if private.v39_fin_start(p_church_id) is null then perform app.raise_domain_error('FIN_START_REQUIRED', 'Defina a data de inicio do Financeiro'); end if;
    if v_dt < private.v39_fin_start(p_church_id) then perform app.raise_domain_error('FIN_BEFORE_START', 'Data anterior ao inicio do Financeiro'); end if;
    if v_dt > current_date + 1 then perform app.raise_domain_error('FIN_FUTURE_DATE', 'Data no futuro'); end if;
  end if;
""")
# o movimento da parcela ja nasce no vencimento (a data da compra fica em financial_card_purchases)
troca(CARDPOST, "    v_purchase.purchase_date,\n", "    " + M + " v_statement.due_on,\n")

# ── F33: fatura so se paga com conta da mesma entidade do cartao
ACC = "  perform private.v39_fin_check_account(p_church_id, private.v39_fin_uuid(p, 'contaId'));\n"
troca(STPAY, ACC, ACC + """  /*FIN_P4*/ if (select a.entity_id from app.financial_accounts a where a.id = private.v39_fin_uuid(p, 'contaId'))
     is distinct from (select a.entity_id from app.financial_cards fc join app.financial_accounts a on a.id = fc.settlement_account_id where fc.id = s.card_id) then
    perform app.raise_domain_error('FIN_ENTITY_MISMATCH', 'O cartao e a conta pertencem a entidades diferentes (Igreja x Instituto)'); end if;
""")

# ── F34: confere com o culto/GC no banco; diferenca pede justificativa; comprovante se a igreja exigir. F31: um lancamento vivo por origem
DT = "  perform private.v39_fin_check_date(p_church_id, v_dt);\n"
troca(SOURCE, "it jsonb; v_val numeric;", M + " v_inf jsonb; v_obs text := btrim(coalesce(p->>'obs', '')); v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId'); v_link uuid; it jsonb; v_val numeric;")
troca(SOURCE, DT, DT + """  /*FIN_P4*/
  if exists (select 1 from app.financial_source_batches where church_id = p_church_id and source_entity_id = v_ent and status in ('submitted', 'posted')) then
    perform app.raise_domain_error('FIN_SOURCE_DONE', 'Este encontro/culto ja foi lancado no Livro'); end if;
  select x into v_inf from jsonb_array_elements(app.v39_fin_source_pending(p_church_id)->'itens') x
   where x->>'tipo' = v_tipo and x->>'entidadeId' = v_ent::text and (x->>'data')::date = v_dt limit 1;
  if v_inf is null then perform app.raise_domain_error('FIN_SOURCE_INVALID', 'Este encontro/culto nao tem valor a conferir nesta data'); end if;
  if length(v_obs) < 5 and exists (
       select 1 from unnest(array['dizimo', 'oferta', 'outras']) r
        where coalesce((v_inf->>r)::numeric, 0) <> coalesce((select sum(round((i->>'valor')::numeric, 2)) from jsonb_array_elements(coalesce(p->'itens', '[]'::jsonb)) i
                 where coalesce(i->>'rotulo', 'outras') = r and (i->>'valor')::numeric > 0), 0)) then
    perform app.raise_domain_error('FIN_SOURCE_DIFF', 'O valor contado difere do informado no culto/GC: explique em Observacao'); end if;
  if v_evid is null then
    if exists (select 1 from app.v39_fin_config where church_id = p_church_id and count_evidence_required) then
      perform app.raise_domain_error('FIN_EVIDENCE_REQUIRED', 'Anexe o comprovante da contagem'); end if;
  else
    v_link := private.v39_fin_evid_link(p_church_id, v_evid);
    if v_link is null then perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;
  end if;
""")
ENVIA = "  update app.financial_source_batches set status = 'submitted'"
troca(SOURCE, ENVIA, """  /*FIN_P4*/
  update app.financial_source_batch_items set evidence_file_id = v_link,
         metadata = metadata || jsonb_build_object('informado', (v_inf->>(metadata->>'rotulo'))::numeric)
                    || case when v_evid is null then '{}'::jsonb else jsonb_build_object('v39_evid', v_evid) end
   where batch_id = v_b;
""" + ENVIA)
troca(PENDING, "return jsonb_build_object('inicio', v_ini, 'itens', v_out);",
      M + " return jsonb_build_object('inicio', v_ini, 'itens', v_out, 'exigeComprovante', exists (select 1 from app.v39_fin_config where church_id = p_church_id and count_evidence_required));")

IDX = "financial_source_batches_source_unique_idx"
def indice(cond): return (f"drop index if exists app.{IDX};\ncreate unique index {IDX} on app.financial_source_batches "
                          f"(source_definition_id, source_entity_id) where {cond};\n")
BACKUP = ("insert into app.v39_fin_p4_backup (fn, def)\nselect x, pg_get_functiondef(x::regprocedure) from unnest(array["
          + ', '.join(f"'{x}'" for x in FUNCS) + "]) x\non conflict (fn) do nothing;\n")
ESTRUTURA = ler('FIN_P4_estrutura.sql.tpl').replace('--@BACKUP', BACKUP) + indice("status not in ('cancelled', 'reversed')")
# se ja existir origem relancada apos estorno, o indice antigo nao volta: o reverter falha inteiro (nada muda)
# a tabela de dizimistas e a coluna nova ficam (nada e apagado)
DESFAZER = ("do $r$ declare r record; begin\n  for r in select def from app.v39_fin_p4_backup loop execute r.def; end loop;\nend $r$;\n"
            "drop function if exists app.v39_fin_donor_list(uuid,uuid);\ndrop function if exists app.v39_fin_donor_add(uuid,uuid,uuid,numeric);\n"
            "drop function if exists app.v39_fin_donor_remove(uuid,uuid);\ndrop function if exists private.v39_fin_period_locked(uuid,date);\n"
            "drop function if exists private.v39_fin_reopen_remind(uuid);\n"
            + indice("status <> 'cancelled'"))

HELPER = """create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_P4: ancora encontrada % vez(es) em % :: %', n, p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
create or replace function pg_temp.f_troca_todas(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), '');
begin
  if strpos(d, p_de) = 0 then raise exception 'FIN_P4: ancora nao encontrada em % :: %', p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
"""
def q(s): return "$x$" + s + "$x$"
def chamadas(verbo):
    return ''.join(f"{verbo} pg_temp.f_troca('{fn}',\n{q(de)},\n{q(para)});\n" for fn, de, para in T) + ''.join(f"{verbo} pg_temp.f_troca_todas('{fn}',\n{q(de)},\n{q(para)});\n" for fn, de, para in TODAS)
def dentro(sql): return "execute $h$\n" + sql + "$h$;\n"

CAB = "-- Gerado por sql/gerar_fin_p4.py. Não editar à mão.\n"
# o lembrete diario (12:00 UTC = 9h de Brasilia) fica fora do teste
AGENDA = "select cron.schedule('v39-fin-reaberto', '0 12 * * *', 'select private.v39_fin_reopen_remind()');\n"
DESAGENDA = "select cron.unschedule(jobid) from cron.job where jobname = 'v39-fin-reaberto';\n"
APLICAR = CAB + "begin;\n" + ESTRUTURA + HELPER + chamadas('select') + AGENDA + "commit;\n"
REVERTER = CAB + "begin;\n" + DESAGENDA + DESFAZER + "commit;\n"
TESTE = (CAB + "-- Um único comando que termina sempre em erro: nada é gravado.\ndo $wrap$\n" + ler('FIN_P4_casos.sql.tpl')
         .replace('--@APLICAR', dentro(ESTRUTURA) + dentro(HELPER) + chamadas('perform'))
         .replace('--@REVERTER', dentro(DESFAZER)) + "end $wrap$;\n")
for nome, txt in (('FIN_P4_aplicar.sql', APLICAR), ('FIN_P4_reverter.sql', REVERTER), ('FIN_P4_teste_rollback.sql', TESTE)):
    io.open(os.path.join(AQUI, nome), 'w', encoding='utf-8', newline='\n').write(txt)
print('ok', len(T), 'trocas')
