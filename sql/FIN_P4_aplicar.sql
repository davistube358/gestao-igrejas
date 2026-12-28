-- Gerado por sql/gerar_fin_p4.py. Não editar à mão.
begin;
create table if not exists app.v39_fin_p4_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
insert into app.v39_fin_p4_backup (fn, def)
select x, pg_get_functiondef(x::regprocedure) from unnest(array['private.v39_fin_period_closed(uuid,date)', 'app.v39_fin_close_period(uuid,integer,integer,text)', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'app.post_financial_card_purchase(uuid,uuid)', 'app.v39_fin_card_statement_pay(uuid,uuid,jsonb)', 'app.v39_fin_source_post(uuid,jsonb)', 'app.v39_fin_source_pending(uuid)', 'private.v39_fin_guard_period()', 'app.v39_fin_opening_balance(uuid,jsonb)', 'app.v39_fin_opening_balance_change(uuid,jsonb)', 'app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text)', 'private.v39_fin_overview__d5raw(uuid,integer,integer)', 'private.v39_fin_statement_open(uuid,uuid,date,integer,uuid)', 'app.v39_fin_reopen_period(uuid,integer,integer,text)', 'app.v39_fin_rules_get(uuid)', 'app.v39_fin_rules_save(uuid,jsonb)']) x
on conflict (fn) do nothing;

alter table app.v39_fin_p4_backup enable row level security;
revoke all on app.v39_fin_p4_backup from public, anon, authenticated;
alter table app.v39_fin_config add column if not exists count_evidence_required boolean not null default false;
create table if not exists app.v39_fin_donations (id uuid primary key default gen_random_uuid(), church_id uuid not null,
  batch_id uuid not null references app.financial_source_batches(id), person_id uuid not null references app.people(id),
  amount numeric(14,2) not null check (amount > 0), created_at timestamptz not null default now(), created_by uuid,
  canceled_at timestamptz, canceled_by uuid);
create index if not exists v39_fin_donations_batch on app.v39_fin_donations (batch_id) where canceled_at is null;
alter table app.v39_fin_donations enable row level security;
revoke all on app.v39_fin_donations from public, anon, authenticated;

-- F25: mes fechado na mao (linha 'closed')
create or replace function private.v39_fin_period_locked(p_church_id uuid, p_date date)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select exists (select 1 from app.financial_periods where church_id = p_church_id and status = 'closed'
                   and period_year = extract(year from p_date)::int and period_month = extract(month from p_date)::int)
$f$;
revoke all on function private.v39_fin_period_locked(uuid,date) from public, anon;
grant execute on function private.v39_fin_period_locked(uuid,date) to authenticated;

-- F25: mes passado e fechado pela data; a linha do periodo (fechado ou reaberto) decide antes da data
create or replace function private.v39_fin_period_closed(p_church_id uuid, p_date date)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select /*FIN_P4*/ coalesce(
    (select status = 'closed' from app.financial_periods where church_id = p_church_id
        and period_year = extract(year from p_date)::int and period_month = extract(month from p_date)::int),
    date_trunc('month', p_date::timestamp) < date_trunc('month', current_date::timestamp))
$f$;

-- F25: enquanto um mes estiver reaberto, Master e Tesouraria recebem um lembrete por dia para fechar
create or replace function private.v39_fin_reopen_remind(p_church uuid default null)
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r record; v_person uuid; v_n integer := 0;
begin
  for r in select id, church_id, period_year, period_month, reopened_at from app.financial_periods
            where status = 'open' and reopened_at is not null and (p_church is null or church_id = p_church) loop
    continue when exists (select 1 from app.notifications where source_type = 'fin_periodo' and source_id = r.id
                            and created_at >= r.reopened_at and created_at::date = current_date);
    update app.notifications set status = 'read', read_at = now() where source_type = 'fin_periodo' and source_id = r.id and status = 'unread';
    for v_person in select distinct ua.person_id from app.user_profile_assignments upa
        join app.church_user_access cua on cua.id = upa.church_user_access_id
        join app.user_accounts ua on ua.id = cua.user_account_id
        join app.access_profiles ap on ap.id = upa.profile_id
       where cua.church_id = r.church_id and cua.status = 'active' and ua.status = 'active' and ua.person_id is not null
         and ap.is_active and lower(ap.code) in ('master', 'treasury')
         and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()) loop
      v_n := v_n + private.v39_notify(r.church_id, v_person, 'financeiro_mes_reaberto', 'Mês reaberto: lembre de fechar',
        'O mês ' || lpad(r.period_month::text, 2, '0') || '/' || r.period_year || ' do Financeiro está reaberto há '
          || greatest(0, current_date - r.reopened_at::date) || ' dia(s). Depois de lançar o que falta, feche o mês.',
        'fin_periodo', r.id, jsonb_build_object('ano', r.period_year, 'mes', r.period_month), 'high');
    end loop;
  end loop;
  return v_n;
end $f$;
revoke all on function private.v39_fin_reopen_remind(uuid) from public, anon, authenticated;

-- F25: a Tesouraria reabre o mes atual ou o anterior; mais antigos, so o Master
create or replace function app.v39_fin_reopen_period(p_church_id uuid, p_year integer, p_month integer, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
/*FIN_P4*/
declare v_me uuid := private.v39_fin_me(); v_r text := private.v39_fin_reason(p_reason); v_ini date := make_date(p_year, p_month, 1);
begin
  perform private.v39_fin_need_treasury(p_church_id);
  if v_ini < (date_trunc('month', current_date) - interval '1 month')::date
     and not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'A Tesouraria reabre o mes atual ou o anterior; meses mais antigos so o Master'); end if;
  if exists (select 1 from app.financial_periods where church_id = p_church_id and status = 'closed'
              and (period_year * 12 + period_month) > (p_year * 12 + p_month)) then
    perform app.raise_domain_error('PERIOD_LATER_CLOSED', 'Reabra antes os meses seguintes'); end if;
  if not private.v39_fin_period_closed(p_church_id, v_ini) then perform app.raise_domain_error('PERIOD_NOT_CLOSED', 'Mes nao esta fechado'); end if;
  insert into app.financial_periods (church_id, period_year, period_month, status, reopened_at, reopened_by_user_account_id, reopen_reason, log)
  values (p_church_id, p_year, p_month, 'open', now(), v_me, v_r,
          jsonb_build_array(jsonb_build_object('acao', 'reabrir', 'em', now(), 'por', v_me, 'motivo', v_r)))
  on conflict (church_id, period_year, period_month) do update
     set status = 'open', closed_at = null, closed_by_user_account_id = null, reopened_at = now(), reopened_by_user_account_id = v_me,
         reopen_reason = v_r, updated_at = now(),
         log = app.financial_periods.log || jsonb_build_object('acao', 'reabrir', 'em', now(), 'por', v_me, 'motivo', v_r);
  perform private.v39_fin_reopen_remind(p_church_id);
  return app.v39_fin_overview(p_church_id, p_year, p_month);
end $f$;

-- F34: regra da igreja para o comprovante da contagem (nasce desligada)
create or replace function app.v39_fin_rules_get(p_church_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
/*FIN_P4*/
begin
  if private.v39_fin_me() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'So o Master ve as regras de aprovacao'); end if;
  return coalesce((select jsonb_build_object('segundaAcimaDe', second_approval_above, 'pagadorNaoAprova', payer_not_approver, 'comprovanteContagem', count_evidence_required)
                     from app.v39_fin_config where church_id = p_church_id),
                  jsonb_build_object('segundaAcimaDe', null, 'pagadorNaoAprova', false, 'comprovanteContagem', false));
end $f$;
create or replace function app.v39_fin_rules_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
/*FIN_P4*/
declare v_me uuid := private.v39_fin_me(); v_lim numeric; v_pag boolean := coalesce((p->>'pagadorNaoAprova')::boolean, false); v_cmp boolean;
begin
  if v_me is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'So o Master muda as regras de aprovacao'); end if;
  v_lim := round(nullif(btrim(coalesce(p->>'segundaAcimaDe', '')), '')::numeric, 2);
  if v_lim < 0 then perform app.raise_domain_error('FIN_AMOUNT_INVALID', 'Valor invalido'); end if;
  -- tela antiga nao manda o campo: mantem o que estava
  v_cmp := coalesce((p->>'comprovanteContagem')::boolean, (select count_evidence_required from app.v39_fin_config where church_id = p_church_id), false);
  insert into app.v39_fin_config (church_id, second_approval_above, payer_not_approver, count_evidence_required, updated_at, updated_by_user_account_id)
  values (p_church_id, v_lim, v_pag, v_cmp, now(), v_me)
  on conflict (church_id) do update set second_approval_above = excluded.second_approval_above, payer_not_approver = excluded.payer_not_approver,
     count_evidence_required = excluded.count_evidence_required, updated_at = now(), updated_by_user_account_id = v_me;
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, 'fin_rules_saved', 'app', 'v39_fin_config', p_church_id::text, 'data_change', 'financial', 'success', 'rpc',
          jsonb_build_object('segundaAcimaDe', v_lim, 'pagadorNaoAprova', v_pag, 'comprovanteContagem', v_cmp));
  return jsonb_build_object('ok', true);
end $f$;

-- F34: dizimistas de um lancamento de culto/GC (so Tesouraria e Master; o Livro continua sem nome)
create or replace function app.v39_fin_donor_list(p_church_id uuid, p_batch uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_total numeric;
begin
  perform private.v39_fin_need_treasury(p_church_id);
  if not exists (select 1 from app.financial_source_batches where id = p_batch and church_id = p_church_id) then
    perform app.raise_domain_error('FIN_NOT_FOUND', 'Lote nao encontrado'); end if;
  select coalesce(sum(amount), 0) into v_total from app.financial_source_batch_items where batch_id = p_batch and metadata->>'rotulo' = 'dizimo';
  return jsonb_build_object('dizimo', v_total, 'itens', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'nome', pp.full_name, 'valor', d.amount) order by d.created_at)
      from app.v39_fin_donations d join app.people pp on pp.id = d.person_id where d.batch_id = p_batch and d.church_id = p_church_id and d.canceled_at is null), '[]'::jsonb));
end $f$;
create or replace function app.v39_fin_donor_add(p_church_id uuid, p_batch uuid, p_person uuid, p_value numeric)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := private.v39_fin_me(); v_val numeric := round(p_value, 2); v_total numeric; v_ja numeric;
begin
  perform private.v39_fin_need_treasury(p_church_id);
  perform 1 from app.financial_source_batches where id = p_batch and church_id = p_church_id and status = 'posted' for update;
  if not found then perform app.raise_domain_error('FIN_NOT_FOUND', 'Lote nao encontrado ou estornado'); end if;
  if v_val is null or v_val <= 0 then perform app.raise_domain_error('FIN_AMOUNT_INVALID', 'Informe o valor'); end if;
  if not exists (select 1 from app.church_people where church_id = p_church_id and person_id = p_person) then
    perform app.raise_domain_error('FIN_PERSON_INVALID', 'Pessoa invalida'); end if;
  select coalesce(sum(amount), 0) into v_total from app.financial_source_batch_items where batch_id = p_batch and metadata->>'rotulo' = 'dizimo';
  select coalesce(sum(amount), 0) into v_ja from app.v39_fin_donations where batch_id = p_batch and canceled_at is null;
  if v_ja + v_val > v_total then perform app.raise_domain_error('FIN_DONOR_EXCEEDS', 'A soma dos dizimistas passa do dizimo lancado'); end if;
  insert into app.v39_fin_donations (church_id, batch_id, person_id, amount, created_by) values (p_church_id, p_batch, p_person, v_val, v_me);
  return app.v39_fin_donor_list(p_church_id, p_batch);
end $f$;
create or replace function app.v39_fin_donor_remove(p_church_id uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_batch uuid;
begin
  perform private.v39_fin_need_treasury(p_church_id);
  update app.v39_fin_donations set canceled_at = now(), canceled_by = private.v39_fin_me()
   where id = p_id and church_id = p_church_id and canceled_at is null returning batch_id into v_batch;
  if v_batch is null then perform app.raise_domain_error('FIN_NOT_FOUND', 'Registro nao encontrado'); end if;
  return app.v39_fin_donor_list(p_church_id, v_batch);
end $f$;
revoke all on function app.v39_fin_donor_list(uuid,uuid), app.v39_fin_donor_add(uuid,uuid,uuid,numeric), app.v39_fin_donor_remove(uuid,uuid) from public, anon;
grant execute on function app.v39_fin_donor_list(uuid,uuid), app.v39_fin_donor_add(uuid,uuid,uuid,numeric), app.v39_fin_donor_remove(uuid,uuid) to authenticated;

drop index if exists app.financial_source_batches_source_unique_idx;
create unique index financial_source_batches_source_unique_idx on app.financial_source_batches (source_definition_id, source_entity_id) where status not in ('cancelled', 'reversed');
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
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
select pg_temp.f_troca('app.v39_fin_close_period(uuid,integer,integer,text)',
$x$if v_fim >= current_date then perform app.raise_domain_error('PERIOD_NOT_ENDED', 'O mes ainda nao terminou'); end if;$x$,
$x$/*FIN_P4*/ if v_ini > current_date then perform app.raise_domain_error('PERIOD_NOT_ENDED', 'O mes ainda nao comecou'); end if;$x$);
select pg_temp.f_troca('app.v39_fin_close_period(uuid,integer,integer,text)',
$x$if private.v39_fin_period_closed(p_church_id, v_ini) then$x$,
$x$if /*FIN_P4*/ private.v39_fin_period_locked(p_church_id, v_ini) then$x$);
select pg_temp.f_troca('app.v39_fin_close_period(uuid,integer,integer,text)',
$x$         log = app.financial_periods.log || jsonb_build_object('acao', 'fechar', 'em', now(), 'por', v_me);$x$,
$x$         log = app.financial_periods.log || jsonb_build_object('acao', 'fechar', 'em', now(), 'por', v_me, /*FIN_P4*/ 'anterior', app.financial_periods.snapshot);$x$);
select pg_temp.f_troca('private.v39_fin_guard_period()',
$x$if private.v39_fin_period_closed(old.church_id, old.movement_date) then$x$,
$x$if private.v39_fin_period_closed(old.church_id, old.movement_date) /*FIN_P4*/ and (old.movement_type::text <> 'opening_balance' or private.v39_fin_period_locked(old.church_id, old.movement_date)) then$x$);
select pg_temp.f_troca('private.v39_fin_guard_period()',
$x$if private.v39_fin_period_closed(new.church_id, new.movement_date) then$x$,
$x$if private.v39_fin_period_closed(new.church_id, new.movement_date) /*FIN_P4*/ and (new.movement_type::text <> 'opening_balance' or private.v39_fin_period_locked(new.church_id, new.movement_date)) then$x$);
select pg_temp.f_troca('app.v39_fin_opening_balance(uuid,jsonb)',
$x$private.v39_fin_period_closed(p_church_id, v_ini)$x$,
$x$/*FIN_P4*/ private.v39_fin_period_locked(p_church_id, v_ini)$x$);
select pg_temp.f_troca('app.v39_fin_opening_balance_change(uuid,jsonb)',
$x$private.v39_fin_period_closed(p_church_id, ob.balance_date)$x$,
$x$/*FIN_P4*/ private.v39_fin_period_locked(p_church_id, ob.balance_date)$x$);
select pg_temp.f_troca('app.v39_fin_recon_close(uuid,uuid,integer,integer,numeric,text)',
$x$  v_s := private.v39_fin_recon_session(p_church_id, p_account, v_ini, v_me);$x$,
$x$  /*FIN_P4*/ if private.v39_fin_period_closed(p_church_id, v_ini) then perform app.raise_domain_error('PERIOD_CLOSED', 'Mes fechado'); end if;
  v_s := private.v39_fin_recon_session(p_church_id, p_account, v_ini, v_me);$x$);
select pg_temp.f_troca('app.v39_fin_close_period(uuid,integer,integer,text)',
$x$  return app.v39_fin_overview(p_church_id, p_year, p_month);$x$,
$x$  /*FIN_P4*/ update app.notifications set status = 'read', read_at = now() where church_id = p_church_id and source_type = 'fin_periodo' and status = 'unread'
     and source_id = (select id from app.financial_periods where church_id = p_church_id and period_year = p_year and period_month = p_month);
  return app.v39_fin_overview(p_church_id, p_year, p_month);$x$);
select pg_temp.f_troca('private.v39_fin_overview__d5raw(uuid,integer,integer)',
$x$'status', coalesce((select status from app.financial_periods where church_id = p_church_id and period_year = p_year and period_month = p_month), 'open'),$x$,
$x$/*FIN_P4*/ 'status', case when private.v39_fin_period_closed(p_church_id, make_date(p_year, p_month, 1)) then 'closed' else 'open' end,
      'formal', private.v39_fin_period_locked(p_church_id, make_date(p_year, p_month, 1)),
      'reabertos', (select coalesce(jsonb_agg(jsonb_build_object('ano', period_year, 'mes', period_month, 'em', reopened_at) order by period_year, period_month), '[]'::jsonb)
                      from app.financial_periods where church_id = p_church_id and status = 'open' and reopened_at is not null),
      'podeReabrir', private.v39_fin_treasury(p_church_id) and (private.has_active_profile_in_church(p_church_id, array['master'])
                       or make_date(p_year, p_month, 1) >= (date_trunc('month', current_date) - interval '1 month')::date),$x$);
select pg_temp.f_troca('private.v39_fin_statement_open(uuid,uuid,date,integer,uuid)',
$x$status in ('paid', 'cancelled')) then v_n$x$,
$x$/*FIN_P4*/(status in ('paid', 'cancelled') or private.v39_fin_period_closed(p_church, due_on))) then v_n$x$);
select pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$  perform private.v39_fin_check_date(p_church_id, v_dt);
$x$,
$x$  /*FIN_P4*/
  if v_card is null then
    perform private.v39_fin_check_date(p_church_id, v_dt);
  else
    if v_dt is null then perform app.raise_domain_error('FIN_DATE_REQUIRED', 'Informe a data'); end if;
    if private.v39_fin_start(p_church_id) is null then perform app.raise_domain_error('FIN_START_REQUIRED', 'Defina a data de inicio do Financeiro'); end if;
    if v_dt < private.v39_fin_start(p_church_id) then perform app.raise_domain_error('FIN_BEFORE_START', 'Data anterior ao inicio do Financeiro'); end if;
    if v_dt > current_date + 1 then perform app.raise_domain_error('FIN_FUTURE_DATE', 'Data no futuro'); end if;
  end if;
$x$);
select pg_temp.f_troca('app.post_financial_card_purchase(uuid,uuid)',
$x$    v_purchase.purchase_date,
$x$,
$x$    /*FIN_P4*/ v_statement.due_on,
$x$);
select pg_temp.f_troca('app.v39_fin_card_statement_pay(uuid,uuid,jsonb)',
$x$  perform private.v39_fin_check_account(p_church_id, private.v39_fin_uuid(p, 'contaId'));
$x$,
$x$  perform private.v39_fin_check_account(p_church_id, private.v39_fin_uuid(p, 'contaId'));
  /*FIN_P4*/ if (select a.entity_id from app.financial_accounts a where a.id = private.v39_fin_uuid(p, 'contaId'))
     is distinct from (select a.entity_id from app.financial_cards fc join app.financial_accounts a on a.id = fc.settlement_account_id where fc.id = s.card_id) then
    perform app.raise_domain_error('FIN_ENTITY_MISMATCH', 'O cartao e a conta pertencem a entidades diferentes (Igreja x Instituto)'); end if;
$x$);
select pg_temp.f_troca('app.v39_fin_source_post(uuid,jsonb)',
$x$it jsonb; v_val numeric;$x$,
$x$/*FIN_P4*/ v_inf jsonb; v_obs text := btrim(coalesce(p->>'obs', '')); v_evid uuid := private.v39_fin_uuid(p, 'comprovanteId'); v_link uuid; it jsonb; v_val numeric;$x$);
select pg_temp.f_troca('app.v39_fin_source_post(uuid,jsonb)',
$x$  perform private.v39_fin_check_date(p_church_id, v_dt);
$x$,
$x$  perform private.v39_fin_check_date(p_church_id, v_dt);
  /*FIN_P4*/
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
$x$);
select pg_temp.f_troca('app.v39_fin_source_post(uuid,jsonb)',
$x$  update app.financial_source_batches set status = 'submitted'$x$,
$x$  /*FIN_P4*/
  update app.financial_source_batch_items set evidence_file_id = v_link,
         metadata = metadata || jsonb_build_object('informado', (v_inf->>(metadata->>'rotulo'))::numeric)
                    || case when v_evid is null then '{}'::jsonb else jsonb_build_object('v39_evid', v_evid) end
   where batch_id = v_b;
  update app.financial_source_batches set status = 'submitted'$x$);
select pg_temp.f_troca('app.v39_fin_source_pending(uuid)',
$x$return jsonb_build_object('inicio', v_ini, 'itens', v_out);$x$,
$x$/*FIN_P4*/ return jsonb_build_object('inicio', v_ini, 'itens', v_out, 'exigeComprovante', exists (select 1 from app.v39_fin_config where church_id = p_church_id and count_evidence_required));$x$);
select cron.schedule('v39-fin-reaberto', '0 12 * * *', 'select private.v39_fin_reopen_remind()');
commit;
