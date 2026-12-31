-- Gerado por sql/gerar_fin_p6.py. Não editar à mão.
begin;
create table if not exists app.v39_fin_p6_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
alter table app.v39_fin_p6_backup enable row level security;
revoke all on app.v39_fin_p6_backup from public, anon, authenticated;
insert into app.v39_fin_p6_backup (fn, def)
select x, pg_get_functiondef(x::regprocedure) from unnest(array['app.v39_fin_income_correction_decide(uuid,uuid,text,text)', 'app.v39_fin_recurrence_generate(uuid,uuid)', 'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'private.v39_fin_check_date(uuid,date)']) x
on conflict (fn) do nothing;
do $wrap$
begin
execute $h$
create or replace function pg_temp.f_troca(p_fn regprocedure, p_de text, p_para text) returns void language plpgsql as $f$
declare d text := replace(pg_get_functiondef(p_fn), chr(13), ''); n int;
begin
  n := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
  if n <> 1 then raise exception 'FIN_P6: ancora encontrada % vez(es) em % :: %', n, p_fn, left(p_de, 80); end if;
  execute replace(d, p_de, p_para);
end $f$;
$h$;
if exists (select 1 from unnest(array['app.v39_fin_income_correction_decide(uuid,uuid,text,text)', 'app.v39_fin_recurrence_generate(uuid,uuid)',
    'app.v39_fin_expense_pay(uuid,uuid,jsonb)', 'private.v39_fin_check_date(uuid,date)']) x where pg_get_functiondef(x::regprocedure) like '%FIN_P6%') then
  raise exception 'FIN_P6 ja aplicado';
end if;

-- F41: a correcao de valor leva o vinculo do convenio para o lancamento novo (o antigo fica como retirado)
perform pg_temp.f_troca('app.v39_fin_income_correction_decide(uuid,uuid,text,text)',
$x$update app.v39_fin_income_corrections set status = 'approved'$x$,
$x$/*FIN_P6 F41*/
  with antigo as (
    update app.v39_fin_grant_items set status = 'removed', removed_at = now(), removed_by_user_account_id = v_me, removal_reason = 'Correção de valor aprovada'
     where church_id = p_church_id and movement_id = m.id and status = 'active' returning grant_id)
  insert into app.v39_fin_grant_items (church_id, grant_id, movement_id, created_by_user_account_id)
  select p_church_id, grant_id, v_new, v_me from antigo;
  update app.v39_fin_income_corrections set status = 'approved'$x$);

-- F46: respeita a data final e mantem o dia do primeiro vencimento (31 volta a ser 31 depois de fevereiro)
perform pg_temp.f_troca('app.v39_fin_recurrence_generate(uuid,uuid)',
$x$v_exp := app.generate_financial_expense_occurrence(p_id, r.next_due_on, v_me);$x$,
$x$/*FIN_P6 F46*/ if r.ends_on is not null and r.next_due_on > r.ends_on then
    perform app.raise_domain_error('FIN_RECURRENCE_ENDED', 'Esta conta fixa terminou em ' || to_char(r.ends_on, 'DD/MM/YYYY') || '. Mude a data final para gerar de novo.'); end if;
  v_exp := app.generate_financial_expense_occurrence(p_id, r.next_due_on, v_me);$x$);
perform pg_temp.f_troca('app.v39_fin_recurrence_generate(uuid,uuid)',
$x$update app.financial_expense_recurrences set next_due_on = (r.next_due_on + make_interval(months =>
       case r.recurrence_type when 'monthly' then 1 when 'quarterly' then 3 when 'semiannual' then 6 when 'annual' then 12 else coalesce(r.interval_months, 1) end))::date,
       updated_at = now() where id = p_id;$x$,
$x$update app.financial_expense_recurrences set next_due_on = (
       select (m.ini + (least(extract(day from r.starts_on)::int, extract(day from (m.ini + interval '1 month - 1 day'))::int) - 1) * interval '1 day')::date
         from (select date_trunc('month', r.next_due_on) + make_interval(months =>
                 case r.recurrence_type when 'monthly' then 1 when 'quarterly' then 3 when 'semiannual' then 6 when 'annual' then 12 else coalesce(r.interval_months, 1) end) as ini) m),
       updated_at = now() where id = p_id;$x$);

-- F47: despesa ja paga responde "ja foi paga", nao "nao aprovada"
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$if e.status not in ('approved','partially_paid') then$x$,
$x$/*FIN_P6 F47*/ if e.status = 'paid' then perform app.raise_domain_error('FIN_ALREADY_PAID', 'Esta despesa já foi paga. Atualize a tela.'); end if;
  if e.status not in ('approved','partially_paid') then$x$);

-- F48: data de amanha deixa de ser aceita (o banco esta em America/Sao_Paulo)
perform pg_temp.f_troca('app.v39_fin_expense_pay(uuid,uuid,jsonb)',
$x$if v_dt > current_date + 1 then$x$, $x$/*FIN_P6 F48*/ if v_dt > current_date then$x$);
perform pg_temp.f_troca('private.v39_fin_check_date(uuid,date)',
$x$if p_date > current_date + 1 then$x$, $x$/*FIN_P6 F48*/ if p_date > current_date then$x$);
end $wrap$;
commit;
