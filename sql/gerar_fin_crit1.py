# Gera FIN_CRIT_1_{aplicar,reverter,teste_rollback}.sql (auditoria do Financeiro, F01 a F06).
# Uso: python sql/gerar_fin_crit1.py
# As correções são trocas pontuais no corpo atual de cada função (âncora única), para não redigitar
# funções grandes. Se o corpo tiver mudado no banco, a âncora não é achada e nada é aplicado.
import io, os

AQUI = os.path.dirname(os.path.abspath(__file__))
M = '/*FIN_CRIT_1*/'

HELPER = """create or replace function pg_temp.fc_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_CRIT_1: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;
"""

TROCAS = []  # (rotulo, funcao, antes, depois)

# F01: mudar o valor de despesa paga ou lançada no cartão só Tesouraria/Master com permissão de estorno
a = "if v_closed then perform private.v39_fin_need_treasury(p_church_id); end if;"
TROCAS.append(('F01', 'app.v39_fin_expense_correct(uuid,uuid,jsonb)', a, a + f"""
  {M}
  if v_change and (v_np > 0 or v_nc > 0) then
    perform private.v39_fin_need(p_church_id, 'financial.expenses.reverse');
    perform private.v39_fin_need_treasury(p_church_id);
  end if;"""))

# F02: o estorno do saldo inicial fica na mesma data do lançamento original
a = "perform app.reverse_financial_movement(mv.id, v_me, 'Alteracao do saldo inicial: ' || v_rs);"
TROCAS.append(('F02', 'app.v39_fin_opening_balance_change(uuid,jsonb)', a, a + f"""
    {M}
    update app.financial_movements set movement_date = mv.movement_date where reversal_of_movement_id = mv.id;"""))

# F03: cancelar despesa lançada no cartão desfaz as parcelas (Tesouraria; fatura sem pagamento)
FN = 'app.v39_fin_expense_cancel(uuid,uuid,text)'
a = "v_r text := private.v39_fin_reason(p_reason); v_tes boolean;"
TROCAS.append(('F03a', FN, a, a + f" {M} pr record; v_cards jsonb := '[]'::jsonb; v_rev uuid;"))
a = "if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then"
TROCAS.append(('F03b', FN, a, f"""{M}
  if exists (select 1 from app.financial_card_purchases where expense_id = p_id) then
    if not v_tes then perform app.raise_domain_error('PERMISSION_DENIED', 'Despesa lancada no cartao: somente a tesouraria cancela'); end if;
    perform private.v39_fin_need(p_church_id, 'financial.expenses.reverse');
    perform 1 from app.financial_card_statements s join app.financial_card_purchases cp on cp.card_statement_id = s.id
      where cp.expense_id = p_id for update of s;
    if exists (select 1 from app.financial_card_purchases cp join app.financial_card_statements s on s.id = cp.card_statement_id
                where cp.expense_id = p_id and s.status in ('paid', 'partially_paid')) then
      perform app.raise_domain_error('FIN_STATEMENT_PAID', 'A fatura desta compra ja foi paga: estorne o pagamento da fatura antes'); end if;
    for pr in select * from app.financial_card_purchases where expense_id = p_id order by installment_number loop
      v_rev := null;
      if pr.financial_movement_id is not null then
        v_rev := app.reverse_financial_movement(pr.financial_movement_id, v_me, 'Cancelamento da despesa: ' || v_r);
        -- o estorno nunca fica antes da compra (parcela futura)
        update app.financial_movements m set movement_date = greatest(m.movement_date, o.movement_date)
          from app.financial_movements o where m.id = v_rev and o.id = pr.financial_movement_id;
      end if;
      v_cards := v_cards || jsonb_build_object('parcela', pr.installment_number, 'valor', pr.amount, 'fatura', pr.card_statement_id,
                   'movimento', pr.financial_movement_id, 'estorno', v_rev);
      delete from app.financial_card_purchases where id = pr.id;
    end loop;
  end if;
  """ + a))
a = "'v39_cancel', e.status, 'cancelled', v_r, null);"
TROCAS.append(('F03c', FN, a, "'v39_cancel', e.status, 'cancelled', v_r, " + M + " case when v_cards = '[]'::jsonb then null else jsonb_build_object('comprasCartaoDesfeitas', v_cards) end);"))

# F04: compra nunca entra em fatura já paga ou cancelada
ABERTA = """create or replace function private.v39_fin_statement_open(p_church uuid, p_card uuid, p_date date, p_offset int, p_me uuid)
returns uuid language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $function$
declare v_id uuid; v_k int := 0; v_n int := -1;
begin
  -- a (p_offset + 1)-ésima fatura que ainda aceita compra, a partir do mês da data
  loop
    v_id := private.v39_fin_statement_for(p_church, p_card, p_date, v_k, p_me);
    if not exists (select 1 from app.financial_card_statements where id = v_id and status in ('paid', 'cancelled')) then v_n := v_n + 1; end if;
    if v_n = p_offset then return v_id; end if;
    v_k := v_k + 1;
    if v_k > 60 then perform app.raise_domain_error('FIN_NOT_FOUND', 'Sem fatura aberta para esta compra'); end if;
  end loop;
end $function$;
revoke all on function private.v39_fin_statement_open(uuid, uuid, date, int, uuid) from public, anon, authenticated;
"""
a = "v_st := private.v39_fin_statement_for(p_church_id, v_card, v_dt, v_i - 1, v_me);"
TROCAS.append(('F04', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)', a, f"v_st := {M} private.v39_fin_statement_open(p_church_id, v_card, v_dt, v_i - 1, v_me);"))

# F06: o Livro informa o tipo do lançamento estornado e se é pagamento de fatura
FN = 'private.v39_fin_overview__d5raw(uuid,integer,integer)'
a = "'manual', (m.transfer_id is null"
TROCAS.append(('F06a', FN, a, f"""{M} 'origTipo', o.movement_type,
         'fatura', coalesce(coalesce(o.source_entity_type, m.source_entity_type) = 'financial_card_statement_payment', false),
         """ + a))
a = "left join app.people p on p.id = m.person_id"
TROCAS.append(('F06b', FN, a, a + f"""
         {M} left join app.financial_movements o on o.id = m.reversal_of_movement_id"""))

# F05: a fila "A conferir" lê os valores onde eles são gravados
def pendentes(corpo):
    return f"""create or replace function app.v39_fin_source_pending(p_church_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
{corpo}
$function$;
"""

PEND_NOVA = pendentes(f"""{M}
declare v_ini date := private.v39_fin_start(p_church_id); v_out jsonb;
begin
  perform private.v39_fin_need(p_church_id, 'financial.sources.view');
  if v_ini is null then return jsonb_build_object('inicio', null, 'itens', '[]'::jsonb); end if;
  with gc as (
    -- valores do encontro gravados pela tela do GC
    select s.meeting_id as id, m.growth_group_id as gc, m.meeting_date as data, coalesce(s.tithe_amount, 0) as d, coalesce(s.offering_amount, 0) as o
      from app.growth_group_meeting_summaries s join app.growth_group_meetings m on m.id = s.meeting_id
     where s.church_id = p_church_id and m.church_id = p_church_id and m.status <> 'cancelled'
  ), todos as (
    select 'gc'::text as tipo, x.id, x.data, coalesce(g.name, 'GC') as titulo, x.d, x.o, 0::numeric as x
      from (select id, gc, data, d, o from gc
            union all
            select e.id, e.growth_group_id, e.encounter_date, coalesce(e.tithes, 0), coalesce(e.offerings, 0)
              from app.growth_group_encounters e
             where e.church_id = p_church_id
               and not exists (select 1 from gc where gc.gc = e.growth_group_id and gc.data = e.encounter_date and gc.d + gc.o > 0)) x
      left join app.growth_groups g on g.id = x.gc
    union all
    -- valores do culto ou evento gravados pela ficha
    select 'culto', s.record_id, coalesce((e.starts_at at time zone 'America/Sao_Paulo')::date, w.service_date::date),
           coalesce(e.name, w.title, 'Culto'), coalesce(s.tithe_amount, 0), coalesce(s.offering_amount, 0), coalesce(s.other_amount, 0)
      from app.church_event_summaries s
      left join app.church_events e on s.source = 'church_events' and e.id = s.record_id and e.church_id = p_church_id
      left join app.worship_services w on s.source = 'worship_services' and w.id = s.record_id and w.church_id = p_church_id
     where s.church_id = p_church_id and (e.id is not null or w.id is not null)
       and coalesce(e.status::text, w.status::text) <> 'cancelled'
  )
  select coalesce(jsonb_agg(jsonb_build_object('tipo', t.tipo, 'entidadeId', t.id, 'data', t.data, 'titulo', t.titulo,
           'dizimo', t.d, 'oferta', t.o, 'outras', t.x) order by t.data, t.titulo), '[]'::jsonb) into v_out
    from todos t
   where t.data between v_ini and current_date and t.d + t.o + t.x > 0
     and not exists (select 1 from app.financial_source_batches b where b.church_id = p_church_id
                      and b.source_entity_id = t.id and b.status in ('submitted', 'posted'));
  return jsonb_build_object('inicio', v_ini, 'itens', v_out);
end""")

PEND_ANTIGA = pendentes("""
declare v_ini date := private.v39_fin_start(p_church_id); v_out jsonb := '[]'::jsonb; v_j jsonb; r record;
begin
  perform private.v39_fin_need(p_church_id, 'financial.sources.view');
  if v_ini is null then return jsonb_build_object('inicio', null, 'itens', '[]'::jsonb); end if;
  -- GC (valores que o líder registra no encontro)
  select coalesce(jsonb_agg(jsonb_build_object('tipo', 'gc', 'entidadeId', e.id, 'data', e.encounter_date,
           'titulo', coalesce(g.name, 'GC'), 'dizimo', coalesce(e.tithes, 0), 'oferta', coalesce(e.offerings, 0), 'outras', 0)
           order by e.encounter_date), '[]'::jsonb) into v_out
    from app.growth_group_encounters e left join app.growth_groups g on g.id = e.growth_group_id
   where e.church_id = p_church_id and e.encounter_date >= v_ini and e.encounter_date <= current_date
     and (coalesce(e.tithes, 0) > 0 or coalesce(e.offerings, 0) > 0)
     and not exists (select 1 from app.financial_source_batches b where b.church_id = p_church_id
                      and b.source_entity_id = e.id and b.status in ('submitted','posted'));
  -- Cultos/eventos: lê os campos de valor que existirem na ficha (nomes variam entre versões)
  for r in select x.tbl from (values ('church_events'), ('worship_services')) x(tbl) where to_regclass('app.' || x.tbl) is not null loop
    for v_j in execute format('select to_jsonb(t) from app.%I t', r.tbl) loop
      continue when v_j->>'church_id' is distinct from p_church_id::text;
      continue when coalesce((v_j->>'deleted')::boolean, false) or coalesce(v_j->>'status', '') in ('cancelled','canceled','deleted');
      declare v_dt date; v_d numeric; v_o numeric; v_x numeric; v_id uuid := (v_j->>'id')::uuid;
      begin
        begin v_dt := coalesce(v_j->>'event_date', v_j->>'service_date', v_j->>'worship_date', v_j->>'held_on', v_j->>'scheduled_on', left(v_j->>'starts_at', 10), left(v_j->>'scheduled_at', 10))::date;
        exception when others then v_dt := null; end;
        continue when v_dt is null or v_dt < v_ini or v_dt > current_date;
        begin
          v_d := coalesce(nullif(v_j->>'tithes', '')::numeric, nullif(v_j->>'tithe_amount', '')::numeric, nullif(v_j->>'dizimo', '')::numeric, 0);
          v_o := coalesce(nullif(v_j->>'offerings', '')::numeric, nullif(v_j->>'offering_amount', '')::numeric, nullif(v_j->>'oferta', '')::numeric, 0);
          v_x := coalesce(nullif(v_j->>'other_income', '')::numeric, nullif(v_j->>'other_amount', '')::numeric, nullif(v_j->>'outras', '')::numeric, 0);
        exception when others then v_d := 0; v_o := 0; v_x := 0; end;
        continue when v_d + v_o + v_x <= 0;
        continue when exists (select 1 from app.financial_source_batches b where b.church_id = p_church_id
                               and b.source_entity_id = v_id and b.status in ('submitted','posted'));
        v_out := v_out || jsonb_build_array(jsonb_build_object('tipo', 'culto', 'entidadeId', v_id, 'data', v_dt,
                   'titulo', coalesce(v_j->>'title', v_j->>'name', v_j->>'theme', 'Culto'), 'dizimo', v_d, 'oferta', v_o, 'outras', v_x));
      end;
    end loop;
  end loop;
  return jsonb_build_object('inicio', v_ini, 'itens', v_out);
end""")

def q(s):
    return '$x$' + s + '$x$'

def chamadas(inverso=False):
    linhas = []
    for rot, fn, de, para in (reversed(TROCAS) if inverso else TROCAS):
        a, b = (para, de) if inverso else (de, para)
        linhas.append(f"-- {rot}\nselect pg_temp.fc_troca('{fn}',\n{q(a)},\n{q(b)});")
    return '\n'.join(linhas) + '\n'

APLICAR = HELPER + '\n' + ABERTA + '\n' + chamadas() + '\n-- F05\n' + PEND_NOVA
REVERTER = HELPER + '\n' + chamadas(True) + '\n-- F05\n' + PEND_ANTIGA + '\ndrop function if exists private.v39_fin_statement_open(uuid, uuid, date, int, uuid);\n'
TESTE = io.open(os.path.join(AQUI, 'FIN_CRIT_1_casos.sql.tpl'), encoding='utf-8').read()

def grava(nome, txt):
    io.open(os.path.join(AQUI, nome), 'w', encoding='utf-8', newline='\n').write(txt)
    print(nome, len(txt))

grava('FIN_CRIT_1_aplicar.sql', '-- FIN-CRIT-1: falhas criticas F01 a F06 da auditoria do Financeiro. Gerado por gerar_fin_crit1.py.\nbegin;\n' + APLICAR + 'commit;\n')
grava('FIN_CRIT_1_reverter.sql', '-- FIN-CRIT-1: desfaz. Gerado por gerar_fin_crit1.py.\nbegin;\n' + REVERTER + 'commit;\n')
grava('FIN_CRIT_1_teste_rollback.sql', '-- FIN-CRIT-1: aplica e testa na igreja Demo; o raise final desfaz tudo. Gerado por gerar_fin_crit1.py.\n' + APLICAR + '\n' + TESTE)
