-- ───────── tabelas e colunas ─────────
create table if not exists app.v39_fin_p3_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
--@BACKUP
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

