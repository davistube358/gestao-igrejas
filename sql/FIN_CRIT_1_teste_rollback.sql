-- FIN-CRIT-1: aplica e testa na igreja Demo; o raise final desfaz tudo. Gerado por gerar_fin_crit1.py.
create or replace function pg_temp.fc_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); a text := replace(p_de, chr(13), ''); b text := replace(p_para, chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'FIN_CRIT_1: ancora encontrada % vez(es) em %: %', n, p_fn, left(a, 80); end if;
  execute replace(d, a, b);
end $f$;

create or replace function private.v39_fin_statement_open(p_church uuid, p_card uuid, p_date date, p_offset int, p_me uuid)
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

-- F01
select pg_temp.fc_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$if v_closed then perform private.v39_fin_need_treasury(p_church_id); end if;$x$,
$x$if v_closed then perform private.v39_fin_need_treasury(p_church_id); end if;
  /*FIN_CRIT_1*/
  if v_change and (v_np > 0 or v_nc > 0) then
    perform private.v39_fin_need(p_church_id, 'financial.expenses.reverse');
    perform private.v39_fin_need_treasury(p_church_id);
  end if;$x$);
-- F02
select pg_temp.fc_troca('app.v39_fin_opening_balance_change(uuid,jsonb)',
$x$perform app.reverse_financial_movement(mv.id, v_me, 'Alteracao do saldo inicial: ' || v_rs);$x$,
$x$perform app.reverse_financial_movement(mv.id, v_me, 'Alteracao do saldo inicial: ' || v_rs);
    /*FIN_CRIT_1*/
    update app.financial_movements set movement_date = mv.movement_date where reversal_of_movement_id = mv.id;$x$);
-- F03a
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$v_r text := private.v39_fin_reason(p_reason); v_tes boolean;$x$,
$x$v_r text := private.v39_fin_reason(p_reason); v_tes boolean; /*FIN_CRIT_1*/ pr record; v_cards jsonb := '[]'::jsonb; v_rev uuid;$x$);
-- F03b
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then$x$,
$x$/*FIN_CRIT_1*/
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
  if exists (select 1 from app.financial_expense_payments where expense_id = p_id and status = 'posted') then$x$);
-- F03c
select pg_temp.fc_troca('app.v39_fin_expense_cancel(uuid,uuid,text)',
$x$'v39_cancel', e.status, 'cancelled', v_r, null);$x$,
$x$'v39_cancel', e.status, 'cancelled', v_r, /*FIN_CRIT_1*/ case when v_cards = '[]'::jsonb then null else jsonb_build_object('comprasCartaoDesfeitas', v_cards) end);$x$);
-- F04
select pg_temp.fc_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$v_st := private.v39_fin_statement_for(p_church_id, v_card, v_dt, v_i - 1, v_me);$x$,
$x$v_st := /*FIN_CRIT_1*/ private.v39_fin_statement_open(p_church_id, v_card, v_dt, v_i - 1, v_me);$x$);
-- F06a
select pg_temp.fc_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$'manual', (m.transfer_id is null$x$,
$x$/*FIN_CRIT_1*/ 'origTipo', o.movement_type,
         'fatura', coalesce(coalesce(o.source_entity_type, m.source_entity_type) = 'financial_card_statement_payment', false),
         'manual', (m.transfer_id is null$x$);
-- F06b
select pg_temp.fc_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$left join app.people p on p.id = m.person_id$x$,
$x$left join app.people p on p.id = m.person_id
         /*FIN_CRIT_1*/ left join app.financial_movements o on o.id = m.reversal_of_movement_id$x$);

-- F05
create or replace function app.v39_fin_source_pending(p_church_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
/*FIN_CRIT_1*/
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
end
$function$;

-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
create or replace function pg_temp.fc_as(p_auth uuid) returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', p_auth::text, true);
end $f$;

do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  me uuid; r record;
  conta uuid; forma uuid; cat_d uuid; cat_r uuid; ev uuid; path text; hoje date := current_date;
  a numeric; b numeric; v_new numeric; v_old numeric;
  culto uuid := gen_random_uuid(); gc uuid; enc uuid := gen_random_uuid(); j jsonb; n int;
  card uuid; e1 uuid; e2 uuid; e3 uuid; s1 uuid; s2 uuid; mov uuid; erro text; ok text := '';
begin
  perform pg_temp.fc_as(mst);
  me := private.v39_fin_me();
  if me is null then raise exception 'T0: usuario Master da Demo sem acesso'; end if;
  select id into conta from app.financial_accounts where church_id = c and status = 'active' limit 1;
  select id into forma from app.financial_payment_methods
   where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1;
  for r in select id, nature::text as nat from app.financial_categories where church_id = c or church_id is null loop
    if (r.nat = 'expense' and cat_d is null) or (r.nat = 'income' and cat_r is null) then
      begin
        perform private.v39_fin_check_category(c, r.id, r.nat);
        if r.nat = 'expense' then cat_d := r.id; else cat_r := r.id; end if;
      exception when others then null; end;
    end if;
  end loop;
  if conta is null or forma is null or cat_d is null or cat_r is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;

  path := c::text || '/fincrit1-teste.pdf';
  insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
  set local role authenticated;
  ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;

  -- F02: alterar o saldo inicial não duplica o saldo entre a data inicial e hoje
  reset role;
  if not exists (select 1 from app.financial_opening_balances where account_id = conta and status = 'confirmed') then
    set local role authenticated;
    perform app.v39_fin_opening_balance(c, jsonb_build_object('contaId', conta, 'valor', 1000, 'comprovanteId', ev));
    reset role;
  end if;
  select amount, balance_date into v_old, hoje from app.financial_opening_balances where account_id = conta and status = 'confirmed' order by created_at desc limit 1;
  select coalesce(sum(amount * cash_effect), 0) into a from app.financial_movements
   where account_id = conta and status in ('posted','reconciled','reversed') and movement_date <= hoje;
  v_new := v_old + 200;
  set local role authenticated;
  perform app.v39_fin_opening_balance_change(c, jsonb_build_object('contaId', conta, 'valor', v_new, 'motivo', 'teste fin crit'));
  reset role;
  select coalesce(sum(amount * cash_effect), 0) into b from app.financial_movements
   where account_id = conta and status in ('posted','reconciled','reversed') and movement_date <= hoje;
  if b - a <> 200 then raise exception 'F02 falhou: saldo na data inicial mudou % (esperado 200)', b - a; end if;
  ok := ok || 'F02 ';
  hoje := current_date;

  -- F05: valores do culto e do GC chegam à fila "A conferir"
  insert into app.church_events (id, church_id, name, event_type, starts_at, status, created_at, updated_at)
  select culto, c, 'Culto teste FIN_CRIT', event_type, now() - interval '2 hours', status, now(), now()
    from app.church_events where status <> 'cancelled' limit 1;
  if not found then raise exception 'F05: sem evento modelo'; end if;
  select id into gc from app.growth_groups where church_id = c limit 1;
  insert into app.growth_group_meetings (id, church_id, growth_group_id, meeting_date, status, completed_at, meeting_kind, created_at, updated_at)
  select enc, c, gc, hoje, 'completed', now(), meeting_kind, now(), now() from app.growth_group_meetings where status <> 'cancelled' limit 1;
  if not found then raise exception 'F05: sem encontro modelo'; end if;
  set local role authenticated;
  perform app.v39_save_event_summary(c, 'church_events', culto, '{"dizimo":"300","oferta":"50"}'::jsonb);
  perform app.v39_save_gc_meeting_summary(enc, '{"dizimo":"70","oferta":"30"}'::jsonb);
  j := app.v39_fin_source_pending(c);
  if not exists (select 1 from jsonb_array_elements(j->'itens') x where x->>'entidadeId' = culto::text and (x->>'dizimo')::numeric = 300) then
    raise exception 'F05 falhou: culto fora da fila: %', left(j::text, 300); end if;
  if not exists (select 1 from jsonb_array_elements(j->'itens') x where x->>'entidadeId' = enc::text and (x->>'oferta')::numeric = 30) then
    raise exception 'F05 falhou: GC fora da fila: %', left(j::text, 300); end if;
  perform app.v39_fin_source_post(c, jsonb_build_object('tipo','culto','entidadeId',culto,'data',hoje,'contaId',conta,'formaId',forma,'titulo','Culto teste',
      'itens', jsonb_build_array(jsonb_build_object('rotulo','dizimo','valor',300))));
  perform app.v39_fin_source_post(c, jsonb_build_object('tipo','gc','entidadeId',enc,'data',hoje,'contaId',conta,'formaId',forma,'titulo','GC teste',
      'itens', jsonb_build_array(jsonb_build_object('rotulo','oferta','valor',30))));
  j := app.v39_fin_source_pending(c);
  if exists (select 1 from jsonb_array_elements(j->'itens') x where x->>'entidadeId' in (culto::text, enc::text)) then
    raise exception 'F05 falhou: item lancado continua na fila'; end if;
  ok := ok || 'F05 ';

  -- F04 + F03: cartão
  card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','Cartao teste','banco','Banco','final','1234',
            'fechamento', 28, 'vencimento', 28, 'contaId', conta)) ->> 'id')::uuid;
  e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','Compra 1','categoriaId',cat_d,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','Compra 2','categoriaId',cat_d,'valor',200,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  reset role;
  update app.financial_expenses set status = 'approved', approved_amount = requested_amount, approved_at = now(), approved_by_user_account_id = me where id in (e1, e2);
  set local role authenticated;
  perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('cartaoId',card,'data',hoje,'valor',100,'chave',gen_random_uuid()::text));
  reset role;
  select card_statement_id into s1 from app.financial_card_purchases where expense_id = e1;
  set local role authenticated;
  perform app.v39_fin_card_statement_pay(c, s1, jsonb_build_object('data',hoje,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  perform app.v39_fin_expense_pay(c, e2, jsonb_build_object('cartaoId',card,'data',hoje,'valor',200,'parcelas',2,'chave',gen_random_uuid()::text));
  reset role;
  select count(distinct p.card_statement_id), count(*) filter (where s.status in ('paid','cancelled'))
    into n, a from app.financial_card_purchases p join app.financial_card_statements s on s.id = p.card_statement_id where p.expense_id = e2;
  if n <> 2 or a <> 0 then raise exception 'F04 falhou: parcelas em % fatura(s), % paga(s)', n, a; end if;
  ok := ok || 'F04 ';

  set local role authenticated;
  begin
    perform app.v39_fin_expense_cancel(c, e1, 'teste cancelar fatura paga');
    erro := null;
  exception when others then erro := sqlerrm; end;
  if erro is null or erro !~* 'statement_paid|fatura' then raise exception 'F03 falhou: fatura paga aceitou cancelamento (%)', erro; end if;
  perform app.v39_fin_expense_cancel(c, e2, 'teste cancelar no cartao');
  reset role;
  select count(*) into n from app.financial_card_purchases where expense_id = e2;
  select coalesce(sum(amount * result_effect), 0) into a from app.financial_movements where id in (
    select id from app.financial_movements where source_record_id = e2
    union select r2.id from app.financial_movements r2 join app.financial_movements o on o.id = r2.reversal_of_movement_id where o.source_record_id = e2);
  if n <> 0 or a <> 0 or (select status::text from app.financial_expenses where id = e2) <> 'cancelled' then
    raise exception 'F03 falhou: compras %, efeito no resultado %', n, a; end if;
  if exists (select 1 from app.financial_movements r2 join app.financial_movements o on o.id = r2.reversal_of_movement_id
              where o.source_record_id = e2 and r2.movement_date < o.movement_date) then raise exception 'F03 falhou: estorno antes da parcela'; end if;
  ok := ok || 'F03 ';

  -- F06: o Livro informa o tipo do lançamento estornado
  set local role authenticated;
  perform app.v39_fin_post_income(c, jsonb_build_object('descricao','Oferta por transferencia bancaria','categoriaId',cat_r,'valor',40,'data',hoje,
            'contaId',conta,'formaId',forma,'anonimo',true,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  reset role;
  select id into mov from app.financial_movements where church_id = c and description = 'Oferta por transferencia bancaria' order by created_at desc limit 1;
  set local role authenticated;
  perform app.v39_fin_reverse_movement(c, mov, 'teste estorno');
  j := app.v39_fin_overview(c, extract(year from hoje)::int, extract(month from hoje)::int);
  if not exists (select 1 from jsonb_array_elements(j->'livro') x where x->>'tipo' = 'reversal' and x->>'origTipo' = 'income' and x->>'fatura' = 'false'
                   and x->>'descricao' like '%transferencia%') then raise exception 'F06 falhou: estorno sem origTipo'; end if;
  if not exists (select 1 from jsonb_array_elements(j->'livro') x where x->>'fatura' = 'true') then raise exception 'F06 falhou: pagamento de fatura nao marcado'; end if;
  ok := ok || 'F06 ';
  reset role;

  -- F01: quem solicitou (sem ser Tesouraria) não desfaz pagamento mudando o valor.
  -- A Demo não tem esse usuário: a função "é Tesouraria?" é trocada por "não" só dentro deste teste.
  perform pg_temp.fc_as(mst);
  set local role authenticated;
  e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','Despesa paga','categoriaId',cat_d,'valor',90,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
  reset role;
  update app.financial_expenses set status = 'approved', approved_amount = 90, approved_at = now(), approved_by_user_account_id = me where id = e3;
  set local role authenticated;
  perform app.v39_fin_expense_pay(c, e3, jsonb_build_object('data',hoje,'valor',90,'contaId',conta,'formaId',forma,'comprovanteId',ev,'chave',gen_random_uuid()::text));
  reset role;
  select pg_get_functiondef('private.v39_fin_treasury(uuid)'::regprocedure) into path;
  create or replace function private.v39_fin_treasury(p_church_id uuid) returns boolean language sql stable security definer set search_path to 'pg_catalog' as 'select false';
  set local role authenticated;
  begin
    perform app.v39_fin_expense_correct(c, e3, jsonb_build_object('valor', 89, 'motivo', 'teste mudar valor'));
    erro := null;
  exception when others then erro := sqlerrm; end;
  if erro is null or erro !~* 'treasury|tesouraria' then raise exception 'F01 falhou: solicitante estornou o pagamento (%)', erro; end if;
  perform app.v39_fin_expense_correct(c, e3, jsonb_build_object('descricao', 'Despesa paga (texto)', 'motivo', 'teste mudar texto'));
  reset role;
  execute path;
  set local role authenticated;
  ok := ok || 'F01-bloqueio ';
  perform app.v39_fin_expense_correct(c, e3, jsonb_build_object('valor', 89, 'motivo', 'tesouraria corrige'));
  reset role;
  if exists (select 1 from app.financial_expense_payments where expense_id = e3 and status = 'posted')
     or (select status::text from app.financial_expenses where id = e3) <> 'pending_approval' then
    raise exception 'F01 falhou: correcao pela Tesouraria deixou de funcionar'; end if;
  ok := ok || 'F01-tesouraria ';

  raise exception 'TESTE FIN_CRIT_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
