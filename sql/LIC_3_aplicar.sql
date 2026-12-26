-- LIC_3: criar a igreja nova e o 1o Master a partir de uma compra paga. APLICAR (testado em LIC_3_teste_rollback.sql).
begin;
set local lock_timeout = '5s';
alter table private.plat_purchases add column period_months int not null default 1 check (period_months between 1 and 36);

-- modelo dos perfis oferecidos no cadastro (cópia da Demo, só perfis globais)
create table private.plat_tpl_signup as
  select s.profile_id, s.show_in_signup, s.label, s.help_text, s.sort_order, s.asks_gc, s.legacy_code
    from app.access_profile_signup s join app.access_profiles p on p.id = s.profile_id and p.church_id is null
   where s.church_id = 'dec0de00-0000-4000-8000-000000000001';
alter table private.plat_tpl_signup enable row level security;
revoke all on private.plat_tpl_signup from public, anon, authenticated;

-- o que a conta logada pode fazer: há compra paga esperando a igreja?
create function app.v39_compra_status() returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private, auth as $f$
declare v_email text; c record;
begin
  select lower(email) into v_email from auth.users where id = auth.uid() and email_confirmed_at is not null;
  select id, plan_code into c from private.plat_purchases
   where lower(buyer_email) = v_email and status = 'paid' and church_id is null order by created_at limit 1;
  return jsonb_build_object('podeCriar', c.id is not null, 'compraId', c.id, 'plano', c.plan_code,
    'temConta', exists (select 1 from app.user_accounts where auth_user_id = auth.uid()));
end $f$;

create function app.v39_igreja_criar(p jsonb) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private, auth as $f$
declare
  v_au uuid := auth.uid(); v_email text; c private.plat_purchases; ua app.user_accounts;
  v_compra uuid; v_igreja text := btrim(coalesce(p->>'igreja', '')); v_cidade text := btrim(coalesce(p->>'cidade', ''));
  v_uf text := upper(btrim(coalesce(p->>'uf', ''))); v_fuso text := coalesce(nullif(btrim(p->>'fuso'), ''), 'America/Sao_Paulo');
  v_nome text := btrim(coalesce(p->>'nome', '')); v_cpf text; v_user text; v_ch uuid; v_person uuid; v_cua uuid;
  v_master uuid; v_slug text; v_mods text[]; r record;
begin
  select lower(email) into v_email from auth.users where id = v_au and email_confirmed_at is not null;
  if v_email is null then perform app.raise_domain_error('EMAIL_NOT_CONFIRMED', 'Confirme o seu e-mail antes de continuar'); end if;
  perform pg_advisory_xact_lock(hashtextextended('2gather.igreja_criar:' || v_au::text, 0));
  begin v_compra := (p->>'compraId')::uuid; exception when others then v_compra := null; end;
  select * into c from private.plat_purchases where id = v_compra and lower(buyer_email) = v_email for update;
  if c.id is null or c.status <> 'paid' then perform app.raise_domain_error('PURCHASE_NOT_FOUND', 'Não há compra liberada para esta conta'); end if;
  select * into ua from app.user_accounts where auth_user_id = v_au;
  if ua.id is not null and (ua.status <> 'active' or ua.suspended_at is not null or ua.revoked_at is not null) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Conta sem acesso ativo'); end if;
  if c.church_id is not null then   -- uma compra = uma igreja: repetir devolve a mesma
    if c.user_account_id is distinct from ua.id then perform app.raise_domain_error('PURCHASE_NOT_FOUND', 'Não há compra liberada para esta conta'); end if;
    return jsonb_build_object('ok', true, 'igrejaId', c.church_id, 'jaCriada', true);
  end if;

  if length(v_igreja) not between 3 and 120 then perform app.raise_domain_error('CHURCH_NAME_INVALID', 'Informe o nome da igreja (3 a 120 caracteres)'); end if;
  if length(v_cidade) not between 2 and 80 or v_uf !~ '^(AC|AL|AP|AM|BA|CE|DF|ES|GO|MA|MT|MS|MG|PA|PB|PR|PE|PI|RJ|RN|RS|RO|RR|SC|SP|SE|TO)$' then
    perform app.raise_domain_error('CHURCH_ADDRESS_INVALID', 'Informe cidade e UF'); end if;
  if not exists (select 1 from pg_timezone_names where name = v_fuso) then perform app.raise_domain_error('TIMEZONE_INVALID', 'Fuso inválido'); end if;

  select id into v_master from app.access_profiles where code = 'master' and church_id is null and is_active;
  if v_master is null then perform app.raise_domain_error('MASTER_PROFILE_NOT_FOUND', 'Perfil Master não encontrado'); end if;

  if ua.id is null then
    v_cpf := app.normalize_cpf(p->>'cpf'); v_user := app.normalize_username(p->>'usuario');
    if length(v_nome) not between 2 and 120 then perform app.raise_domain_error('PERSON_NAME_REQUIRED', 'Informe o seu nome'); end if;
    if v_cpf is null or not app.is_valid_cpf(v_cpf) then perform app.raise_domain_error('PERSON_CPF_INVALID', 'CPF inválido'); end if;
    if v_user is null or not app.is_valid_username(v_user) then perform app.raise_domain_error('USERNAME_INVALID', 'Nome de usuário inválido'); end if;
    -- CPF já na base única: não vincula sozinho (daria acesso aos dados de outra pessoa/igreja)
    if exists (select 1 from app.people where cpf = v_cpf) then perform app.raise_domain_error('PERSON_CPF_DUPLICATE', 'CPF já cadastrado. Fale com o suporte'); end if;
    if exists (select 1 from app.user_accounts where username = v_user) then perform app.raise_domain_error('USERNAME_IN_USE', 'Nome de usuário já usado'); end if;
  end if;

  v_slug := left(trim(both '-' from regexp_replace(translate(lower(v_igreja), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]+', '-', 'g')), 50)
            || '-' || substr(md5(gen_random_uuid()::text), 1, 6);
  insert into app.churches (name, slug, timezone, legal_address)
  values (v_igreja, v_slug, v_fuso, jsonb_build_object('cidade', v_cidade, 'uf', v_uf)) returning id into v_ch;

  if ua.id is null then
    insert into app.people (full_name, cpf, status) values (v_nome, v_cpf, 'active') returning id into v_person;
    insert into app.user_accounts (auth_user_id, person_id, username, status, activated_at, must_change_password)
    values (v_au, v_person, v_user, 'active', now(), false) returning * into ua;
  end if;
  insert into app.church_people (church_id, person_id, status, started_at, created_by, updated_by)
  values (v_ch, ua.person_id, 'active', current_date, ua.id, ua.id);
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id, approval_notes, created_by, updated_by)
  values (v_ch, ua.id, 'active', now(), now(), ua.id, 'LIC_3: criou a igreja', ua.id, ua.id) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
  values (v_cua, v_master, true, now(), ua.id, 'LIC_3: 1o Master');

  for r in select * from (values
      ('identity.display_name', to_jsonb(v_igreja), 'string'), ('regional.locale', to_jsonb('pt-BR'::text), 'string'),
      ('regional.country_code', to_jsonb('BR'::text), 'string'), ('regional.state_code', to_jsonb(v_uf), 'string'),
      ('regional.city', to_jsonb(v_cidade), 'string'), ('regional.timezone', to_jsonb(v_fuso), 'string'),
      -- cadastro público fica fechado até o Master publicar a política de privacidade
      ('cadastro.public_signup', 'false'::jsonb, 'boolean'), ('config.saved_at', to_jsonb(now()::text), 'string')) as t(k, v, tp)
  loop perform private.v39_cfg_set(v_ch, r.k, r.v, r.tp, ua.id); end loop;
  insert into app.access_profile_signup (church_id, profile_id, show_in_signup, label, help_text, sort_order, asks_gc, legacy_code)
  select v_ch, profile_id, show_in_signup, label, help_text, sort_order, asks_gc, legacy_code from private.plat_tpl_signup;
  insert into app.life_home_settings (church_id) values (v_ch);

  -- licença: módulos do plano + adicionais comprados + base
  select coalesce(array_agg(distinct m), '{}') into v_mods from (
    select module_code m from private.plat_plan_modules where plan_code = c.plan_code
    union select unnest(c.modules) union select 'base') x;
  select v_mods || coalesce(array_agg(requires_code), '{}') into v_mods from private.plat_module_deps
   where module_code = any (v_mods) and not requires_code = any (v_mods);
  insert into private.plat_licenses (church_id, plan_code, status, valid_until, grace_days, updated_by)
  values (v_ch, c.plan_code, 'active', (current_date + make_interval(months => c.period_months))::date, 7, ua.id);
  insert into private.plat_license_modules (church_id, module_code, source)
  select v_ch, m.code, case when exists (select 1 from private.plat_plan_modules pm where pm.plan_code = c.plan_code and pm.module_code = m.code) then 'plan' else 'addon' end
    from private.plat_modules m where m.code = any (v_mods);

  update private.plat_purchases set church_id = v_ch, user_account_id = ua.id, released_at = coalesce(released_at, now()) where id = c.id;
  insert into private.plat_events (actor, church_id, purchase_id, action, detail)
  values (ua.id, v_ch, c.id, 'church_created', jsonb_build_object('plano', c.plan_code, 'modulos', v_mods));
  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (v_ch, ua.id, 'church_created', 'app', 'churches', v_ch::text, 'administrative', 'standard', 'success', 'rpc', jsonb_build_object('compra', c.id));
  return jsonb_build_object('ok', true, 'igrejaId', v_ch, 'slug', v_slug, 'jaCriada', false);
end $f$;

-- painel: liberar compra sem provedor (cortesia ou pagamento por fora), com motivo
create function app.v39_plat_compra_liberar(p_email text, p_plan text, p_modules text[], p_months int, p_reason text) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_plat_need(); v_id uuid; v_email text := lower(btrim(coalesce(p_email, '')));
  v_motivo text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
begin
  if v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then perform app.raise_domain_error('EMAIL_INVALID', 'E-mail inválido'); end if;
  if not exists (select 1 from private.plat_plans where code = p_plan and active) then perform app.raise_domain_error('PLAN_INVALID', 'Plano inválido'); end if;
  if exists (select 1 from unnest(coalesce(p_modules, '{}')) u(c) where u.c is null or not exists (select 1 from private.plat_modules m where m.code = u.c)) then
    perform app.raise_domain_error('MODULE_INVALID', 'Módulo inválido'); end if;
  insert into private.plat_purchases (buyer_email, plan_code, modules, status, amount_cents, method, provider, provider_ref, paid_at, invoice_status, period_months)
  values (v_email, p_plan, coalesce(p_modules, '{}'), 'paid', 0, 'manual', 'manual', gen_random_uuid()::text, now(), 'not_needed', coalesce(p_months, 1))
  returning id into v_id;
  insert into private.plat_events (actor, purchase_id, action, reason) values (v_me, v_id, 'purchase_released', v_motivo);
  return jsonb_build_object('ok', true, 'compraId', v_id);
end $f$;

revoke all on function app.v39_compra_status(), app.v39_igreja_criar(jsonb), app.v39_plat_compra_liberar(text, text, text[], int, text) from public, anon;
grant execute on function app.v39_compra_status(), app.v39_igreja_criar(jsonb), app.v39_plat_compra_liberar(text, text, text[], int, text) to authenticated;

-- a limpeza diária de contas Google sem pedido não pode apagar quem comprou
do $p$ declare d text; n text; begin
  d := pg_get_functiondef('app.v39_limpar_google_orfaos(integer)'::regprocedure);
  n := replace(d, 'for update of u skip locked', 'and not exists (select 1 from private.plat_purchases pp where lower(pp.buyer_email) = lower(u.email) and pp.status in (''pending'',''paid'')) /* LIC_3 */
     for update of u skip locked');
  if n = d then raise exception 'LIC_3: trecho da limpeza nao encontrado'; end if;
  execute n;
end $p$;
commit;
