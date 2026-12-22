-- VAQ_1 · TESTE COM ROLLBACK: cria tudo, testa e termina em erro de propósito (nada fica gravado).
-- VAQ_1: vaquinha do ministério (segregada do Financeiro) e pedido do ministério na aprovação de despesas.
-- A vaquinha NÃO cria movimento, campanha nem compromisso. O pedido é uma despesa normal (pago pela igreja).
-- Rodar antes: VAQ_1_teste_rollback.sql

create table app.v39_vaq (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  title text not null check (length(btrim(title)) > 0),
  description text,
  photo_path text,
  goal numeric(14,2) not null check (goal > 0),
  monthly numeric(14,2) check (monthly > 0),
  starts_on date not null,
  ends_on date not null,
  pix_key text,
  status text not null default 'open' check (status in ('open','reached','cancelled')),
  reached_at timestamptz,
  cancelled_at timestamptz,
  cancel_reason text,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_on >= starts_on)
);
create index v39_vaq_min_idx on app.v39_vaq (ministry_id);

create table app.v39_vaq_lanc (
  id uuid primary key default gen_random_uuid(),
  vaq_id uuid not null references app.v39_vaq(id),
  church_id uuid not null,
  person_id uuid not null references app.people(id),
  amount numeric(14,2) not null check (amount > 0),
  method text not null check (method in ('pix','cash')),
  received_on date not null,
  status text not null default 'posted' check (status in ('posted','reversed')),
  reversal_reason text,
  reversed_at timestamptz,
  reversed_by uuid,
  idem text not null,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  unique (vaq_id, idem)
);

create table app.v39_vaq_pedido (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null,
  ministry_id uuid not null references app.ministries(id),
  expense_id uuid not null unique references app.financial_expenses(id),
  need text not null,
  reason text not null,
  link text,
  person_id uuid,
  created_by uuid not null,
  created_at timestamptz not null default now()
);
create index v39_vaq_pedido_min_idx on app.v39_vaq_pedido (ministry_id);

alter table app.v39_vaq enable row level security;
alter table app.v39_vaq_lanc enable row level security;
alter table app.v39_vaq_pedido enable row level security;
revoke all on app.v39_vaq, app.v39_vaq_lanc, app.v39_vaq_pedido from public, anon, authenticated;

-- líder, auxiliar, coordenador ou quem gerencia ministérios
create function private.v39_vaq_lider(p_church uuid, p_ministry uuid) returns void
language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if private.v39_fin_me() is null or coalesce(private.v39_min_role(p_church, p_ministry), '') not in ('admin','leader')
     or not exists (select 1 from app.ministries where id = p_ministry and church_id = p_church) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o líder do ministério');
  end if;
end $f$;

create function private.v39_vaq_recalc(p_vaq uuid) returns boolean
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v app.v39_vaq%rowtype; v_tot numeric; m record;
begin
  select * into v from app.v39_vaq where id = p_vaq for update;
  if v.status = 'cancelled' then return false; end if;
  select coalesce(sum(amount), 0) into v_tot from app.v39_vaq_lanc where vaq_id = p_vaq and status = 'posted';
  if v_tot >= v.goal and v.status = 'open' then
    update app.v39_vaq set status = 'reached', reached_at = now(), updated_at = now() where id = p_vaq;
    for m in select person_id from app.ministry_memberships where ministry_id = v.ministry_id and status = 'active' loop
      perform private.v39_notify(v.church_id, m.person_id, 'vaquinha', 'Conseguimos! ' || v.title, 'A vaquinha atingiu a meta.', 'ministry_vaquinha', v.ministry_id);
    end loop;
    return true;
  elsif v_tot < v.goal and v.status = 'reached' then
    update app.v39_vaq set status = 'open', reached_at = null, updated_at = now() where id = p_vaq;
  end if;
  return false;
end $f$;

create function app.v39_vaq_painel(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_role text := private.v39_min_role(p_church_id, p_ministry_id); v_lid boolean; v_eu uuid := private.v39_fin_me_person();
begin
  if private.v39_fin_me() is null or v_role is null
     or not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a este ministério');
  end if;
  v_lid := v_role in ('admin','leader');
  return jsonb_build_object(
    'lider', v_lid,
    'membros', (select count(*) from app.ministry_memberships where ministry_id = p_ministry_id and church_id = p_church_id and status = 'active'),
    'vaquinhas', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'titulo', v.title, 'descricao', v.description, 'foto', v.photo_path, 'meta', v.goal, 'mensal', v.monthly,
        'inicio', v.starts_on, 'fim', v.ends_on, 'pix', v.pix_key, 'status', v.status, 'motivo', v.cancel_reason,
        'recebido', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted'), 0),
        'meu', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted' and l.person_id = v_eu), 0),
        'pessoas', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('pessoaId', p.id, 'nome', p.full_name,
              'total', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted' and l.person_id = p.id), 0)) order by p.full_name)
            from app.people p where p.id in (
              select person_id from app.ministry_memberships where ministry_id = v.ministry_id and status = 'active'
              union select person_id from app.v39_vaq_lanc where vaq_id = v.id)), '[]'::jsonb) end,
        'lancamentos', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'nome', p.full_name, 'valor', l.amount,
              'forma', l.method, 'data', l.received_on, 'status', l.status, 'motivo', l.reversal_reason) order by l.created_at desc)
            from app.v39_vaq_lanc l join app.people p on p.id = l.person_id where l.vaq_id = v.id), '[]'::jsonb) end
      ) order by (v.status = 'open') desc, v.created_at desc)
      from app.v39_vaq v where v.church_id = p_church_id and v.ministry_id = p_ministry_id and (v_lid or v.status <> 'cancelled')), '[]'::jsonb),
    'pedidos', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'oQue', q.need, 'porque', q.reason, 'link', q.link,
        'valor', e.requested_amount, 'aprovado', e.approved_amount, 'status', e.status,
        'motivo', coalesce(case e.status when 'rejected' then e.rejection_reason when 'correction_requested' then e.correction_reason when 'cancelled' then e.cancellation_reason end, ''),
        'data', q.created_at) order by q.created_at desc)
      from app.v39_vaq_pedido q join app.financial_expenses e on e.id = q.expense_id
      where q.church_id = p_church_id and q.ministry_id = p_ministry_id), '[]'::jsonb) else '[]'::jsonb end);
end $f$;

create function app.v39_vaq_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_id uuid := private.v39_fin_uuid(p, 'id'); v_min uuid := private.v39_fin_uuid(p, 'ministerioId'); v_me uuid := private.v39_fin_me();
  v_tit text := left(btrim(coalesce(p->>'titulo', '')), 120); v_meta numeric; v_mes numeric; v_ini date; v_fim date; v_foto text := nullif(p->>'foto', ''); m record;
begin
  if v_id is not null then select ministry_id into v_min from app.v39_vaq where id = v_id and church_id = p_church_id and status <> 'cancelled'; end if;
  perform private.v39_vaq_lider(p_church_id, v_min);
  if v_tit = '' then perform app.raise_domain_error('VAQ_DATA', 'Escreva o objetivo'); end if;
  begin
    v_meta := round((p->>'meta')::numeric, 2); v_mes := round(nullif(p->>'mensal', '')::numeric, 2);
    v_ini := (p->>'inicio')::date; v_fim := (p->>'fim')::date;
  exception when others then perform app.raise_domain_error('VAQ_DATA', 'Confira os valores e as datas'); end;
  if coalesce(v_meta, 0) <= 0 then perform app.raise_domain_error('VAQ_DATA', 'Informe o valor total'); end if;
  if v_ini is null or v_fim is null or v_fim < v_ini then perform app.raise_domain_error('VAQ_DATA', 'Confira as datas de começo e fim'); end if;
  if v_foto is not null and v_foto not like p_church_id::text || '/ministerios/' || v_min::text || '/vaq-%' then
    perform app.raise_domain_error('VAQ_DATA', 'Foto inválida'); end if;
  if v_id is null then
    insert into app.v39_vaq (church_id, ministry_id, title, description, photo_path, goal, monthly, starts_on, ends_on, pix_key, created_by)
    values (p_church_id, v_min, v_tit, nullif(left(btrim(p->>'descricao'), 600), ''), v_foto, v_meta, v_mes, v_ini, v_fim, nullif(left(btrim(p->>'pix'), 140), ''), v_me)
    returning id into v_id;
    for m in select person_id from app.ministry_memberships where ministry_id = v_min and status = 'active' loop
      perform private.v39_notify(p_church_id, m.person_id, 'vaquinha', 'Nova vaquinha: ' || v_tit, 'Veja os detalhes no seu ministério.', 'ministry_vaquinha', v_min);
    end loop;
  else
    update app.v39_vaq set title = v_tit, description = nullif(left(btrim(p->>'descricao'), 600), ''), photo_path = coalesce(v_foto, photo_path),
      goal = v_meta, monthly = v_mes, starts_on = v_ini, ends_on = v_fim, pix_key = nullif(left(btrim(p->>'pix'), 140), ''), updated_at = now() where id = v_id;
    perform private.v39_vaq_recalc(v_id);
  end if;
  return jsonb_build_object('id', v_id);
end $f$;

create function app.v39_vaq_baixa(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v app.v39_vaq%rowtype; v_pes uuid := private.v39_fin_uuid(p, 'pessoaId'); v_val numeric; v_dt date; v_forma text := p->>'forma'; v_key text := nullif(p->>'chave', '');
begin
  select * into v from app.v39_vaq where id = private.v39_fin_uuid(p, 'vaqId') and church_id = p_church_id for update;
  perform private.v39_vaq_lider(p_church_id, v.ministry_id);
  if v.status = 'cancelled' then perform app.raise_domain_error('VAQ_CLOSED', 'Esta vaquinha foi cancelada'); end if;
  if v_pes is null or not exists (
       select 1 from app.ministry_memberships where ministry_id = v.ministry_id and person_id = v_pes and status = 'active'
       union all select 1 from app.church_people where church_id = p_church_id and person_id = v_pes) then
    perform app.raise_domain_error('VAQ_DATA', 'Escolha a pessoa'); end if;
  begin v_val := round((p->>'valor')::numeric, 2); v_dt := coalesce((p->>'data')::date, current_date);
  exception when others then perform app.raise_domain_error('VAQ_DATA', 'Confira o valor e a data'); end;
  if coalesce(v_val, 0) <= 0 then perform app.raise_domain_error('VAQ_DATA', 'Informe o valor recebido'); end if;
  if v_dt > current_date then perform app.raise_domain_error('VAQ_DATA', 'A data não pode ser no futuro'); end if;
  if v_forma is null or v_forma not in ('pix','cash') then perform app.raise_domain_error('VAQ_DATA', 'Escolha PIX ou Dinheiro'); end if;
  if v_key is null then perform app.raise_domain_error('VAQ_DATA', 'Tente de novo'); end if;
  insert into app.v39_vaq_lanc (vaq_id, church_id, person_id, amount, method, received_on, idem, created_by)
  values (v.id, p_church_id, v_pes, v_val, v_forma, v_dt, v_key, private.v39_fin_me()) on conflict (vaq_id, idem) do nothing;
  return jsonb_build_object('atingiu', private.v39_vaq_recalc(v.id));
end $f$;

create function app.v39_vaq_estorno(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare l record; v_motivo text;
begin
  select x.id, x.vaq_id, v.ministry_id into l from app.v39_vaq_lanc x join app.v39_vaq v on v.id = x.vaq_id
   where x.id = p_id and x.church_id = p_church_id and x.status = 'posted' for update of x;
  perform private.v39_vaq_lider(p_church_id, l.ministry_id);
  v_motivo := private.v39_fin_reason(p_reason);
  update app.v39_vaq_lanc set status = 'reversed', reversal_reason = v_motivo, reversed_at = now(), reversed_by = private.v39_fin_me() where id = l.id;
  perform private.v39_vaq_recalc(l.vaq_id);
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_vaq_cancelar(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v app.v39_vaq%rowtype;
begin
  select * into v from app.v39_vaq where id = p_id and church_id = p_church_id and status <> 'cancelled' for update;
  perform private.v39_vaq_lider(p_church_id, v.ministry_id);
  if exists (select 1 from app.v39_vaq_lanc where vaq_id = p_id and status = 'posted') then
    perform app.raise_domain_error('VAQ_HAS_MONEY', 'Já há valores recebidos: desfaça (devolva) antes de cancelar'); end if;
  update app.v39_vaq set status = 'cancelled', cancelled_at = now(), cancel_reason = private.v39_fin_reason(p_reason), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $f$;

create function app.v39_vaq_pedido_enviar(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_id uuid := private.v39_fin_uuid(p, 'id'); v_min uuid := private.v39_fin_uuid(p, 'ministerioId'); v_me uuid := private.v39_fin_me();
  v_need text := left(btrim(coalesce(p->>'oQue', '')), 200); v_why text := left(btrim(coalesce(p->>'porque', '')), 1000);
  v_link text := nullif(left(btrim(coalesce(p->>'link', '')), 500), ''); v_val numeric; v_exp uuid; v_st text; v_cat uuid; v_nome text; v_desc text; v_obs text;
  v_key text := 'vaqped:' || nullif(p->>'chave', '');
begin
  if v_id is not null then select ministry_id, expense_id into v_min, v_exp from app.v39_vaq_pedido where id = v_id and church_id = p_church_id; end if;
  perform private.v39_vaq_lider(p_church_id, v_min);
  if v_need = '' or v_why = '' then perform app.raise_domain_error('VAQ_DATA', 'Diga o que precisa e por quê'); end if;
  begin v_val := round((p->>'valor')::numeric, 2); exception when others then v_val := null; end;
  if coalesce(v_val, 0) <= 0 then perform app.raise_domain_error('VAQ_DATA', 'Informe o valor'); end if;
  if v_link is not null and v_link !~* '^https?://' then perform app.raise_domain_error('VAQ_DATA', 'O link deve começar com http:// ou https://'); end if;
  select name into v_nome from app.ministries where id = v_min;
  v_desc := left('Ministério ' || v_nome || ': ' || v_need, 300);
  v_obs := 'Pedido de ministério' || E'\nJustificativa: ' || v_why || coalesce(E'\nLink: ' || v_link, '');
  if v_id is null then
    if v_key is null then perform app.raise_domain_error('VAQ_DATA', 'Tente de novo'); end if;
    select q.id into v_id from app.financial_expenses e join app.v39_vaq_pedido q on q.expense_id = e.id
     where e.church_id = p_church_id and e.idempotency_key = v_key;
    if v_id is not null then return jsonb_build_object('id', v_id); end if;
    select id into v_cat from app.financial_categories where church_id is null and code = 'operational_expense';
    insert into app.financial_expenses (id, church_id, category_id, description, competence_date, requested_amount, source_module, status,
       idempotency_key, notes, created_at, updated_at, created_by_user_account_id, updated_by_user_account_id)
    values (gen_random_uuid(), p_church_id, v_cat, v_desc, current_date, v_val, 'ministerio', 'draft', v_key, v_obs, now(), now(), v_me, v_me)
    returning id into v_exp;
    insert into app.v39_vaq_pedido (church_id, ministry_id, expense_id, need, reason, link, person_id, created_by)
    values (p_church_id, v_min, v_exp, v_need, v_why, v_link, private.v39_fin_me_person(), v_me) returning id into v_id;
    perform private.v39_fin_exp_log(p_church_id, v_exp, 'vaq_pedido', null, 'draft', null, p);
  else
    select status into v_st from app.financial_expenses where id = v_exp for update;
    if v_st <> 'correction_requested' then perform app.raise_domain_error('VAQ_CLOSED', 'Este pedido não está para ajuste'); end if;
    update app.financial_expenses set description = v_desc, notes = v_obs, requested_amount = v_val, updated_at = now(), updated_by_user_account_id = v_me where id = v_exp;
    -- quem reenviou passa a ser o solicitante: ninguém decide o próprio pedido (submitted_by)
    update app.v39_vaq_pedido set need = v_need, reason = v_why, link = v_link, person_id = private.v39_fin_me_person() where id = v_id;
  end if;
  perform app.submit_financial_expense(v_exp, v_me);
  return jsonb_build_object('id', v_id);
end $f$;

create function app.v39_vaq_pedido_cancelar(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare q app.v39_vaq_pedido%rowtype; v_st text; v_motivo text; v_me uuid := private.v39_fin_me();
begin
  select * into q from app.v39_vaq_pedido where id = p_id and church_id = p_church_id;
  perform private.v39_vaq_lider(p_church_id, q.ministry_id);
  select status into v_st from app.financial_expenses where id = q.expense_id for update;
  if v_st not in ('draft','pending_approval','correction_requested') then
    perform app.raise_domain_error('VAQ_CLOSED', 'Pedido já decidido: fale com a Tesouraria'); end if;
  v_motivo := private.v39_fin_reason(p_reason);
  update app.financial_expenses set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = v_motivo,
    updated_at = now(), updated_by_user_account_id = v_me where id = q.expense_id;
  perform private.v39_fin_exp_log(p_church_id, q.expense_id, 'vaq_cancel', v_st, 'cancelled', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$;

-- avisa o líder quando a despesa do pedido muda de situação (nunca impede a decisão)
create function private.v39_vaq_pedido_avisar() returns trigger
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare q app.v39_vaq_pedido%rowtype; v_tit text; v_txt text;
begin
  select * into q from app.v39_vaq_pedido where expense_id = new.id;
  if q.id is null or q.person_id is null then return new; end if;
  v_tit := case new.status when 'approved' then 'Pedido aprovado: pode seguir' when 'rejected' then 'Pedido recusado'
             when 'correction_requested' then 'Pedido precisa de ajuste' when 'paid' then 'Pedido pago' end;
  if v_tit is null then return new; end if;
  v_txt := q.need || coalesce(' · ' || case new.status when 'rejected' then new.rejection_reason when 'correction_requested' then new.correction_reason end, '');
  begin
    perform private.v39_notify(q.church_id, q.person_id, 'pedido_ministerio', v_tit, v_txt, 'ministry_vaquinha', q.ministry_id, '{}'::jsonb, 'high');
  exception when others then null; end;
  return new;
end $f$;
create trigger v39_vaq_pedido_avisar after update of status on app.financial_expenses
  for each row when (old.status is distinct from new.status) execute function private.v39_vaq_pedido_avisar();

-- foto da vaquinha: mesma pasta do ministério, só o líder envia
do $m$
declare v_def text := pg_get_functiondef('app.v39_min_media_can_write(text)'::regprocedure);
begin
  if position('(logo|faixa)' in v_def) = 0 then raise exception 'v39_min_media_can_write mudou: revisar'; end if;
  execute replace(v_def, '(logo|faixa)', '(logo|faixa|vaq)');
end $m$;

revoke all on function private.v39_vaq_lider(uuid,uuid), private.v39_vaq_recalc(uuid), private.v39_vaq_pedido_avisar() from public, anon, authenticated;
revoke all on function app.v39_vaq_painel(uuid,uuid), app.v39_vaq_save(uuid,jsonb), app.v39_vaq_baixa(uuid,jsonb), app.v39_vaq_estorno(uuid,uuid,text),
  app.v39_vaq_cancelar(uuid,uuid,text), app.v39_vaq_pedido_enviar(uuid,jsonb), app.v39_vaq_pedido_cancelar(uuid,uuid,text) from public, anon;
grant execute on function app.v39_vaq_painel(uuid,uuid), app.v39_vaq_save(uuid,jsonb), app.v39_vaq_baixa(uuid,jsonb), app.v39_vaq_estorno(uuid,uuid,text),
  app.v39_vaq_cancelar(uuid,uuid,text), app.v39_vaq_pedido_enviar(uuid,jsonb), app.v39_vaq_pedido_cancelar(uuid,uuid,text) to authenticated;

-- ───────── TESTE (Igreja Demonstração; desfeito pelo raise no final) ─────────
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; mi uuid := 'e4737807-572d-4903-985c-1e85ef1602bb';   -- Voluntários
  lid uuid := '93d0a138-871e-46d2-ba10-aca286851114'; vol uuid := 'edc3ab82-90c4-448e-a980-ea379c35a976';
  fora uuid := '04a30e55-0fe1-4226-b50d-c162b78159fc'; mst uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  pes_vol uuid := '799a48c2-cfe1-434c-8899-c31148781495';
  r jsonb; v uuid; l uuid; q uuid; q2 uuid; e uuid; n int; antes text; depois text; ok text := '';
begin
  select (select count(*) from app.financial_movements)||'/'||(select count(*) from app.financial_campaigns)||'/'||(select count(*) from app.financial_commitments) into antes;

  perform set_config('request.jwt.claims', json_build_object('sub', fora, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', fora::text, true);
  set local role authenticated;
  begin perform app.v39_vaq_painel(c, mi); raise exception 'FALHOU T1'; exception when others then if sqlerrm like 'FALHOU%' then raise; end if; ok := ok||'T1 fora bloqueado; '; end;
  begin perform 1 from app.v39_vaq; raise exception 'FALHOU T16'; exception when insufficient_privilege then ok := ok||'T16 tabela fechada; '; end;

  perform set_config('request.jwt.claims', json_build_object('sub', vol, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', vol::text, true);
  begin perform app.v39_vaq_save(c, jsonb_build_object('ministerioId', mi, 'titulo', 'x', 'meta', 10, 'inicio', current_date, 'fim', current_date)); raise exception 'FALHOU T2';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; ok := ok||'T2 voluntario nao cria; '; end;

  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  v := (app.v39_vaq_save(c, jsonb_build_object('ministerioId', mi, 'titulo', 'Vaquinha teste', 'meta', 300, 'mensal', 50, 'inicio', current_date, 'fim', current_date + 90))->>'id')::uuid;
  perform app.v39_vaq_baixa(c, jsonb_build_object('vaqId', v, 'pessoaId', pes_vol, 'valor', 100, 'forma', 'pix', 'chave', 'k1'));
  perform app.v39_vaq_baixa(c, jsonb_build_object('vaqId', v, 'pessoaId', pes_vol, 'valor', 100, 'forma', 'pix', 'chave', 'k1'));
  r := app.v39_vaq_painel(c, mi);
  if (r->'vaquinhas'->0->>'recebido')::numeric <> 100 then raise exception 'FALHOU T4 %', r->'vaquinhas'->0->>'recebido'; end if;
  ok := ok||'T3-4 cria, baixa sem duplicar; ';

  perform set_config('request.jwt.claims', json_build_object('sub', vol, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', vol::text, true);
  r := app.v39_vaq_painel(c, mi);
  if (r->>'lider')::boolean or (r->'vaquinhas'->0->>'meu')::numeric <> 100 or r->'vaquinhas'->0->>'pessoas' is not null
     or r->'vaquinhas'->0->>'lancamentos' is not null or jsonb_array_length(r->'pedidos') <> 0 then raise exception 'FALHOU T5 %', r; end if;
  ok := ok||'T5 membro ve so total e o seu; ';

  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  r := app.v39_vaq_baixa(c, jsonb_build_object('vaqId', v, 'pessoaId', pes_vol, 'valor', 200, 'forma', 'cash', 'chave', 'k2'));
  if not (r->>'atingiu')::boolean then raise exception 'FALHOU T6'; end if;
  r := app.v39_vaq_painel(c, mi);
  if r->'vaquinhas'->0->>'status' <> 'reached' then raise exception 'FALHOU T6 status'; end if;
  select (x->>'id')::uuid into l from jsonb_array_elements(r->'vaquinhas'->0->'lancamentos') x where (x->>'valor')::numeric = 200;
  perform app.v39_vaq_estorno(c, l, 'lancado errado');
  if app.v39_vaq_painel(c, mi)->'vaquinhas'->0->>'status' <> 'open' then raise exception 'FALHOU T7'; end if;
  begin perform app.v39_vaq_cancelar(c, v, 'teste cancelar'); raise exception 'FALHOU T8';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  ok := ok||'T6-8 meta, estorno reabre, nao cancela com dinheiro; ';
  reset role;
  select (select count(*) from app.financial_movements)||'/'||(select count(*) from app.financial_campaigns)||'/'||(select count(*) from app.financial_commitments) into depois;
  if antes <> depois then raise exception 'FALHOU T9 % %', antes, depois; end if;
  ok := ok||'T9 financeiro intacto; ';

  set local role authenticated;
  q := (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', '2 microfones', 'porque', 'os atuais falham', 'link', 'https://exemplo.com/mic', 'valor', 780, 'chave', 'p1'))->>'id')::uuid;
  if (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', '2 microfones', 'porque', 'x', 'valor', 780, 'chave', 'p1'))->>'id')::uuid <> q then raise exception 'FALHOU T10 duplicou'; end if;
  reset role; select expense_id into e from app.v39_vaq_pedido where id = q; set local role authenticated;
  begin perform app.v39_fin_expense_decide(c, e, 'approve', null, null); raise exception 'FALHOU T11';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;

  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
  r := app.v39_fin_expenses(c, 'todas');
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = e::text and x->>'status' = 'pending_approval' and x->>'obs' like 'Pedido de%exemplo.com/mic%') then raise exception 'FALHOU T10 lista'; end if;
  perform app.v39_fin_expense_decide(c, e, 'approve', null, null);
  reset role;
  select count(*) into n from app.notifications where notification_type = 'pedido_ministerio' and title like 'Pedido aprovado%';
  if n < 1 then raise exception 'FALHOU T11 aviso'; end if;
  ok := ok||'T10-11 pedido na fila, pastor aprova, lider avisado; ';

  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true); set local role authenticated;
  if app.v39_vaq_painel(c, mi)->'pedidos'->0->>'status' <> 'approved' then raise exception 'FALHOU T11 status'; end if;
  begin perform app.v39_vaq_pedido_cancelar(c, q, 'desisti agora'); raise exception 'FALHOU T14a'; exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  q2 := (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', 'cadeiras', 'porque', 'quebraram', 'valor', 100, 'chave', 'p2'))->>'id')::uuid;
  reset role; select expense_id into e from app.v39_vaq_pedido where id = q2;
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true); set local role authenticated;
  perform app.v39_fin_expense_decide(c, e, 'correct', null, 'mande outro orcamento');
  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  perform app.v39_vaq_pedido_enviar(c, jsonb_build_object('id', q2, 'oQue', 'cadeiras', 'porque', 'quebraram', 'valor', 90));
  perform set_config('request.jwt.claims', json_build_object('sub', mst, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', mst::text, true);
  perform app.v39_fin_expense_decide(c, e, 'reject', null, 'sem verba este mes');
  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  r := app.v39_vaq_painel(c, mi)->'pedidos';
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'status' = 'rejected' and x->>'motivo' = 'sem verba este mes') then raise exception 'FALHOU T12 %', r; end if;
  ok := ok||'T12-13 ajuste, reenvio e recusa; ';
  q2 := (app.v39_vaq_pedido_enviar(c, jsonb_build_object('ministerioId', mi, 'oQue', 'tinta', 'porque', 'pintar', 'valor', 50, 'chave', 'p3'))->>'id')::uuid;
  perform app.v39_vaq_pedido_cancelar(c, q2, 'nao preciso mais');
  ok := ok||'T14 cancela pendente e nao cancela aprovado; ';
  if not app.v39_min_media_can_write(c::text||'/ministerios/'||mi::text||'/vaq-1700000000000.jpg') then raise exception 'FALHOU T15 lider'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', vol, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', vol::text, true);
  if app.v39_min_media_can_write(c::text||'/ministerios/'||mi::text||'/vaq-1700000000000.jpg') then raise exception 'FALHOU T15 vol'; end if;
  ok := ok||'T15 foto so do lider';
  reset role;
  raise exception 'TESTE VAQ_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
