-- Gerado por sql/gerar_fin_p3.py. Não editar à mão.
-- Um único comando que termina sempre em erro: nada é gravado.
do $wrap$
-- ───────── TESTE (igreja Demo; tudo é desfeito pelo raise do final) ─────────
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  ap2 uuid := '19333104-cb1f-4aa1-aa1b-4138067e7d5a';
  me uuid; r record; conta uuid; conta2 uuid; forma uuid; cat uuid; cat2 uuid; ev uuid; path text; hoje date := current_date;
  card uuid; forn uuid; forn2 uuid; e1 uuid; e2 uuid; e3 uuid; s1 uuid; pid uuid; j jsonb; res text := ''; msg text; det text; n int; mov uuid; fora uuid; saldo numeric;
  d_antes text; d_depois text;
begin
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true),
        set_config('request.jwt.claim.sub', mst::text, true);
select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_antes from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname = 'app' and p.proname like 'v39\_fin\_%';

execute $h$
-- ───────── tabelas e colunas ─────────
create table if not exists app.v39_fin_p3_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
insert into app.v39_fin_p3_backup (fn, def)
select x, pg_get_functiondef(x::regprocedure) from unnest(array['app.v39_fin_expense_correct(uuid,uuid,jsonb)', 'app.v39_fin_card_statement_pay(uuid,uuid,jsonb)', 'app.v39_fin_card_payment_reverse(uuid,uuid,text)', 'app.v39_fin_expense_decide(uuid,uuid,text,numeric,text)', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'app.v39_fin_transfer(uuid,jsonb)', 'app.v39_fin_repasse(uuid,jsonb)', 'app.v39_fin_post_income(uuid,jsonb)', 'app.v39_fin_update_movement(uuid,uuid,jsonb)', 'app.v39_fin_income_correct(uuid,uuid,jsonb)', 'app.v39_fin_reverse_movement(uuid,uuid,text)', 'app.v39_fin_expense_items_set(uuid,uuid,jsonb)', 'app.v39_fin_expense_submit(uuid,uuid)', 'app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric)']) x
on conflict (fn) do nothing;

alter table app.v39_fin_config add column if not exists second_approval_above numeric(14,2) check (second_approval_above is null or second_approval_above >= 0);
alter table app.v39_fin_config add column if not exists payer_not_approver boolean not null default false;
create table if not exists app.v39_fin_approvals (id uuid primary key default gen_random_uuid(), church_id uuid not null, expense_id uuid not null,
  user_account_id uuid not null, amount numeric(14,2) not null, created_at timestamptz not null default now(), voided_at timestamptz);
create index if not exists v39_fin_approvals_exp on app.v39_fin_approvals (expense_id) where voided_at is null;
create table if not exists app.v39_fin_deleted_rows (id bigint generated always as identity primary key, table_name text not null, row_id uuid,
  church_id uuid, data jsonb not null, deleted_at timestamptz not null default now(), deleted_by uuid);
alter table app.v39_fin_p3_backup enable row level security;
alter table app.v39_fin_approvals enable row level security;
alter table app.v39_fin_deleted_rows enable row level security;
revoke all on app.v39_fin_p3_backup, app.v39_fin_approvals, app.v39_fin_deleted_rows from public, anon, authenticated;

-- ───────── apoio ─────────
create or replace function private.v39_fin_check_balance(p_church uuid, p_account uuid, p_value numeric, p_date date, p_just text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_saldo numeric;
begin
  if exists (select 1 from app.financial_settings s where s.church_id = p_church and s.is_active and s.allow_negative_account_balance) then
    return '{}'::jsonb; end if;
  perform pg_advisory_xact_lock(hashtextextended('v39saldo:' || p_account::text, 0));
  select coalesce(sum(amount * cash_effect), 0) into v_saldo from app.financial_movements
   where church_id = p_church and account_id = p_account and status in ('posted', 'reconciled', 'reversed')
     and movement_date <= greatest(current_date, p_date);
  if v_saldo - p_value >= 0 then return '{}'::jsonb; end if;
  if length(btrim(coalesce(p_just, ''))) < 5 then
    perform app.raise_domain_error('FIN_NEGATIVE_BALANCE', 'Saldo insuficiente na conta (saldo ' || to_char(v_saldo, 'FM999999999990.00') || '). Informe a justificativa para continuar'); end if;
  return jsonb_build_object('saldo_negativo', left(btrim(p_just), 300));
end $f$;

create or replace function private.v39_fin_check_items(p_expense uuid)
returns void language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_soma numeric; v_sem int; v_n int; v_val numeric;
begin
  select count(*), count(*) filter (where coalesce(unit_price, 0) = 0), coalesce(sum(round(quantity * unit_price, 2)), 0)
    into v_n, v_sem, v_soma from app.v39_fin_expense_items where expense_id = p_expense;
  if v_n = 0 or v_soma = 0 then return; end if;
  select requested_amount into v_val from app.financial_expenses where id = p_expense;
  if v_soma > v_val + 0.05 or (v_sem = 0 and v_soma < v_val - 0.05) then
    perform app.raise_domain_error('FIN_ITEMS_SUM', 'A soma dos itens (' || to_char(v_soma, 'FM999999999990.00') || ') nao bate com o valor da despesa'); end if;
end $f$;

-- F22: pessoa de lancamento e de compromisso precisa ser da igreja
create or replace function private.v39_fin_trg_person() returns trigger language plpgsql security definer set search_path = pg_catalog, app as $f$
begin
  if new.person_id is not null and (tg_op = 'INSERT' or new.person_id is distinct from old.person_id)
     and coalesce(to_jsonb(new)->>'movement_type', '') <> 'reversal'
     and not exists (select 1 from app.church_people cp where cp.church_id = new.church_id and cp.person_id = new.person_id) then
    perform app.raise_domain_error('FIN_PERSON_INVALID', 'Pessoa nao pertence a esta igreja'); end if;
  return new;
end $f$;
-- F26: lancamento conciliado precisa ser desconciliado antes do estorno (mes fechado: estorno entra em mes aberto, liberado)
create or replace function private.v39_fin_trg_reconciled() returns trigger language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if old.status::text = 'reconciled' and new.status::text = 'reversed' and not private.v39_fin_period_closed(old.church_id, old.movement_date) then
    perform app.raise_domain_error('FIN_RECONCILED', 'Lancamento conciliado: desfaca a conciliacao antes de estornar'); end if;
  return new;
end $f$;
-- F27: nada se perde nas exclusoes (copia antes de apagar)
create or replace function private.v39_fin_trg_archive() returns trigger language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare j jsonb := to_jsonb(old); v_church uuid;
begin
  v_church := nullif(j->>'church_id', '')::uuid;
  if v_church is null and j ? 'card_statement_id' then
    select church_id into v_church from app.financial_card_statements where id = (j->>'card_statement_id')::uuid; end if;
  insert into app.v39_fin_deleted_rows (table_name, row_id, church_id, data, deleted_by)
  values (tg_table_name, nullif(j->>'id', '')::uuid, v_church, j, private.v39_fin_me());
  return old;
end $f$;
-- F09: mudou a despesa, a 1a aprovacao deixa de valer
create or replace function private.v39_fin_trg_void_approval() returns trigger language plpgsql security definer set search_path = pg_catalog, app as $f$
begin
  if (new.requested_amount, new.payee_id, new.category_id, new.evidence_file_id) is distinct from (old.requested_amount, old.payee_id, old.category_id, old.evidence_file_id)
     or (new.status is distinct from old.status and new.status::text in ('draft', 'correction_requested', 'rejected', 'cancelled')) then
    update app.v39_fin_approvals set voided_at = now() where expense_id = new.id and voided_at is null; end if;
  return new;
end $f$;
revoke all on function private.v39_fin_check_balance(uuid,uuid,numeric,date,text), private.v39_fin_check_items(uuid),
  private.v39_fin_trg_person(), private.v39_fin_trg_reconciled(), private.v39_fin_trg_archive(), private.v39_fin_trg_void_approval() from public, anon, authenticated;

drop trigger if exists v39_fin_p3_person on app.financial_movements;
create trigger v39_fin_p3_person before insert or update on app.financial_movements for each row execute function private.v39_fin_trg_person();
drop trigger if exists v39_fin_p3_person on app.financial_commitments;
create trigger v39_fin_p3_person before insert or update on app.financial_commitments for each row execute function private.v39_fin_trg_person();
drop trigger if exists v39_fin_p3_reconciled on app.financial_movements;
create trigger v39_fin_p3_reconciled before update on app.financial_movements for each row execute function private.v39_fin_trg_reconciled();
drop trigger if exists v39_fin_p3_archive on app.financial_card_purchases;
create trigger v39_fin_p3_archive before delete on app.financial_card_purchases for each row execute function private.v39_fin_trg_archive();
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_items;
create trigger v39_fin_p3_archive before delete on app.v39_fin_expense_items for each row execute function private.v39_fin_trg_archive();
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_installments;
create trigger v39_fin_p3_archive before delete on app.v39_fin_expense_installments for each row execute function private.v39_fin_trg_archive();
drop trigger if exists v39_fin_p3_approval on app.financial_expenses;
create trigger v39_fin_p3_approval after update on app.financial_expenses for each row execute function private.v39_fin_trg_void_approval();

-- ───────── F26: fechamento da conciliacao exige diferenca zero ou justificativa ─────────
create or replace function app.v39_fin_recon_close(p_church_id uuid, p_account uuid, p_year integer, p_month integer, p_closing numeric, p_just text default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); v_s uuid; v_ini date := make_date(p_year, p_month, 1); v_saldo numeric; v_dif numeric;
begin
  perform private.v39_fin_need(p_church_id, 'financial.reconciliation.manage');
  perform private.v39_fin_need_treasury(p_church_id);
  v_s := private.v39_fin_recon_session(p_church_id, p_account, v_ini, v_me);
  select coalesce(sum(amount * cash_effect), 0) into v_saldo from app.financial_movements
   where church_id = p_church_id and account_id = p_account and status in ('posted', 'reconciled', 'reversed')
     and movement_date < (v_ini + interval '1 month')::date;
  v_dif := round(p_closing - v_saldo, 2);
  if v_dif <> 0 and length(btrim(coalesce(p_just, ''))) < 5 then
    perform app.raise_domain_error('FIN_RECON_DIFF', 'O saldo do extrato difere do sistema em ' || to_char(v_dif, 'FM999999999990.00') || '. Informe a justificativa para registrar'); end if;
  update app.financial_reconciliation_sessions set statement_closing_balance = p_closing, status = 'completed', completed_at = now(),
     completed_by_user_account_id = v_me, updated_at = now(), updated_by_user_account_id = v_me,
     notes = case when v_dif <> 0 then 'Diferenca ' || v_dif || ': ' || left(btrim(p_just), 300) else notes end where id = v_s;
  return jsonb_build_object('ok', true, 'diferenca', v_dif);
end $f$;

-- ───────── F09: regras da igreja (so Master) ─────────
create or replace function app.v39_fin_rules_get(p_church_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if private.v39_fin_me() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'So o Master ve as regras de aprovacao'); end if;
  return coalesce((select jsonb_build_object('segundaAcimaDe', second_approval_above, 'pagadorNaoAprova', payer_not_approver)
                     from app.v39_fin_config where church_id = p_church_id),
                  jsonb_build_object('segundaAcimaDe', null, 'pagadorNaoAprova', false));
end $f$;
create or replace function app.v39_fin_rules_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_fin_me(); v_lim numeric; v_pag boolean := coalesce((p->>'pagadorNaoAprova')::boolean, false);
begin
  if v_me is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'So o Master muda as regras de aprovacao'); end if;
  v_lim := round(nullif(btrim(coalesce(p->>'segundaAcimaDe', '')), '')::numeric, 2);
  if v_lim < 0 then perform app.raise_domain_error('FIN_AMOUNT_INVALID', 'Valor invalido'); end if;
  insert into app.v39_fin_config (church_id, second_approval_above, payer_not_approver, updated_at, updated_by_user_account_id)
  values (p_church_id, v_lim, v_pag, now(), v_me)
  on conflict (church_id) do update set second_approval_above = excluded.second_approval_above,
     payer_not_approver = excluded.payer_not_approver, updated_at = now(), updated_by_user_account_id = v_me;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'fin_rules_saved', 'app', 'v39_fin_config', p_church_id::text, 'data_change', 'financial', 'success', 'rpc',
          jsonb_build_object('segundaAcimaDe', v_lim, 'pagadorNaoAprova', v_pag));
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text), app.v39_fin_rules_get(uuid), app.v39_fin_rules_save(uuid,jsonb) from public, anon;
grant execute on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text), app.v39_fin_rules_get(uuid), app.v39_fin_rules_save(uuid,jsonb) to authenticated;

$h$;
execute $h$
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_P3: ancora encontrada % vez(es) em % :: %', n, p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
$h$;
perform pg_temp.f_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$  v_removed jsonb := '[]'::jsonb;$x$,
$x$  /*FIN_P3*/ v_mat boolean := false; v_reap boolean := false;
  v_removed jsonb := '[]'::jsonb;$x$);
perform pg_temp.f_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$  if v_change then
    -- compras no cartao: fatura ja paga nao pode ser desfeita aqui
$x$,
$x$  /*FIN_P3*/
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
  if v_change then
    -- compras no cartao: fatura ja paga nao pode ser desfeita aqui
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$     status = case when v_change then 'pending_approval' else status end,
     approved_amount = case when v_change then null else approved_amount end,
     approved_at = case when v_change then null else approved_at end,
     approved_by_user_account_id = case when v_change then null else approved_by_user_account_id end,
     paid_at = case when v_change then null else paid_at end,
     submitted_at = case when v_change then now() else submitted_at end,
     submitted_by_user_account_id = case when v_change then v_me else submitted_by_user_account_id end,
$x$,
$x$     status = case when v_reap then 'pending_approval' else status end,
     approved_amount = case when v_reap then null else approved_amount end,
     approved_at = case when v_reap then null else approved_at end,
     approved_by_user_account_id = case when v_reap then null else approved_by_user_account_id end,
     paid_at = case when v_reap then null else paid_at end,
     submitted_at = case when v_reap then now() else submitted_at end,
     submitted_by_user_account_id = case when v_reap then v_me else submitted_by_user_account_id end,
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$     case when v_change then 'pending_approval' else e.status end, v_reason,$x$,
$x$     case when v_reap then 'pending_approval' else e.status end, v_reason,$x$);
perform pg_temp.f_troca('app.v39_fin_expense_correct(uuid,uuid,jsonb)',
$x$'aprovacao', v_change,$x$,
$x$'aprovacao', v_reap,$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  -- pagamento parcial: o restante vai para a fatura do mes seguinte (precisa estar aberta)
$x$,
$x$  /*FIN_P3*/ if v_juros > round(v_roll * 0.20, 2) then perform app.raise_domain_error('FIN_INTEREST_LIMIT', 'Juros acima de 20% do saldo transferido'); end if;
  -- pagamento parcial: o restante vai para a fatura do mes seguinte (precisa estar aberta)
$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$      v_cat := coalesce(private.v39_fin_uuid(p, 'categoriaJurosId'),
        (select c.id from app.financial_categories c
          where c.nature = 'expense' and (c.church_id is null or c.church_id = p_church_id)
            and translate(lower(c.name), 'áàâãéêíóôõúç', 'aaaaeeiooouc') = 'juros e encargos do cartao'
          order by c.church_id nulls last limit 1));$x$,
$x$      v_cat := /*FIN_P3*/ (select c.id from app.financial_categories c
          where c.nature = 'expense' and (c.church_id is null or c.church_id = p_church_id)
            and translate(lower(c.name), 'áàâãéêíóôõúç', 'aaaaeeiooouc') = 'juros e encargos do cartao'
          order by c.church_id nulls last limit 1);$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$      update app.financial_expenses set status = 'approved', approved_amount = v_juros, approved_at = now(), approved_by_user_account_id = v_me,
             evidence_file_id = coalesce(evidence_file_id, v_link), updated_at = now(), updated_by_user_account_id = v_me where id = v_exp;
      insert into app.financial_card_purchases (id, card_statement_id, expense_id, purchase_date, amount, installment_number, installment_count, merchant_reference, created_at)
      values (gen_random_uuid(), ns.id, v_exp, v_dt, v_juros, 1, 1, 'Juros e encargos', now()) returning id into v_pur;
      perform app.post_financial_card_purchase(v_pur, v_me);
      update app.financial_movements m
         set movement_date = ns.due_on,
             metadata = coalesce(m.metadata, '{}'::jsonb) || jsonb_build_object('purchase_date', v_dt, 'statement_due_on', ns.due_on, 'interest_of_statement', s.id)
       where m.id = (select cp.financial_movement_id from app.financial_card_purchases cp where cp.id = v_pur);
      update app.v39_fin_card_rollovers set interest_expense_id = v_exp, interest_purchase_id = v_pur where id = v_rid;
$x$,
$x$      /*FIN_P3*/ update app.financial_expenses set status = 'pending_approval', submitted_at = now(), submitted_by_user_account_id = v_me,
             evidence_file_id = coalesce(evidence_file_id, v_link), updated_at = now(), updated_by_user_account_id = v_me where id = v_exp;
      insert into app.v39_fin_expense_card (expense_id, church_id, card_id, purchase_date, installments, created_by_user_account_id)
      values (v_exp, p_church_id, s.card_id, s.closing_on + 1, 1, v_me);
      update app.v39_fin_card_rollovers set interest_expense_id = v_exp where id = v_rid;
$x$);
perform pg_temp.f_troca('app.v39_fin_card_payment_reverse(uuid,uuid,text)',
$x$    update app.v39_fin_card_rollovers set status = 'reversed'$x$,
$x$    /*FIN_P3*/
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
    update app.v39_fin_card_rollovers set status = 'reversed'$x$);
perform pg_temp.f_troca('app.v39_fin_expense_decide(uuid,uuid,text,numeric,text)',
$x$e record;
$x$,
$x$e record; /*FIN_P3*/ v_lim numeric; v_valor numeric;
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_decide(uuid,uuid,text,numeric,text)',
$x$    perform app.approve_financial_expense(p_id, v_me, coalesce(round(p_amount, 2), e.requested_amount));
$x$,
$x$    /*FIN_P3*/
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
    perform app.approve_financial_expense(p_id, v_me, coalesce(round(p_amount, 2), e.requested_amount));
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$  perform private.v39_fin_check_date(p_church_id, v_dt);
$x$,
$x$  /*FIN_P3*/
  if exists (select 1 from app.v39_fin_config cf where cf.church_id = p_church_id and cf.payer_not_approver)
     and (e.approved_by_user_account_id = v_me
          or exists (select 1 from app.v39_fin_approvals a where a.expense_id = p_id and a.voided_at is null and a.user_account_id = v_me)) then
    perform app.raise_domain_error('FIN_PAYER_IS_APPROVER', 'Quem aprovou nao pode pagar esta despesa'); end if;
  perform private.v39_fin_check_date(p_church_id, v_dt);
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$v_par uuid; pr record;
$x$,
$x$v_par uuid; pr record; /*FIN_P3*/ v_neg jsonb := '{}'::jsonb;
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$  if v_pid is null then
    insert into app.financial_expense_payments (id, church_id, expense_id,$x$,
$x$  if v_pid is null then
    /*FIN_P3*/ v_neg := private.v39_fin_check_balance(p_church_id, private.v39_fin_uuid(p, 'contaId'), v_val, v_dt, p->>'justificativaNegativo');
    insert into app.financial_expense_payments (id, church_id, expense_id,$x$);
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$jsonb_build_object('v39_evid', v_evid)
$x$,
$x$jsonb_build_object('v39_evid', v_evid) || v_neg
$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$v_take numeric; v_roll numeric := 0;
$x$,
$x$v_take numeric; v_roll numeric := 0; /*FIN_P3*/ v_neg jsonb := '{}'::jsonb;
$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  -- pagamento (mesma mecanica de antes)
$x$,
$x$  /*FIN_P3*/ v_neg := private.v39_fin_check_balance(p_church_id, private.v39_fin_uuid(p, 'contaId'), v_val, v_dt, p->>'justificativaNegativo');
  -- pagamento (mesma mecanica de antes)
$x$);
perform pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$'interest_amount', v_juros)
$x$,
$x$'interest_amount', v_juros) || v_neg
$x$);
perform pg_temp.f_troca('app.v39_fin_transfer(uuid,jsonb)',
$x$v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId');
begin
$x$,
$x$v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId'); /*FIN_P3*/ v_neg jsonb := '{}'::jsonb;
begin
$x$);
perform pg_temp.f_troca('app.v39_fin_transfer(uuid,jsonb)',
$x$  if v_id is null then
    insert into app.financial_transfers$x$,
$x$  if v_id is null then
    /*FIN_P3*/ v_neg := private.v39_fin_check_balance(p_church_id, v_o, v_val, v_dt, p->>'justificativaNegativo');
    insert into app.financial_transfers$x$);
perform pg_temp.f_troca('app.v39_fin_transfer(uuid,jsonb)',
$x$    perform app.post_financial_transfer(v_id, v_me);
$x$,
$x$    perform app.post_financial_transfer(v_id, v_me);
    /*FIN_P3*/ if v_neg <> '{}'::jsonb then update app.financial_movements set metadata = coalesce(metadata, '{}'::jsonb) || v_neg where transfer_id = v_id; end if;
$x$);
perform pg_temp.f_troca('app.v39_fin_repasse(uuid,jsonb)',
$x$v_nd text; v_meta jsonb;
$x$,
$x$v_nd text; v_meta jsonb; /*FIN_P3*/ v_neg jsonb := '{}'::jsonb;
$x$);
perform pg_temp.f_troca('app.v39_fin_repasse(uuid,jsonb)',
$x$  v_id := gen_random_uuid();
$x$,
$x$  /*FIN_P3*/ v_neg := private.v39_fin_check_balance(p_church_id, v_o, v_val, v_dt, p->>'justificativaNegativo');
  v_id := gen_random_uuid();
$x$);
perform pg_temp.f_troca('app.v39_fin_repasse(uuid,jsonb)',
$x$'contaDestino', v_d));
$x$,
$x$'contaDestino', v_d)) || v_neg;
$x$);
perform pg_temp.f_troca('app.v39_fin_post_income(uuid,jsonb)',
$x$  if not v_anon and v_pes is null then v_anon := true; end if;
$x$,
$x$  /*FIN_P3*/ if v_evid is not null and not exists (select 1 from app.v39_fin_evidence where id = v_evid and church_id = p_church_id) then
    perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;
  if not v_anon and v_pes is null then v_anon := true; end if;
$x$);
perform pg_temp.f_troca('app.v39_fin_update_movement(uuid,uuid,jsonb)',
$x$  if not v_anon and v_pes is null then v_anon := true; end if;
$x$,
$x$  /*FIN_P3*/ if v_evid is not null and not exists (select 1 from app.v39_fin_evidence where id = v_evid and church_id = p_church_id) then
    perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;
  if not v_anon and v_pes is null then v_anon := true; end if;
$x$);
perform pg_temp.f_troca('app.v39_fin_income_correct(uuid,uuid,jsonb)',
$x$  v_reason := private.v39_fin_reason(p->>'motivo');
$x$,
$x$  /*FIN_P3*/ if private.v39_fin_uuid(p, 'comprovanteId') is not null and not exists (select 1 from app.v39_fin_evidence where id = private.v39_fin_uuid(p, 'comprovanteId') and church_id = p_church_id) then
    perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;
  v_reason := private.v39_fin_reason(p->>'motivo');
$x$);
perform pg_temp.f_troca('app.v39_fin_transfer(uuid,jsonb)',
$x$  if v_o = v_d then$x$,
$x$  /*FIN_P3*/ if v_evid is not null and not exists (select 1 from app.v39_fin_evidence where id = v_evid and church_id = p_church_id) then
    perform app.raise_domain_error('FIN_EVIDENCE_SETUP', 'Comprovante nao encontrado: anexe de novo'); end if;
  if v_o = v_d then$x$);
perform pg_temp.f_troca('app.v39_fin_reverse_movement(uuid,uuid,text)',
$x$  if m.transfer_id is not null
$x$,
$x$  /*FIN_P3*/ if m.movement_type = 'opening_balance' then perform app.raise_domain_error('FIN_OPENING_USE_CHANGE', 'Saldo inicial se corrige pela opcao de alterar o saldo inicial'); end if;
  if m.transfer_id is not null
$x$);
perform pg_temp.f_troca('app.v39_fin_expense_items_set(uuid,uuid,jsonb)',
$x$if e.status in ('rejected', 'cancelled', 'reversed') then$x$,
$x$/*FIN_P3*/ if e.status not in ('draft', 'correction_requested') then$x$);
perform pg_temp.f_troca('app.v39_fin_expense_items_set(uuid,uuid,jsonb)',
$x$  return jsonb_build_object('ok', true, 'itens', v_n);$x$,
$x$  /*FIN_P3*/ perform private.v39_fin_check_items(p_expense_id);
  return jsonb_build_object('ok', true, 'itens', v_n);$x$);
perform pg_temp.f_troca('app.v39_fin_expense_submit(uuid,uuid)',
$x$perform app.submit_financial_expense(p_id, v_me);$x$,
$x$/*FIN_P3*/ perform private.v39_fin_check_items(p_id);
  perform app.submit_financial_expense(p_id, v_me);$x$);
drop function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric);

execute $h$
create or replace function pg_temp.f_tenta(p_sql text) returns text language plpgsql as $f$
declare m text; d text; h text;
begin
  execute p_sql; return 'ok';
exception when others then
  get stacked diagnostics m = message_text, d = pg_exception_detail, h = pg_exception_hint;
  return m || ' ' || coalesce(d, '') || ' ' || coalesce(h, '');
end $f$;
$h$;

me := private.v39_fin_me();
if me is null then raise exception 'T0: Master da Demo sem acesso'; end if;
select id into conta from app.financial_accounts where church_id = c and status = 'active' and entity_id is null order by id limit 1;
perform app.v39_fin_save_account(c, null, jsonb_build_object('nome', 'P3 conta 2'));
select id into conta2 from app.financial_accounts where church_id = c and status = 'active' and entity_id is null and id <> conta order by id limit 1;
select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) = 'cash' limit 1;
if forma is null then select id into forma from app.financial_payment_methods where (church_id = c or church_id is null) and private.v39_fin_method_type(c, id) is not null limit 1; end if;
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'expense' loop
  begin perform private.v39_fin_check_category(c, r.id, 'expense'); if cat is null then cat := r.id; elsif cat2 is null then cat2 := r.id; exit; end if; exception when others then null; end;
end loop;
if conta is null or conta2 is null or forma is null or cat2 is null then raise exception 'T0: falta conta/forma/categoria na Demo'; end if;
path := c::text || '/finp3-teste.pdf';
insert into storage.objects (bucket_id, name) values ('fin-comprovantes', path);
ev := (app.v39_fin_evidence_register(c, path, 'teste.pdf', 'application/pdf', 100) ->> 'id')::uuid;
forn := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P3 fornecedor A')) ->> 'id')::uuid;
forn2 := (app.v39_fin_payee_save(c, null, jsonb_build_object('nome', 'P3 fornecedor B')) ->> 'id')::uuid;
e1 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 aprovada','categoriaId',cat,'valor',10,'vencimento',hoje,'fornecedorId',forn,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 10, approved_at = now(), approved_by_user_account_id = me where id = e1;

-- F07: trocar o favorecido de despesa aprovada volta para aprovacao
j := app.v39_fin_expense_correct(c, e1, jsonb_build_object('fornecedorId', forn2, 'motivo', 'teste p3 favorecido'));
select status::text into msg from app.financial_expenses where id = e1;
if not (j->>'aprovacao')::boolean or msg <> 'pending_approval' then raise exception 'F07a: % %', j, msg; end if;
-- F09: quem alterou nao aprova
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_decide(%L,%L,''approve'',null,null)', c, e1));
if msg not ilike '%alterou%' and msg not ilike '%EDITOR%' and msg not ilike '%solicitou%' then raise exception 'F09a: %', msg; end if;
res := res || 'F07 ok; F09 editor ok; ';

-- F10: saldo negativo exige justificativa
update app.financial_expenses set status = 'approved', approved_amount = 10, approved_at = now(), approved_by_user_account_id = me where id = e1;
select coalesce(sum(amount * cash_effect), 0) into saldo from app.financial_movements where account_id = conta and status in ('posted','reconciled','reversed') and movement_date <= hoje;
saldo := greatest(saldo, 0) + 100;
msg := pg_temp.f_tenta(format('select app.v39_fin_transfer(%L,%L::jsonb)', c, jsonb_build_object('origemId',conta,'destinoId',conta2,'data',hoje,'valor',saldo,'chave',gen_random_uuid()::text)));
if msg not ilike '%insuficiente%' then raise exception 'F10a: %', msg; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_transfer(%L,%L::jsonb)', c, jsonb_build_object('origemId',conta,'destinoId',conta2,'data',hoje,'valor',saldo,'justificativaNegativo','cheque especial combinado','chave',gen_random_uuid()::text)));
if msg <> 'ok' then raise exception 'F10b: %', msg; end if;
select count(*) into n from app.financial_movements where church_id = c and metadata->>'saldo_negativo' = 'cheque especial combinado';
if n < 1 then raise exception 'F10c: justificativa nao gravada'; end if;
res := res || 'F10 ok; ';

-- F09: quem aprovou nao paga (regra ligada) e segunda aprovacao
perform app.v39_fin_rules_save(c, jsonb_build_object('segundaAcimaDe', 50, 'pagadorNaoAprova', true));
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_pay(%L,%L,%L::jsonb)', c, e1, jsonb_build_object('data',hoje,'valor',10,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text)));
if msg not ilike '%aprovou%' then raise exception 'F09b: %', msg; end if;
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 alcada','categoriaId',cat,'valor',80,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
perform app.v39_fin_expense_submit(c, e2);
perform set_config('request.jwt.claims', json_build_object('sub', ap2, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', ap2::text, true);
j := app.v39_fin_expense_decide(c, e2, 'approve', null, null);
if not coalesce((j->>'aguardandoSegunda')::boolean, false) then raise exception 'F09c: %', j; end if;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_decide(%L,%L,''approve'',null,null)', c, e2));
if msg not ilike '%outra pessoa%' then raise exception 'F09d: %', msg; end if;
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'pending_approval' then raise exception 'F09e: %', msg; end if;
perform set_config('request.jwt.claims', json_build_object('sub', '762073ae-1722-487e-a45f-ff102758cbb5', 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', '762073ae-1722-487e-a45f-ff102758cbb5', true);
perform app.v39_fin_expense_decide(c, e2, 'approve', null, null);
perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'approved' then raise exception 'F09f: %', msg; end if;
res := res || 'F09 pagador e dupla aprovacao ok; ';
perform app.v39_fin_rules_save(c, jsonb_build_object('segundaAcimaDe', null, 'pagadorNaoAprova', false));

-- F07b: despesa paga nao troca favorecido; F26 conciliado nao estorna
perform app.v39_fin_expense_pay(c, e1, jsonb_build_object('data',hoje,'valor',10,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text));
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_correct(%L,%L,%L::jsonb)', c, e1, jsonb_build_object('fornecedorId', forn, 'motivo', 'teste p3 pago')));
if msg not ilike '%favorecido%' then raise exception 'F07b: %', msg; end if;
select financial_movement_id, id into mov, pid from app.financial_expense_payments where expense_id = e1 and status = 'posted';
perform app.v39_fin_reconcile(c, mov, true, hoje);
msg := pg_temp.f_tenta(format('select app.v39_fin_payment_reverse(%L,%L,''teste p3 conciliado'')', c, pid));
if msg not ilike '%concilia%' then raise exception 'F26a: %', msg; end if;
perform app.v39_fin_reconcile(c, mov, false, null);
perform app.v39_fin_payment_reverse(c, pid, 'teste p3 desconciliado');
msg := pg_temp.f_tenta(format('select app.v39_fin_recon_close(%L,%L,%s,%s,123456.78)', c, conta, extract(year from hoje)::int, extract(month from hoje)::int));
if msg not ilike '%difere%' then raise exception 'F26b: %', msg; end if;
j := app.v39_fin_recon_close(c, conta, extract(year from hoje)::int, extract(month from hoje)::int, 123456.78, 'extrato de teste p3');
if not (j->>'ok')::boolean then raise exception 'F26c: %', j; end if;
res := res || 'F26 ok; ';

-- F08: juros acima do teto recusado; dentro do teto fica aguardando aprovacao; estorno cancela
perform app.v39_fin_save_category(c, null, jsonb_build_object('nome', 'Juros e encargos do cartao', 'codigo', 'P3-JUROS', 'natureza', 'expense'));
card := (app.v39_fin_card_save(c, null, jsonb_build_object('nome','P3 cartao','banco','Banco','final','3333','fechamento',25,'vencimento',5,'contaId',conta)) ->> 'id')::uuid;
e3 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 cartao','categoriaId',cat,'valor',100,'vencimento',hoje,'comprovanteId',ev,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
update app.financial_expenses set status = 'approved', approved_amount = 100, approved_at = now(), approved_by_user_account_id = me where id = e3;
perform app.v39_fin_expense_pay(c, e3, jsonb_build_object('cartaoId',card,'data',hoje,'valor',100,'chave',gen_random_uuid()::text));
select card_statement_id into s1 from app.financial_card_purchases where expense_id = e3;
j := jsonb_build_object('data',hoje,'valor',40,'juros',30,'contaId',conta,'formaId',forma,'comprovanteId',ev,'justificativaNegativo','teste p3 saldo','chave',gen_random_uuid()::text);
msg := pg_temp.f_tenta(format('select app.v39_fin_card_statement_pay(%L,%L,%L::jsonb)', c, s1, j));
if msg not ilike '%20%' then raise exception 'F08a: %', msg; end if;
j := app.v39_fin_card_statement_pay(c, s1, j || jsonb_build_object('juros', 5, 'categoriaJurosId', cat2));
pid := (j->>'pagamentoId')::uuid;
select ex.id, ex.status::text into e2, msg from app.v39_fin_card_rollovers ro join app.financial_expenses ex on ex.id = ro.interest_expense_id where ro.payment_id = pid;
if msg is distinct from 'pending_approval' then raise exception 'F08b: %', msg; end if;
if exists (select 1 from app.financial_expenses where id = e2 and category_id = cat2) then raise exception 'F08c: categoria veio do navegador'; end if;
perform app.v39_fin_card_payment_reverse(c, pid, 'teste p3 juros');
select status::text into msg from app.financial_expenses where id = e2;
if msg <> 'cancelled' then raise exception 'F08d: %', msg; end if;
res := res || 'F08 ok; ';

-- F27: excluir compra no cartao deixa copia
select count(*) into n from app.v39_fin_deleted_rows;
perform app.v39_fin_expense_cancel(c, e3, 'teste p3 copia');
if (select count(*) from app.v39_fin_deleted_rows) <= n then raise exception 'F27: sem copia'; end if;
res := res || 'F27 ok; ';

-- F28: soma dos itens
e2 := (app.v39_fin_expense_save(c, null, jsonb_build_object('descricao','P3 itens','categoriaId',cat,'valor',10,'vencimento',hoje,'chave',gen_random_uuid()::text)) ->> 'id')::uuid;
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_items_set(%L,%L,%L::jsonb)', c, e2, '[{"descricao":"x","qtd":2,"valorUnit":9}]'));
if msg not ilike '%soma dos itens%' then raise exception 'F28a: %', msg; end if;
perform app.v39_fin_expense_items_set(c, e2, '[{"descricao":"x","qtd":2,"valorUnit":5}]');
msg := pg_temp.f_tenta(format('select app.v39_fin_expense_items_set(%L,%L,''[]''::jsonb)', c, e1));
if msg not ilike '%nao pode mais%' then raise exception 'F28b: %', msg; end if;
res := res || 'F28 ok; ';

-- F29 e F22
for r in select id from app.financial_categories where (church_id = c or church_id is null) and nature::text = 'income' loop
  begin perform private.v39_fin_check_category(c, r.id, 'income'); cat2 := r.id; exit; exception when others then null; end;
end loop;
j := jsonb_build_object('contaId',conta,'categoriaId',cat2,'formaId',forma,'data',hoje,'valor',5,'anonimo',true,'chave',gen_random_uuid()::text);
msg := pg_temp.f_tenta(format('select app.v39_fin_post_income(%L,%L::jsonb)', c, j || jsonb_build_object('comprovanteId', gen_random_uuid())));
if msg not ilike '%Comprovante nao encontrado%' then raise exception 'F29: %', msg; end if;
select p.id into fora from app.people p where not exists (select 1 from app.church_people cp where cp.church_id = c and cp.person_id = p.id) limit 1;
if fora is null then res := res || 'F22 sem pessoa de outra igreja para testar; ';
else
  msg := pg_temp.f_tenta(format('select app.v39_fin_post_income(%L,%L::jsonb)', c, j || jsonb_build_object('anonimo', false, 'pessoaId', fora)));
  if msg not ilike '%nao pertence%' then raise exception 'F22: %', msg; end if;
  res := res || 'F22 ok; ';
end if;
perform app.v39_fin_post_income(c, j);
res := res || 'F29 ok; ';

-- F30: saldo inicial
perform app.v39_fin_save_account(c, null, jsonb_build_object('nome', 'P3 conta saldo'));
perform app.v39_fin_opening_balance(c, jsonb_build_object('contaId', (select id from app.financial_accounts where church_id = c and name = 'P3 conta saldo'), 'valor', 100));
select id into mov from app.financial_movements where church_id = c and movement_type::text = 'opening_balance' and status::text = 'posted' limit 1;
if mov is null then res := res || 'F30 sem saldo inicial na Demo para testar; ';
else
  msg := pg_temp.f_tenta(format('select app.v39_fin_reverse_movement(%L,%L,''teste p3 saldo inicial'')', c, mov));
  if msg not ilike '%alterar o saldo inicial%' then raise exception 'F30: %', msg; end if;
  res := res || 'F30 ok; ';
end if;

execute $h$
-- Restaura as funcoes originais; tabelas, colunas e copias ficam (nada e apagado).
drop trigger if exists v39_fin_p3_person on app.financial_movements;
drop trigger if exists v39_fin_p3_person on app.financial_commitments;
drop trigger if exists v39_fin_p3_reconciled on app.financial_movements;
drop trigger if exists v39_fin_p3_archive on app.financial_card_purchases;
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_items;
drop trigger if exists v39_fin_p3_archive on app.v39_fin_expense_installments;
drop trigger if exists v39_fin_p3_approval on app.financial_expenses;
drop function if exists app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text);
drop function if exists app.v39_fin_rules_get(uuid);
drop function if exists app.v39_fin_rules_save(uuid,jsonb);
do $r$ declare r record; begin
  for r in select def from app.v39_fin_p3_backup loop execute r.def; end loop;
end $r$;
revoke all on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric) from public, anon;
grant execute on function app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric) to authenticated;
$h$;

select string_agg(pg_get_functiondef(p.oid), '' order by p.proname) into d_depois from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where ns.nspname = 'app' and p.proname like 'v39\_fin\_%';
if replace(d_antes, chr(13), '') <> replace(d_depois, chr(13), '') then raise exception 'REVERTER falhou: corpos diferentes'; end if;
raise exception 'TESTE FIN_P3 CONCLUIDO (nada foi gravado) || % reverter ok', res;
end $wrap$;
