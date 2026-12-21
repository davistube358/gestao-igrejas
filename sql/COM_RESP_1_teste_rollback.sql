-- COM_RESP_1_teste_rollback: comunicado com resposta, inscrição (WhatsApp/IA), vagas, quadro, pagamento e travas.
-- Testa dentro de uma transação e desfaz tudo.
-- Resultado esperado: ERROR: P0001: TESTE COM_RESP_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11 T12
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_uid uuid; v_k uuid; v_p1 uuid; v_fone text; v_r text; v_res text := ''; v_r2 uuid;
  v_j jsonb; v_form jsonb; v_camp uuid; v_au text;
  s app.atend_settings; k app.atend_channels; b app.atend_broadcasts; b2 app.atend_broadcasts; m app.atend_messages; r record;
begin
  -- só neste teste (desfeito no final): permite envelhecer o registro de envios, que é imutável
  alter table app.atend_auto_sends disable trigger user;
  if to_regclass('app.com_forms') is not null then raise exception 'COM_RESP_1 já está aplicado'; end if;
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  for v_au in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_au, format('select (private.v39_pode(%L, %L) and private.v39_pode(%L, %L))::text', v_ch, 'atend.manage', v_ch, 'financial.commitments.create')) = 'true' then v_master := v_au; end if;
    if v_sem is null and pg_temp.g_sub(v_au, format('select (private.v39_pode(%L, %L) or private.v39_pode(%L, %L))::text', v_ch, 'atend.manage', v_ch, 'financial.commitments.create')) = 'false' then v_sem := v_au; end if;
  end loop;
  if v_master is null or v_sem is null then raise exception 'TESTE COM_RESP_1: faltam usuários de teste'; end if;
  select id into v_uid from app.user_accounts where auth_user_id::text = v_master;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE COM_RESP_1: igreja de teste sem canal'; end if;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;

  execute $corpo$
-- COM_RESP_1_aplicar (rode só depois do teste com rollback)
-- Comunicado com pedido de resposta: opções e valores, perguntas, inscrição conduzida pela atendente (WhatsApp) ou pelo app,
-- quadro da equipe. Confere os dados da pessoa (pré-cadastra quem não está na base, sem sobrescrever nada) e, se houver valor, cria a
-- conta a receber (compromisso) na campanha escolhida. Recebimento é o do Financeiro. Compromisso não é receita. Nada é apagado.

-- lembrete aos sem resposta usa o mesmo formulário do comunicado original
alter table app.atend_broadcasts add column if not exists com_root uuid;

create table app.com_forms (
  root_id uuid primary key references app.atend_broadcasts(id),
  church_id uuid not null references app.churches(id),
  is_active boolean not null default true,
  ask_type text not null default 'participar' check (ask_type in ('participar','aceite','presenca')),
  answer_until date,
  ai_continue boolean not null default true,
  options jsonb not null default '[]'::jsonb,
  ask_qty boolean not null default true,
  pay_methods text[] not null default '{}',
  pix_key text,
  max_installments integer not null default 1 check (max_installments between 1 and 12),
  pay_until date,
  questions jsonb not null default '[]'::jsonb,
  info text,
  confirm_summary boolean not null default true,
  waitlist boolean not null default true,
  campaign_id uuid references app.financial_campaigns(id),
  ask_data text[] not null default '{}',
  open_to_all boolean not null default false,
  updated_by_user_account_id uuid,
  updated_at timestamptz not null default now()
);

create table app.com_responses (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  root_id uuid not null references app.com_forms(root_id),
  person_id uuid references app.people(id),
  contact_id uuid references app.atend_contacts(id),
  status text not null check (status in ('talking','confirmed','registered','waitlist','declined','team','cancelled')),
  channel text not null check (channel in ('whatsapp','app')),
  items jsonb not null default '[]'::jsonb,
  answers jsonb not null default '{}'::jsonb,
  payment_method text,
  installments integer,
  total numeric(12,2) not null default 0,
  data jsonb not null default '{}'::jsonb,
  review_note text,
  commitment_id uuid references app.financial_commitments(id),
  cancel_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (person_id is not null or contact_id is not null)
);
create unique index com_responses_person on app.com_responses (root_id, person_id) where person_id is not null;
create unique index com_responses_contact on app.com_responses (root_id, contact_id) where person_id is null;
create index com_responses_contact_idx on app.com_responses (contact_id, status);

create table app.com_response_history (
  id bigint generated always as identity primary key,
  church_id uuid not null references app.churches(id),
  response_id uuid not null references app.com_responses(id),
  action text not null,
  detail jsonb,
  by_user_account_id uuid,
  at timestamptz not null default now()
);

alter table app.com_forms enable row level security;
alter table app.com_responses enable row level security;
alter table app.com_response_history enable row level security;
revoke all on app.com_forms, app.com_responses, app.com_response_history from public, anon, authenticated;

-- ===== apoio =====
create function private.com_root(p_b app.atend_broadcasts) returns uuid language sql immutable set search_path to 'pg_catalog'
as $f$ select coalesce(p_b.com_root, p_b.series_id, p_b.id) $f$;

create function private.com_form(p_root uuid) returns app.com_forms language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$ select * from app.com_forms where root_id = p_root and is_active $f$;

create function private.com_aberto(p_f app.com_forms) returns boolean language sql stable set search_path to 'pg_catalog', 'app'
as $f$
  select p_f.root_id is not null and p_f.is_active and (p_f.answer_until is null or p_f.answer_until >=
    (now() at time zone coalesce((select nullif(timezone, '') from app.churches where id = p_f.church_id), 'America/Sao_Paulo'))::date)
$f$;

create function private.com_rotulos(p_type text) returns text[] language sql immutable set search_path to 'pg_catalog'
as $f$ select case p_type when 'aceite' then array['ACEITO','NÃO ACEITO'] when 'presenca' then array['CONFIRMO','NÃO VOU'] else array['QUERO PARTICIPAR','AGORA NÃO'] end $f$;

create function private.com_texto(p_b app.atend_broadcasts) returns text language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce((select E'\n\nResponda *1* para ' || (private.com_rotulos(f.ask_type))[1] || ' ou *2* para ' || (private.com_rotulos(f.ask_type))[2] || '.'
    from app.com_forms f where f.root_id = private.com_root(p_b) and private.com_aberto(f) and p_b.audience <> 'wa_group'), '')
$f$;

create function private.com_meta(p_b app.atend_broadcasts) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$ select case when private.com_texto(p_b) <> '' then jsonb_build_object('comresp', private.com_root(p_b)) else '{}'::jsonb end $f$;

create function private.com_log(p_r app.com_responses, p_action text, p_detail jsonb, p_by uuid) returns void language sql security definer set search_path to 'pg_catalog', 'app'
as $f$ insert into app.com_response_history (church_id, response_id, action, detail, by_user_account_id) values (p_r.church_id, p_r.id, p_action, p_detail, p_by) $f$;

create function private.com_pago(p_response uuid) returns numeric language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select coalesce(sum(i.received_amount), 0) from app.com_responses r join app.financial_commitment_installments i on i.commitment_id = r.commitment_id and i.status <> 'cancelled'
   where r.id = p_response
$f$;

create function private.com_usadas(p_root uuid, p_option text, p_fora uuid) returns integer language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select coalesce(sum((i ->> 'qtd')::integer), 0)::integer from app.com_responses r, jsonb_array_elements(r.items) i
   where r.root_id = p_root and r.status = 'registered' and r.id is distinct from p_fora and i ->> 'id' = p_option
$f$;

-- quem é a pessoa do contato: vínculo já feito, ou mesmo nome + telefone, ou mesmo nome + nascimento
create function private.com_localizar(p_church uuid, p_contact uuid, p_dados jsonb) returns uuid language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare ct app.atend_contacts; v uuid; v_nome text := btrim(coalesce(p_dados ->> 'nome', ''));
  begin
    select * into ct from app.atend_contacts where id = p_contact;
    if ct.person_id is not null and ct.link_status = 'linked' then return ct.person_id; end if;
    if v_nome = '' then return null; end if;
    select p.id into v from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null
     where p.status <> 'merged' and p.anonymized_at is null and private.v32_norm_name(p.full_name) = private.v32_norm_name(v_nome)
       and (exists (select 1 from app.person_contacts pc where pc.person_id = p.id and pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
                      and pc.normalized_value = any (private.atend_phone_keys(ct.phone_digits)))
            or (p_dados ? 'nascimento' and p.birth_date = (p_dados ->> 'nascimento')::date))
     limit 1;
    return v;
  end $f$;

-- pré-cadastra quem não está na base (visitante) e só completa campos vazios de quem já está; diferença vira aviso para a equipe
create function private.com_pessoa(p_church uuid, p_person uuid, p_contact uuid, p_dados jsonb, out o_person uuid, out o_note text)
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare ct app.atend_contacts; pe app.people; v_nome text := btrim(coalesce(p_dados ->> 'nome', '')); v_nasc date := nullif(p_dados ->> 'nascimento', '')::date;
    v_mail text := lower(nullif(p_dados ->> 'email', '')); v_fone text;
  begin
    o_person := p_person;
    select * into ct from app.atend_contacts where id = p_contact;
    if o_person is null then
      if exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null
                  where p.status <> 'merged' and private.v32_norm_name(p.full_name) = private.v32_norm_name(v_nome)) then
        o_note := 'Possível cadastro duplicado: já há pessoa com este nome.';
      end if;
      insert into app.people (full_name, birth_date) values (left(v_nome, 160), v_nasc) returning id into o_person;
      insert into app.church_people (church_id, person_id, status, started_at, registration_origin) values (p_church, o_person, 'visiting', current_date, 'comunicado');
      v_fone := (private.atend_phone_keys(ct.phone_digits))[1];
      if v_fone is not null then
        insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary) values (o_person, 'whatsapp', v_fone, v_fone, true);
      end if;
      o_note := coalesce(o_note, 'Pré-cadastro feito pela inscrição.');
    else
      select * into pe from app.people where id = o_person;
      if v_nasc is not null and pe.birth_date is null then update app.people set birth_date = v_nasc where id = o_person;
      elsif v_nasc is not null and pe.birth_date <> v_nasc then o_note := 'Data de nascimento informada é diferente do cadastro.'; end if;
    end if;
    if v_mail is not null then
      if not exists (select 1 from app.person_contacts where person_id = o_person and contact_type = 'email' and valid_until is null) then
        insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary) values (o_person, 'email', v_mail, v_mail, true);
      elsif not exists (select 1 from app.person_contacts where person_id = o_person and contact_type = 'email' and valid_until is null and normalized_value = v_mail) then
        o_note := btrim(coalesce(o_note, '') || ' E-mail informado é diferente do cadastro.');
      end if;
    end if;
    if ct.id is not null and ct.person_id is null then
      update app.atend_contacts set person_id = o_person, link_status = 'linked', link_method = 'visitor_created', linked_at = now(), updated_at = now() where id = ct.id;
    end if;
  end $f$;

-- conta a receber: compromisso na campanha do formulário, em nome de quem configurou (que precisa da permissão do Financeiro)
create function private.com_receber(p_f app.com_forms, p_r app.com_responses) returns uuid language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_id uuid; v_n integer := greatest(1, coalesce(p_r.installments, 1)); v_i integer; v_dates date[] := '{}'; v_vals numeric[] := '{}';
    v_hoje date; v_fim date; v_met uuid; v_tit text;
  begin
    if p_r.person_id is null then return null; end if;
    if not exists (select 1 from app.financial_campaigns where id = p_f.campaign_id and church_id = p_f.church_id and status in ('draft', 'planned', 'active')) then
      return null; end if;
    select (now() at time zone coalesce((select nullif(timezone, '') from app.churches where id = p_f.church_id), 'America/Sao_Paulo'))::date into v_hoje;
    v_fim := greatest(v_hoje, coalesce(p_f.pay_until, v_hoje + 7));
    for v_i in 1 .. v_n loop
      v_dates := v_dates || greatest(v_hoje, (v_fim - make_interval(months => v_n - v_i))::date);
      v_vals := v_vals || case when v_i < v_n then round(p_r.total / v_n, 2) else p_r.total - round(p_r.total / v_n, 2) * (v_n - 1) end;
    end loop;
    select pm.id into v_met from app.financial_payment_methods pm
     where private.v39_fin_method_type(p_f.church_id, pm.id) = case p_r.payment_method when 'pix' then 'pix' when 'dinheiro' then 'cash' end order by pm.church_id nulls last limit 1;
    select title into v_tit from app.atend_broadcasts where id = p_f.root_id;
    insert into app.financial_commitments (id, church_id, campaign_id, person_id, total_amount, payment_condition, installment_count, expected_payment_method_id,
        agreed_on, first_due_on, status, notes, created_at, updated_at, created_by_user_account_id, updated_by_user_account_id)
    values (gen_random_uuid(), p_f.church_id, p_f.campaign_id, p_r.person_id, p_r.total, case when v_n = 1 then 'single' else 'installments' end, v_n, v_met,
        v_hoje, v_dates[1], 'draft', left('Inscrição: ' || v_tit, 300), now(), now(), p_f.updated_by_user_account_id, p_f.updated_by_user_account_id)
    returning id into v_id;
    perform app.generate_financial_commitment_installments(v_id, v_dates, v_vals);
    update app.financial_commitments set status = 'active', updated_at = now() where id = v_id;
    insert into app.financial_commitment_history (church_id, entity_type, entity_id, action, new_status, performed_by_user_account_id, occurred_at, metadata)
    values (p_f.church_id, 'commitment', v_id, 'v39_create', 'active', p_f.updated_by_user_account_id, now(), jsonb_build_object('origem', 'comunicado', 'inscricao', p_r.id));
    return v_id;
  end $f$;

-- Única porta de gravação das respostas (IA e app). O total e as vagas são calculados aqui, nunca por quem pergunta.
create function private.com_gravar(p_response uuid, p jsonb, p_confirmar boolean, p_by uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare r app.com_responses; f app.com_forms; it jsonb; op jsonb; q jsonb; v_items jsonb; v_ans jsonb; v_total numeric := 0;
    v_qtd integer; v_soma integer := 0; v_falta jsonb := '[]'::jsonb; v_met text; v_parc integer; v_status text; v_lotado boolean := false; v_val text;
    v_dados jsonb; v_nota text; v_person uuid; v_commit uuid;
  begin
    select * into r from app.com_responses where id = p_response for update;
    select * into f from app.com_forms where root_id = r.root_id for update;
    if r.id is null or f.root_id is null then perform app.raise_domain_error('NOT_FOUND', 'Inscricao nao encontrada'); end if;
    if r.status not in ('talking', 'confirmed', 'declined', 'team') then perform app.raise_domain_error('COM_LOCKED', 'Inscricao ja registrada: a equipe altera'); end if;
    if not private.com_aberto(f) then perform app.raise_domain_error('COM_CLOSED', 'Prazo de resposta encerrado'); end if;

    v_items := r.items; v_ans := r.answers; v_met := r.payment_method; v_parc := r.installments;
    if jsonb_typeof(p -> 'itens') = 'array' then
      v_items := '[]'::jsonb;
      for it in select * from jsonb_array_elements(p -> 'itens') loop
        select o into op from jsonb_array_elements(f.options) o where o ->> 'id' = it ->> 'id';
        if op is null then perform app.raise_domain_error('COM_OPTION_INVALID', 'Opcao invalida'); end if;
        if coalesce(it ->> 'qtd', '') !~ '^[0-9]{1,2}$' then perform app.raise_domain_error('COM_QTY_INVALID', 'Quantidade invalida'); end if;
        v_qtd := case when f.ask_qty then (it ->> 'qtd')::integer else least(1, (it ->> 'qtd')::integer) end;
        if v_qtd > 0 and not exists (select 1 from jsonb_array_elements(v_items) x where x ->> 'id' = op ->> 'id') then
          v_items := v_items || jsonb_build_object('id', op ->> 'id', 'nome', op ->> 'nome', 'valor', (op ->> 'valor')::numeric, 'qtd', v_qtd);
        end if;
      end loop;
    end if;
    if jsonb_typeof(p -> 'respostas') = 'object' then
      for q in select * from jsonb_array_elements(f.questions) loop
        v_val := btrim(coalesce(p -> 'respostas' ->> (q ->> 'id'), ''));
        if v_val <> '' then v_ans := v_ans || jsonb_build_object(q ->> 'id', left(v_val, 500)); end if;
      end loop;
    end if;
    if nullif(p ->> 'pagamento', '') is not null then
      if not (p ->> 'pagamento' = any (f.pay_methods)) then perform app.raise_domain_error('COM_PAY_INVALID', 'Forma de pagamento nao oferecida'); end if;
      v_met := p ->> 'pagamento';
    end if;
    if nullif(p ->> 'parcelas', '') is not null then
      if p ->> 'parcelas' !~ '^[0-9]{1,2}$' or (p ->> 'parcelas')::integer not between 1 and f.max_installments then
        perform app.raise_domain_error('COM_PAY_INVALID', 'Parcelas fora do permitido'); end if;
      v_parc := (p ->> 'parcelas')::integer;
    end if;

    select coalesce(sum((x ->> 'valor')::numeric * (x ->> 'qtd')::integer), 0), coalesce(sum((x ->> 'qtd')::integer), 0)
      into v_total, v_soma from jsonb_array_elements(v_items) x;
    if jsonb_array_length(f.options) > 0 and v_soma = 0 then v_falta := v_falta || '"opções e quantidade"'::jsonb; end if;
    for q in select * from jsonb_array_elements(f.questions) loop
      if coalesce((q ->> 'obrigatoria')::boolean, false) and coalesce(v_ans ->> (q ->> 'id'), '') = '' then v_falta := v_falta || to_jsonb(q ->> 'texto'); end if;
    end loop;
    if v_total > 0 and cardinality(f.pay_methods) > 0 and v_met is null then v_falta := v_falta || '"forma de pagamento"'::jsonb; end if;

    for it in select * from jsonb_array_elements(v_items) loop
      select o into op from jsonb_array_elements(f.options) o where o ->> 'id' = it ->> 'id';
      if nullif(op ->> 'vagas', '') is not null and private.com_usadas(r.root_id, it ->> 'id', r.id) + (it ->> 'qtd')::integer > (op ->> 'vagas')::integer then
        v_lotado := true; end if;
    end loop;

    v_dados := r.data || coalesce((select jsonb_object_agg(e.key, left(btrim(e.value), 200)) from jsonb_each_text(case when jsonb_typeof(p -> 'dados') = 'object' then p -> 'dados' else '{}'::jsonb end) e
                 where e.key in ('nome', 'nascimento', 'email') and btrim(e.value) <> ''), '{}'::jsonb);
    if v_dados ? 'nascimento' and (v_dados ->> 'nascimento' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or (v_dados ->> 'nascimento')::date not between date '1900-01-01' and current_date) then
      perform app.raise_domain_error('COM_DATA_INVALID', 'Data de nascimento invalida'); end if;
    if v_dados ? 'email' and v_dados ->> 'email' !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then perform app.raise_domain_error('COM_DATA_INVALID', 'E-mail invalido'); end if;
    v_person := coalesce(r.person_id, private.com_localizar(r.church_id, r.contact_id, v_dados));
    if v_person is null and coalesce(v_dados ->> 'nome', '') !~ '[^[:space:]]{2,}[[:space:]]+[^[:space:]]{2,}' then v_falta := v_falta || '"nome completo"'::jsonb; end if;
    if 'nascimento' = any (f.ask_data) and not v_dados ? 'nascimento' and not exists (select 1 from app.people x where x.id = v_person and x.birth_date is not null) then
      v_falta := v_falta || '"data de nascimento"'::jsonb; end if;
    if 'email' = any (f.ask_data) and not v_dados ? 'email' and not exists (select 1 from app.person_contacts x where x.person_id = v_person and x.contact_type = 'email' and x.valid_until is null) then
      v_falta := v_falta || '"e-mail"'::jsonb; end if;

    v_status := r.status;
    if p_confirmar and jsonb_array_length(v_falta) = 0 then
      if v_lotado and not f.waitlist then perform app.raise_domain_error('COM_FULL', 'Vagas esgotadas'); end if;
      v_status := case when v_lotado then 'waitlist' else 'registered' end;
      select o_person, o_note into v_person, v_nota from private.com_pessoa(r.church_id, v_person, r.contact_id, v_dados);
      if exists (select 1 from app.com_responses x where x.root_id = r.root_id and x.person_id = v_person and x.id <> r.id) then
        perform app.raise_domain_error('COM_ALREADY', 'Esta pessoa ja tem resposta neste comunicado'); end if;
    elsif v_status = 'declined' then v_status := 'talking';
    end if;

    update app.com_responses set items = v_items, answers = v_ans, payment_method = v_met, installments = v_parc, total = v_total,
           status = v_status, data = v_dados, person_id = coalesce(v_person, person_id), review_note = coalesce(v_nota, review_note), updated_at = now()
     where id = r.id returning * into r;
    if r.status = 'registered' and r.total > 0 and r.commitment_id is null and f.campaign_id is not null then
      v_commit := private.com_receber(f, r);
      update app.com_responses set commitment_id = v_commit where id = r.id returning * into r;
    end if;
    perform private.com_log(r, case when v_status in ('registered', 'waitlist') then v_status else 'answered' end, p, p_by);
    return jsonb_build_object('status', r.status, 'total', r.total, 'faltam', v_falta, 'lotado', v_lotado, 'listaDeEspera', f.waitlist,
      'itens', r.items, 'respostas', r.answers, 'pagamento', r.payment_method, 'parcelas', r.installments,
      'chavePix', case when r.status = 'registered' and r.payment_method = 'pix' then f.pix_key end, 'pagarAte', f.pay_until);
  end $f$;

-- ===== resposta 1/2 pelo WhatsApp =====
create function private.com_from_inbound(p_church_id uuid, p_channel_id uuid, p_conv uuid, p_contact uuid, p_contact_person uuid, p_body text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v text := lower(btrim(regexp_replace(coalesce(p_body, ''), '[[:space:].!,✅👍🙏😊]+$', ''))); v_yes boolean;
    o app.atend_messages; f app.com_forms; r app.com_responses; cv app.atend_conversations; s app.atend_settings; k app.atend_channels;
    v_person uuid; v_ia boolean; v_txt text;
  begin
    v := regexp_replace(v, '^[*_ ]+|[*_ ]+$', '', 'g');
    if v ~ '^(1|sim|quero|quero participar|eu quero|aceito|confirmo)$' then v_yes := true;
    elsif v ~ '^(2|nao|não|agora nao|agora não|nao aceito|não aceito|nao vou|não vou|nao quero|não quero)$' then v_yes := false;
    else return null; end if;
    select * into o from app.atend_messages m where m.conversation_id in (select x.id from app.atend_conversations x where x.contact_id = p_contact)
       and m.direction = 'out' and m.metadata ?| array['rsvp', 'comresp'] and m.delivery_status in ('sent', 'delivered', 'read')
       and m.created_at > now() - interval '21 days' order by m.created_at desc limit 1;
    if not found or not (o.metadata ? 'comresp') then return null; end if;
    f := private.com_form((o.metadata ->> 'comresp')::uuid);
    if f.root_id is null or f.church_id <> p_church_id or not private.com_aberto(f) then return null; end if;
    select a.person_id into v_person from app.atend_auto_sends a where a.message_id = o.id limit 1;
    v_person := coalesce(v_person, p_contact_person);
    select * into r from app.com_responses x where x.root_id = f.root_id
       and (x.person_id = v_person or (x.person_id is null and x.contact_id = p_contact)) for update;
    -- já em conversa, inscrito ou com a equipe: "sim" é resposta a uma pergunta, quem trata é a atendente ou a equipe
    if r.id is not null and not (r.status = 'declined' and v_yes) then return null; end if;

    select * into cv from app.atend_conversations where id = p_conv;
    select * into s from app.atend_settings where church_id = p_church_id;
    select * into k from app.atend_channels where id = p_channel_id;
    v_ia := v_yes and f.ai_continue and cv.status = 'ai' and coalesce(s.ai_enabled, false) and k.ai_enabled
            and coalesce((private.atend_ai_situation(p_church_id) ->> 'pct')::numeric, 100) < 100;
    if r.id is null then
      insert into app.com_responses (church_id, root_id, person_id, contact_id, status, channel)
      values (p_church_id, f.root_id, v_person, p_contact, case when not v_yes then 'declined' when v_ia then 'talking' else 'confirmed' end, 'whatsapp')
      returning * into r;
    else
      update app.com_responses set status = case when v_ia then 'talking' else 'confirmed' end, contact_id = p_contact, updated_at = now() where id = r.id returning * into r;
    end if;
    perform private.com_log(r, case when v_yes then 'accepted' else 'declined' end, jsonb_build_object('canal', 'whatsapp'), null);

    v_txt := case when not v_yes then 'Tudo bem, obrigado por avisar! Se mudar de ideia, responda *1*.'
                  when not v_ia then 'Confirmação registrada. Obrigado! 🙏' end;   -- IA desligada: só a confirmação
    if v_txt is not null then
      insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
      values (p_church_id, p_channel_id, p_conv, 'out', 'system', 'text', v_txt, 'pending', now(), jsonb_build_object('comAviso', true));
    end if;
    return jsonb_build_object('ia', v_ia, 'aceitou', v_yes, 'id', r.id);
  end $f$;

-- o que a atendente enxerga: só o formulário da inscrição aberta deste contato
create function private.com_ai_ctx(p_contact uuid) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select jsonb_build_object('titulo', b.title, 'mensagem', b.body, 'tipo', f.ask_type, 'situacao', r.status, 'opcoes', f.options, 'perguntarQuantidade', f.ask_qty,
      'formasPagamento', to_jsonb(f.pay_methods), 'chavePix', f.pix_key, 'maxParcelas', f.max_installments, 'pagarAte', f.pay_until,
      'perguntas', f.questions, 'informacoes', f.info, 'pedirConferencia', f.confirm_summary,
      'jaRespondido', jsonb_build_object('itens', r.items, 'respostas', r.answers, 'pagamento', r.payment_method, 'parcelas', r.installments, 'total', r.total, 'dados', r.data),
      -- só o que FALTA no cadastro: nenhum dado gravado é repetido para quem está com o telefone
      'cadastro', jsonb_build_object('conhecido', r.person_id is not null, 'pedir', to_jsonb(array_remove(array[
         case when r.person_id is null then 'nome completo' end,
         case when 'nascimento' = any (f.ask_data) and not exists (select 1 from app.people x where x.id = r.person_id and x.birth_date is not null) then 'data de nascimento' end,
         case when 'email' = any (f.ask_data) and not exists (select 1 from app.person_contacts x where x.person_id = r.person_id and x.contact_type = 'email' and x.valid_until is null) then 'e-mail' end], null))))
    from app.com_responses r join app.com_forms f on f.root_id = r.root_id join app.atend_broadcasts b on b.id = f.root_id
   where r.contact_id = p_contact and f.is_active
     and (r.status = 'talking' or (r.status in ('registered', 'waitlist') and r.updated_at > now() - interval '3 days'))
   order by (r.status = 'talking') desc, r.updated_at desc limit 1
$f$;

create function private.com_alcance(p_root uuid) returns setof uuid language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select r.person_id from app.atend_broadcasts b join app.atend_broadcast_recipients r on r.broadcast_id = b.id and r.result = 'enfileirada'
   where coalesce(b.com_root, b.series_id, b.id) = p_root
  union
  select x from app.atend_broadcasts b, private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people) x
   where coalesce(b.com_root, b.series_id, b.id) = p_root and b.app_sent_at is not null
$f$;

-- ofertas que este contato pode pedir por conta própria: abertas a todos, ou que ele recebeu e ainda não respondeu
create function private.com_ofertas(p_contact uuid) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.root_id, 'titulo', b.title, 'mensagem', left(replace(b.body, '{nome}', ''), 300))), '[]'::jsonb)
    from app.atend_contacts c join app.com_forms f on f.church_id = c.church_id join app.atend_broadcasts b on b.id = f.root_id
   where c.id = p_contact and private.com_aberto(f) and b.status <> 'cancelled' and f.ai_continue
     and (f.open_to_all or (c.person_id is not null and exists (select 1 from private.com_alcance(f.root_id) a(id) where a.id = c.person_id)))
     and not exists (select 1 from app.com_responses r where r.root_id = f.root_id and r.status <> 'declined' and (r.contact_id = c.id or r.person_id = c.person_id))
$f$;

create function app.edge_atend_com_start(p_conversation_id uuid, p_root uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare c app.atend_conversations; ct app.atend_contacts; r app.com_responses; v_person uuid;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id;
    select * into ct from app.atend_contacts where id = c.contact_id;
    if not exists (select 1 from jsonb_array_elements(private.com_ofertas(ct.id)) o where o ->> 'id' = p_root::text) then
      perform app.raise_domain_error('NOT_FOUND', 'Oferta nao disponivel'); end if;
    v_person := case when ct.link_status = 'linked' then ct.person_id end;
    select * into r from app.com_responses x where x.root_id = p_root and (x.contact_id = ct.id or x.person_id = v_person) for update;
    if r.id is null then
      insert into app.com_responses (church_id, root_id, person_id, contact_id, status, channel) values (c.church_id, p_root, v_person, ct.id, 'talking', 'whatsapp') returning * into r;
    else
      update app.com_responses set status = 'talking', contact_id = ct.id, updated_at = now() where id = r.id returning * into r;
    end if;
    perform private.com_log(r, 'accepted', jsonb_build_object('canal', 'whatsapp', 'pedidoDaPessoa', true), null);
    return private.com_ai_ctx(ct.id);
  end $f$;

create function app.edge_atend_com_register(p_conversation_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_contact uuid; v_r uuid;
  begin
    select contact_id into v_contact from app.atend_conversations where id = p_conversation_id;
    select r.id into v_r from app.com_responses r where r.contact_id = v_contact and r.status = 'talking' order by r.updated_at desc limit 1;
    if v_r is null then perform app.raise_domain_error('NOT_FOUND', 'Nenhuma inscricao em andamento'); end if;
    return private.com_gravar(v_r, p, coalesce((p ->> 'confirmar')::boolean, false), null);
  end $f$;

-- ===== equipe =====
create function app.atend_com_form_save(p_church_id uuid, p_broadcast_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; x jsonb; v_ops jsonb := '[]'; v_qs jsonb := '[]';
    v_met text[]; v_root uuid; v_tipo text; v_pago boolean := false; v_camp uuid := nullif(p ->> 'campanhaId', '')::uuid; v_dados text[];
  begin
    select * into b from app.atend_broadcasts where id = p_broadcast_id and church_id = p_church_id;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    v_root := private.com_root(b);
    if not coalesce((p ->> 'ativo')::boolean, false) then
      update app.com_forms set is_active = false, updated_at = now(), updated_by_user_account_id = v_me where root_id = v_root and church_id = p_church_id;
      return jsonb_build_object('ativo', false);
    end if;
    if b.source_type is not null then perform app.raise_domain_error('COM_FROM_EVENT', 'Comunicado de culto/evento usa a confirmacao de presenca do evento'); end if;
    if b.audience = 'wa_group' then perform app.raise_domain_error('COM_WA_GROUP', 'Grupo do WhatsApp nao tem resposta individual'); end if;
    if b.status = 'cancelled' then perform app.raise_domain_error('BROADCAST_LOCKED', 'Comunicado cancelado'); end if;
    for x in select * from jsonb_array_elements(coalesce(p -> 'opcoes', '[]'::jsonb)) loop
      if length(btrim(coalesce(x ->> 'nome', ''))) = 0 or coalesce(x ->> 'valor', '0') !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$'
         or coalesce(nullif(x ->> 'vagas', ''), '1') !~ '^[1-9][0-9]{0,4}$' then perform app.raise_domain_error('COM_OPTION_INVALID', 'Opcao com nome, valor ou vagas invalidos'); end if;
      v_pago := v_pago or coalesce((x ->> 'valor')::numeric, 0) > 0;
      v_ops := v_ops || jsonb_build_object('id', coalesce(nullif(x ->> 'id', ''), substr(md5(gen_random_uuid()::text), 1, 8)), 'nome', left(btrim(x ->> 'nome'), 80),
        'valor', coalesce((x ->> 'valor')::numeric, 0), 'vagas', nullif(x ->> 'vagas', '')::integer);
    end loop;
    for x in select * from jsonb_array_elements(coalesce(p -> 'perguntas', '[]'::jsonb)) loop
      v_tipo := coalesce(nullif(x ->> 'tipo', ''), 'texto');
      if length(btrim(coalesce(x ->> 'texto', ''))) = 0 or v_tipo not in ('texto', 'numero', 'simnao', 'escolha')
         or (v_tipo = 'escolha' and length(btrim(coalesce(x ->> 'escolhas', ''))) = 0) then perform app.raise_domain_error('COM_QUESTION_INVALID', 'Pergunta incompleta'); end if;
      v_qs := v_qs || jsonb_build_object('id', coalesce(nullif(x ->> 'id', ''), substr(md5(gen_random_uuid()::text), 1, 8)), 'texto', left(btrim(x ->> 'texto'), 200),
        'tipo', v_tipo, 'escolhas', left(btrim(coalesce(x ->> 'escolhas', '')), 200), 'obrigatoria', coalesce((x ->> 'obrigatoria')::boolean, false));
    end loop;
    if jsonb_array_length(v_ops) > 10 or jsonb_array_length(v_qs) > 15 then perform app.raise_domain_error('COM_TOO_MANY', 'Ate 10 opcoes e 15 perguntas'); end if;
    select coalesce(array_agg(distinct m), '{}') into v_met from jsonb_array_elements_text(coalesce(p -> 'pagamentos', '[]'::jsonb)) m where m in ('pix', 'dinheiro', 'cartao', 'link');
    if v_pago and cardinality(v_met) = 0 then perform app.raise_domain_error('COM_PAY_INVALID', 'Escolha a forma de pagamento'); end if;
    if v_pago and 'pix' = any (v_met) and length(btrim(coalesce(p ->> 'chavePix', ''))) = 0 then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe a chave Pix'); end if;
    if v_pago then
      if v_camp is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Escolha a campanha do Financeiro que recebe os valores'); end if;
      perform private.v39_fin_need(p_church_id, 'financial.commitments.create');
      if not exists (select 1 from app.financial_campaigns where id = v_camp and church_id = p_church_id and status in ('draft', 'planned', 'active')) then
        perform app.raise_domain_error('FIN_NOT_FOUND', 'Campanha invalida'); end if;
    else v_camp := null;
    end if;
    select coalesce(array_agg(distinct m), '{}') into v_dados from jsonb_array_elements_text(coalesce(p -> 'dados', '[]'::jsonb)) m where m in ('nascimento', 'email');
    insert into app.com_forms (campaign_id, ask_data, open_to_all, root_id, church_id, ask_type, answer_until, ai_continue, options, ask_qty, pay_methods, pix_key, max_installments, pay_until,
        questions, info, confirm_summary, waitlist, updated_by_user_account_id)
    values (v_camp, v_dados, coalesce((p ->> 'aberto')::boolean, false), v_root, p_church_id, coalesce(nullif(p ->> 'tipo', ''), 'participar'), nullif(p ->> 'ate', '')::date, coalesce((p ->> 'iaContinua')::boolean, true),
        v_ops, coalesce((p ->> 'perguntarQtd')::boolean, true), v_met, nullif(left(btrim(coalesce(p ->> 'chavePix', '')), 200), ''),
        least(12, greatest(1, coalesce(nullif(p ->> 'parcelas', '')::integer, 1))), nullif(p ->> 'pagarAte', '')::date, v_qs,
        nullif(left(btrim(coalesce(p ->> 'info', '')), 2000), ''), coalesce((p ->> 'conferir')::boolean, true), coalesce((p ->> 'espera')::boolean, true), v_me)
    on conflict (root_id) do update set campaign_id = excluded.campaign_id, ask_data = excluded.ask_data, open_to_all = excluded.open_to_all, is_active = true, ask_type = excluded.ask_type, answer_until = excluded.answer_until, ai_continue = excluded.ai_continue,
        options = excluded.options, ask_qty = excluded.ask_qty, pay_methods = excluded.pay_methods, pix_key = excluded.pix_key,
        max_installments = excluded.max_installments, pay_until = excluded.pay_until, questions = excluded.questions, info = excluded.info,
        confirm_summary = excluded.confirm_summary, waitlist = excluded.waitlist, updated_by_user_account_id = v_me, updated_at = now();
    perform private.atend_log(p_church_id, 'broadcast', v_root, 'answer_form_saved', null, jsonb_build_object('opcoes', jsonb_array_length(v_ops), 'perguntas', jsonb_array_length(v_qs)));
    return jsonb_build_object('ativo', true, 'root', v_root);
  end $f$;

create function private.com_form_json(p_f app.com_forms) returns jsonb language sql stable set search_path to 'pg_catalog', 'app'
as $f$
  select jsonb_build_object('root', p_f.root_id, 'ativo', p_f.is_active, 'tipo', p_f.ask_type, 'ate', p_f.answer_until, 'iaContinua', p_f.ai_continue,
    'opcoes', p_f.options, 'perguntarQtd', p_f.ask_qty, 'pagamentos', to_jsonb(p_f.pay_methods), 'chavePix', p_f.pix_key, 'parcelas', p_f.max_installments,
    'pagarAte', p_f.pay_until, 'perguntas', p_f.questions, 'info', p_f.info, 'conferir', p_f.confirm_summary, 'espera', p_f.waitlist,
    'campanhaId', p_f.campaign_id, 'dados', to_jsonb(p_f.ask_data), 'aberto', p_f.open_to_all)
$f$;

-- formulários ativos, por comunicado (para os cartões e a edição)
create function app.atend_com_forms(p_church_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  begin
    perform private.atend_need(p_church_id, 'atend.manage');
    return coalesce((select jsonb_object_agg(b.id, private.com_form_json(f) || jsonb_build_object(
        'inscritos', (select count(*) from app.com_responses r where r.root_id = f.root_id and r.status in ('registered', 'confirmed')),
        'conversa', (select count(*) from app.com_responses r where r.root_id = f.root_id and r.status in ('talking', 'team'))))
      from app.atend_broadcasts b join app.com_forms f on f.root_id = coalesce(b.com_root, b.series_id, b.id)
     where b.church_id = p_church_id and f.church_id = p_church_id and f.is_active), '{}'::jsonb);
  end $f$;

create function app.atend_com_responses(p_church_id uuid, p_broadcast_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare f app.com_forms; b app.atend_broadcasts;
  begin
    if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false)
       or not (coalesce(private.v39_pode(p_church_id, 'atend.manage'), false) or coalesce(private.v39_pode(p_church_id, 'financial.movements.create'), false)) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into b from app.atend_broadcasts where id = p_broadcast_id and church_id = p_church_id;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    select * into f from app.com_forms where root_id = private.com_root(b) and church_id = p_church_id;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Este comunicado nao pede resposta'); end if;
    return jsonb_build_object('titulo', b.title, 'form', private.com_form_json(f),
      'semResposta', (select count(*) from private.com_alcance(f.root_id) a(id) where not exists (select 1 from app.com_responses r where r.root_id = f.root_id and r.person_id = a.id)),
      'vagas', coalesce((select jsonb_agg(jsonb_build_object('nome', o ->> 'nome', 'vagas', o -> 'vagas', 'usadas', private.com_usadas(f.root_id, o ->> 'id', null)))
                           from jsonb_array_elements(f.options) o), '[]'::jsonb),
      'linhas', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'nome', coalesce(p.full_name, c.wa_name, c.phone_digits), 'situacao', r.status, 'canal', r.channel,
                  'itens', r.items, 'respostas', r.answers, 'pagamento', r.payment_method, 'parcelas', r.installments, 'total', r.total,
                  'pago', private.com_pago(r.id), 'compromissoId', r.commitment_id, 'aviso', r.review_note, 'dados', r.data, 'motivo', r.cancel_reason, 'em', r.updated_at) order by r.updated_at desc)
                from app.com_responses r left join app.people p on p.id = r.person_id left join app.atend_contacts c on c.id = r.contact_id
               where r.root_id = f.root_id), '[]'::jsonb));
  end $f$;

create function app.atend_com_cancel(p_church_id uuid, p_response_id uuid, p_reason text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); r app.com_responses;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe o motivo'); end if;
    select * into r from app.com_responses where id = p_response_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Inscricao nao encontrada'); end if;
    if private.com_pago(r.id) > 0 then perform app.raise_domain_error('COM_HAS_PAYMENT', 'Estorne o pagamento no Financeiro antes de cancelar'); end if;
    if r.commitment_id is not null then
      perform app.v39_fin_commitment_cancel(p_church_id, r.commitment_id, left(btrim(p_reason), 300));   -- exige a permissão do Financeiro
    end if;
    update app.com_responses set status = 'cancelled', cancel_reason = left(btrim(p_reason), 300), updated_at = now() where id = r.id returning * into r;
    perform private.com_log(r, 'cancelled', jsonb_build_object('motivo', r.cancel_reason), v_me);
    return jsonb_build_object('id', r.id);
  end $f$;

-- novo comunicado só para quem recebeu e não respondeu; passa pela mesma fila, limites e pausa
create function app.atend_com_remind(p_church_id uuid, p_broadcast_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; f app.com_forms; v_p uuid[]; v_id uuid;
  begin
    select * into b from app.atend_broadcasts where id = p_broadcast_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    f := private.com_form(private.com_root(b));
    if f.root_id is null or not private.com_aberto(f) then perform app.raise_domain_error('COM_CLOSED', 'Prazo de resposta encerrado'); end if;
    select array_agg(a.id) into v_p from private.com_alcance(f.root_id) a(id)
     where not exists (select 1 from app.com_responses r where r.root_id = f.root_id and r.person_id = a.id);
    if v_p is null then perform app.raise_domain_error('COM_NOBODY', 'Ninguem sem resposta'); end if;
    if exists (select 1 from app.atend_broadcasts x where x.com_root = f.root_id and x.status in ('scheduled', 'sending', 'paused')) then
      perform app.raise_domain_error('COM_REMIND_PENDING', 'Ja existe um lembrete na fila'); end if;
    insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, channels, media_path, media_kind, media_name, com_root,
        created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, left('Lembrete: ' || b.title, 120), b.body, 'people', v_p, now(), b.channels, b.media_path, b.media_kind, b.media_name, f.root_id, v_me, v_me)
    returning id into v_id;
    perform private.atend_log(p_church_id, 'broadcast', v_id, 'created', 'lembrete', jsonb_build_object('pessoas', cardinality(v_p)));
    return jsonb_build_object('id', v_id, 'pessoas', cardinality(v_p));
  end $f$;

-- ===== app do membro =====
create function app.app_com_mine(p_church_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare me record;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    if me.person_id is null then return '[]'::jsonb; end if;
    return coalesce((select jsonb_agg(private.com_form_json(f) || jsonb_build_object('titulo', b.title, 'mensagem', replace(b.body, '{nome}', ''),
          'minha', (select jsonb_build_object('situacao', r.status, 'itens', r.items, 'respostas', r.answers, 'pagamento', r.payment_method,
                     'parcelas', r.installments, 'total', r.total) from app.com_responses r where r.root_id = f.root_id and r.person_id = me.person_id)))
        from app.com_forms f join app.atend_broadcasts b on b.id = f.root_id
       where f.church_id = p_church_id and private.com_aberto(f)
         and exists (select 1 from private.com_alcance(f.root_id) a(id) where a.id = me.person_id)), '[]'::jsonb);
  end $f$;

create function app.app_com_answer(p_church_id uuid, p_root uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare me record; f app.com_forms; r app.com_responses; v_r jsonb;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null or me.person_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    f := private.com_form(p_root);
    if f.root_id is null or f.church_id <> p_church_id or not private.com_aberto(f)
       or not exists (select 1 from private.com_alcance(f.root_id) a(id) where a.id = me.person_id) then
      perform app.raise_domain_error('COM_CLOSED', 'Este comunicado nao esta aberto para voce'); end if;
    select * into r from app.com_responses where root_id = f.root_id and person_id = me.person_id for update;
    if r.id is null then
      insert into app.com_responses (church_id, root_id, person_id, status, channel) values (p_church_id, f.root_id, me.person_id, 'talking', 'app') returning * into r;
    elsif r.status not in ('talking', 'confirmed', 'declined', 'team') then perform app.raise_domain_error('COM_LOCKED', 'Inscricao ja registrada: fale com a equipe');
    end if;
    if not coalesce((p ->> 'aceitar')::boolean, false) then
      update app.com_responses set status = 'declined', updated_at = now() where id = r.id returning * into r;
      perform private.com_log(r, 'declined', jsonb_build_object('canal', 'app'), me.account_id);
      return jsonb_build_object('status', 'declined');
    end if;
    v_r := private.com_gravar(r.id, p, true, me.account_id);
    -- no app não há conversa para continuar: faltando algo, nada é gravado
    if jsonb_array_length(v_r -> 'faltam') > 0 then perform app.raise_domain_error('COM_MISSING', 'Falta responder: ' || (select string_agg(x, ', ') from jsonb_array_elements_text(v_r -> 'faltam') x)); end if;
    return v_r;
  end $f$;

-- ===== ligações com o que já existe =====
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'COM_RESP_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure, array[
  '|| private.rsvp_texto(p_b);', '|| private.rsvp_texto(p_b) || private.com_texto(p_b);', '1',
  '|| private.rsvp_meta(p_b))', '|| private.rsvp_meta(p_b) || private.com_meta(p_b))', '1']);

select pg_temp.troca('private.rsvp_from_inbound(uuid,uuid,uuid,uuid,uuid,uuid,text)'::regprocedure, array[
  'm.metadata ? ''rsvp''', 'm.metadata ?| array[''rsvp'', ''comresp'']', '1',
  'v_t := o.metadata -> ''rsvp'' ->> ''t'';', 'if not (o.metadata ? ''rsvp'') then return null; end if; v_t := o.metadata -> ''rsvp'' ->> ''t'';', '1']);

select pg_temp.troca('app.edge_atend_inbound(uuid,text,text,text,text,text,text)'::regprocedure, array[
  'v_rsvp jsonb;', 'v_rsvp jsonb; v_com jsonb;', '1',
  'if v_rsvp is not null then v_ai := false; end if;',
  'if v_rsvp is not null then v_ai := false; end if;
    if v_rsvp is null then v_com := private.com_from_inbound(k.church_id, k.id, cv.id, ct.id, ct.person_id, p_body); end if;   -- COM_RESP_1
    if v_com is not null and not (v_com ->> ''ia'')::boolean then v_ai := false; end if;', '1']);

select pg_temp.troca('app.edge_atend_ai_context(uuid)'::regprocedure, array[
  '''primeiraResposta'',', '''inscricao'', private.com_ai_ctx(c.contact_id), ''ofertas'', private.com_ofertas(c.contact_id),   -- COM_RESP_1
      ''primeiraResposta'',', '1']);

-- ===== quem pode chamar =====
revoke all on function private.com_root(app.atend_broadcasts), private.com_form(uuid), private.com_aberto(app.com_forms), private.com_rotulos(text),
  private.com_texto(app.atend_broadcasts), private.com_meta(app.atend_broadcasts), private.com_log(app.com_responses, text, jsonb, uuid), private.com_pago(uuid),
  private.com_usadas(uuid, text, uuid), private.com_localizar(uuid, uuid, jsonb), private.com_pessoa(uuid, uuid, uuid, jsonb),
  private.com_receber(app.com_forms, app.com_responses), private.com_ofertas(uuid), private.com_gravar(uuid, jsonb, boolean, uuid), private.com_from_inbound(uuid, uuid, uuid, uuid, uuid, text),
  private.com_ai_ctx(uuid), private.com_form_json(app.com_forms), private.com_alcance(uuid) from public, anon, authenticated;
revoke all on function app.edge_atend_com_register(uuid, jsonb), app.edge_atend_com_start(uuid, uuid) from public, anon, authenticated;
grant execute on function app.edge_atend_com_register(uuid, jsonb), app.edge_atend_com_start(uuid, uuid) to service_role;
revoke all on function app.atend_com_form_save(uuid, uuid, jsonb), app.atend_com_forms(uuid), app.atend_com_responses(uuid, uuid), app.atend_com_cancel(uuid, uuid, text), app.atend_com_remind(uuid, uuid), app.app_com_mine(uuid), app.app_com_answer(uuid, uuid, jsonb) from public, anon;
grant execute on function app.atend_com_form_save(uuid, uuid, jsonb), app.atend_com_forms(uuid), app.atend_com_responses(uuid, uuid), app.atend_com_cancel(uuid, uuid, text), app.atend_com_remind(uuid, uuid), app.app_com_mine(uuid), app.app_com_answer(uuid, uuid, jsonb) to authenticated;
  $corpo$;

-- ===== testes =====
  perform set_config('request.jwt.claims', '', true);
  select cp.person_id into v_p1 from app.church_people cp, lateral private.atend_person_phone(cp.person_id) f
   where cp.church_id = v_ch and cp.ended_at is null and f.digits is not null and f.allowed limit 1;
  if v_p1 is null then raise exception 'TESTE COM_RESP_1: sem pessoa com WhatsApp na igreja de teste'; end if;
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, channels, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, 'TESTE retiro', 'Oi {nome}! Retiro.', 'people', array[v_p1], now() + interval '1 day', array['whatsapp','app'], v_uid, v_uid) returning * into b;

  select id into v_camp from app.financial_campaigns where church_id = v_ch and status in ('draft', 'planned', 'active') limit 1;
  if v_camp is null then
    insert into app.financial_campaigns (church_id, name, objective, responsible_person_id, starts_on, status, created_by_user_account_id)
    values (v_ch, 'TESTE campanha', 'teste', v_p1, current_date, 'active', v_uid) returning id into v_camp;
  end if;
  update app.people set birth_date = coalesce(birth_date, date '1980-01-01') where id = v_p1;
  -- T1 formulário; sem permissão é recusado
  v_r := pg_temp.g_como(v_sem, format('select app.atend_com_form_save(%L,%L,%L::jsonb)::text', v_ch, b.id, '{"ativo":true}'));
  if v_r not like 'X:%' then raise exception 'T1 sem permissão passou: %', v_r; end if;
  v_form := jsonb_build_object('ativo', true, 'tipo', 'participar', 'ate', current_date + 30, 'pagamentos', '["pix","dinheiro"]'::jsonb, 'chavePix', 'teste@exemplo.org', 'parcelas', 2,
    'campanhaId', v_camp, 'dados', '["nascimento"]'::jsonb, 'opcoes', '[{"id":"ad","nome":"Adulto","valor":"180","vagas":"2"},{"id":"cr","nome":"Criança","valor":"90"}]'::jsonb,
    'perguntas', '[{"id":"q1","texto":"Precisa de transporte?","tipo":"simnao","obrigatoria":true}]'::jsonb);
  v_r := pg_temp.g_como(v_master, format('select app.atend_com_form_save(%L,%L,%L::jsonb)::text', v_ch, b.id, v_form::text));
  if v_r like 'X:%' then raise exception 'T1 salvar: %', v_r; end if;
  v_res := v_res || ' T1';

  -- T2 a mensagem pede resposta e leva a marca
  update app.atend_auto_sends set created_at = now() - interval '3 days' where church_id = v_ch and person_id = v_p1;
  select * into s from app.atend_settings where church_id = v_ch;
  select * into k from app.atend_channels where id = v_k;
  v_r := private.atend_broadcast_enqueue(b, k, s, v_p1);
  select x.* into m from app.atend_messages x where x.metadata ->> 'comunicado' = b.id::text;
  if v_r <> 'enfileirada' or position('QUERO PARTICIPAR' in m.body) = 0 or m.metadata ->> 'comresp' <> b.id::text then raise exception 'T2: % %', v_r, m.body; end if;
  update app.atend_messages set delivery_status = 'sent' where id = m.id;
  v_res := v_res || ' T2';

  -- T3 "1" pelo WhatsApp com a IA ligada abre a conversa; IA recebe o formulário
  update app.atend_settings set ai_enabled = true where church_id = v_ch;
  update app.atend_channels set ai_enabled = true where id = v_k;
  update app.atend_conversations set status = 'ai' where id = m.conversation_id;
  select phone_digits into v_fone from app.atend_contacts c join app.atend_conversations cv on cv.contact_id = c.id where cv.id = m.conversation_id;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste', 'comresp-t3', 'text', '1', null);
  select * into r from app.com_responses where root_id = b.id;
  if r.status is distinct from 'talking' or not (v_j ->> 'iaPode')::boolean then raise exception 'T3: % %', r.status, v_j; end if;
  if (app.edge_atend_ai_context(m.conversation_id) -> 'inscricao' ->> 'titulo') <> 'TESTE retiro' then raise exception 'T3 contexto da IA'; end if;
  v_res := v_res || ' T3';

  -- T4 parcial aponta o que falta; completo registra e o banco soma
  v_j := app.edge_atend_com_register(m.conversation_id, '{"itens":[{"id":"ad","qtd":2},{"id":"cr","qtd":1}],"confirmar":true}');
  if v_j ->> 'status' <> 'talking' or jsonb_array_length(v_j -> 'faltam') <> 2 then raise exception 'T4 parcial: %', v_j; end if;
  v_j := app.edge_atend_com_register(m.conversation_id, '{"respostas":{"q1":"sim"},"pagamento":"pix","parcelas":2,"confirmar":true}');
  if v_j ->> 'status' <> 'registered' or (v_j ->> 'total')::numeric <> 450 or v_j ->> 'chavePix' <> 'teste@exemplo.org' then raise exception 'T4 completo: %', v_j; end if;
  v_res := v_res || ' T4';

  -- T5 sem vaga vai para a lista de espera
  insert into app.com_responses (church_id, root_id, contact_id, status, channel)
  select v_ch, b.id, c.id, 'talking', 'whatsapp' from app.atend_contacts c where c.church_id = v_ch and c.id <> r.contact_id limit 1 returning id into v_r2;
  if v_r2 is null then
    insert into app.atend_contacts (church_id, phone_digits) values (v_ch, '5500900000001') returning id into v_r2;
    insert into app.com_responses (church_id, root_id, contact_id, status, channel) values (v_ch, b.id, v_r2, 'talking', 'whatsapp') returning id into v_r2;
  end if;
  v_j := private.com_gravar(v_r2, '{"itens":[{"id":"ad","qtd":1}],"respostas":{"q1":"não"},"pagamento":"dinheiro"}', true, null);
  if v_j ->> 'status' <> 'waitlist' then raise exception 'T5: %', v_j; end if;
  v_res := v_res || ' T5';

  -- T6 quadro da equipe; sem permissão é recusado
  v_r := pg_temp.g_como(v_sem, format('select app.atend_com_responses(%L,%L)::text', v_ch, b.id));
  if v_r not like 'X:%' then raise exception 'T6 sem permissão passou'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_com_responses(%L,%L)::text', v_ch, b.id));
  if v_r like 'X:%' or jsonb_array_length(v_r::jsonb -> 'linhas') <> 2 then raise exception 'T6: %', v_r; end if;
  if pg_temp.g_como(v_master, format('select app.atend_com_forms(%L)::text', v_ch))::jsonb -> b.id::text is null then raise exception 'T6 lista'; end if;
  v_res := v_res || ' T6';

  -- T7 inscrição paga criou a conta a receber no nome da pessoa; cancelar baixa o compromisso
  select * into r from app.com_responses where id = r.id;
  if r.commitment_id is null then raise exception 'T7 sem conta a receber'; end if;
  if (select total_amount from app.financial_commitments where id = r.commitment_id) <> 450
     or (select count(*) from app.financial_commitment_installments where commitment_id = r.commitment_id) <> 2 then raise exception 'T7 compromisso errado'; end if;
  v_res := v_res || ' T7';

  -- T8 "sim" durante a conversa não mexe na inscrição; "2" registra que não vai
  if private.com_from_inbound(v_ch, v_k, m.conversation_id, r.contact_id, v_p1, 'sim') is not null then raise exception 'T8 sim repetido'; end if;
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, channels, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, 'TESTE jantar', 'Jantar.', 'people', array[v_p1], now() + interval '1 day', array['whatsapp'], v_uid, v_uid) returning * into b2;
  v_r := pg_temp.g_como(v_master, format('select app.atend_com_form_save(%L,%L,%L::jsonb)::text', v_ch, b2.id, '{"ativo":true}'));
  if v_r like 'X:%' then raise exception 'T8 salvar: %', v_r; end if;
  update app.atend_auto_sends set created_at = now() - interval '3 days' where church_id = v_ch and person_id = v_p1;
  perform private.atend_broadcast_enqueue(b2, k, s, v_p1);
  update app.atend_messages set delivery_status = 'sent', created_at = now() + interval '1 second' where metadata ->> 'comunicado' = b2.id::text;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste', 'comresp-t8', 'text', '2', null);
  if (select status from app.com_responses where root_id = b2.id) is distinct from 'declined' or (v_j ->> 'iaPode')::boolean then raise exception 'T8: %', v_j; end if;
  v_res := v_res || ' T8';

  -- T9 cancelar com motivo (inclui a conta a receber)
  v_r := pg_temp.g_como(v_master, format('select app.atend_com_cancel(%L,%L,%L)::text', v_ch, r.id, 'desistiu'));
  if v_r like 'X:%' then raise exception 'T9 cancelar: %', v_r; end if;
  if (select status from app.financial_commitments where id = r.commitment_id) <> 'cancelled' then raise exception 'T9 compromisso ficou aberto'; end if;
  v_res := v_res || ' T9';

  -- T10 visitante anônimo e usuário comum não chamam a porta da IA nem leem as tabelas
  v_r := pg_temp.g_como(v_master, format('select app.edge_atend_com_register(%L,%L::jsonb)::text', m.conversation_id, '{}'));
  if v_r not like 'X:%' then raise exception 'T10 porta da IA aberta'; end if;
  v_r := pg_temp.g_como(v_master, 'select count(*)::text from app.com_responses');
  if v_r not like 'X:%' then raise exception 'T10 tabela legível'; end if;
  v_res := v_res || ' T10';

  -- T11 quem não está na base: informa os dados e ganha pré-cadastro de visitante; dado já gravado não é sobrescrito
  insert into app.atend_contacts (church_id, phone_digits) values (v_ch, '5500900000077') returning id into v_r2;
  insert into app.com_responses (church_id, root_id, contact_id, status, channel) values (v_ch, b.id, v_r2, 'talking', 'whatsapp') returning id into v_r2;
  v_j := private.com_gravar(v_r2, '{"itens":[{"id":"cr","qtd":1}],"respostas":{"q1":"sim"},"pagamento":"dinheiro"}', true, null);
  if not v_j -> 'faltam' ? 'nome completo' then raise exception 'T11 falta nome: %', v_j; end if;
  v_j := private.com_gravar(v_r2, '{"dados":{"nome":"Zz Teste Inscricao Nova","nascimento":"1990-05-02"}}', true, null);
  if v_j ->> 'status' <> 'registered' then raise exception 'T11: %', v_j; end if;
  select * into r from app.com_responses where id = v_r2;
  if r.person_id is null or r.commitment_id is null
     or (select status from app.church_people where church_id = v_ch and person_id = r.person_id) <> 'visiting' then raise exception 'T11 pré-cadastro'; end if;
  perform private.com_pessoa(v_ch, r.person_id, r.contact_id, '{"nascimento":"2000-01-01"}');
  if (select birth_date from app.people where id = r.person_id) <> date '1990-05-02' then raise exception 'T11 sobrescreveu'; end if;
  v_res := v_res || ' T11';

  -- T12 IA desligada: "1" grava só a confirmação, sem chamar a equipe nem criar conta a receber; no app dá para completar
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, channels, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, 'TESTE cafe', 'Cafe.', 'people', array[v_p1], now() + interval '1 day', array['whatsapp'], v_uid, v_uid) returning * into b2;
  v_r := pg_temp.g_como(v_master, format('select app.atend_com_form_save(%L,%L,%L::jsonb)::text', v_ch, b2.id, '{"ativo":true}'));
  if v_r like 'X:%' then raise exception 'T12 salvar: %', v_r; end if;
  update app.atend_auto_sends set created_at = now() - interval '3 days' where church_id = v_ch and person_id = v_p1;
  perform private.atend_broadcast_enqueue(b2, k, s, v_p1);
  update app.atend_messages set delivery_status = 'sent', created_at = now() + interval '2 seconds' where metadata ->> 'comunicado' = b2.id::text;
  update app.atend_settings set ai_enabled = false where church_id = v_ch;
  update app.atend_conversations set status = 'ai', needs_human = false where id = m.conversation_id;
  v_j := app.edge_atend_inbound(v_k, v_fone, 'Teste', 'comresp-t12', 'text', '1', null);
  select * into r from app.com_responses where root_id = b2.id;
  if r.status is distinct from 'confirmed' or r.commitment_id is not null or (v_j ->> 'iaPode')::boolean then raise exception 'T12: % %', r.status, v_j; end if;
  if (select needs_human from app.atend_conversations where id = m.conversation_id) then raise exception 'T12 chamou a equipe'; end if;
  if not exists (select 1 from app.atend_messages x where x.conversation_id = m.conversation_id and x.body like 'Confirmação registrada%') then raise exception 'T12 sem retorno'; end if;
  v_j := private.com_gravar(r.id, '{}', true, null);
  if v_j ->> 'status' <> 'registered' then raise exception 'T12 completar: %', v_j; end if;
  v_res := v_res || ' T12';

  raise exception 'TESTE COM_RESP_1 CONCLUIDO (nada foi gravado):%', v_res;
end $t$;
