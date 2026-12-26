-- LIC_1: licença por igreja, módulos vendidos, compras e painel da plataforma.
-- Não altera nenhuma função existente: a trava de fato é a LIC_2.
-- TESTE: termina com erro proposital e não grava nada.
do $t$
declare v_ch uuid; v_cua uuid; v_ua uuid; v_auth uuid; j jsonb; v_ok int := 0;
begin
set local lock_timeout = '5s';

create table private.plat_admins (
  user_account_id uuid primary key references app.user_accounts(id),
  active boolean not null default true,
  note text,
  created_at timestamptz not null default now());

create table private.plat_modules (
  code text primary key, name text not null, sort int not null, is_base boolean not null default false);
create table private.plat_module_deps (
  module_code text not null references private.plat_modules(code),
  requires_code text not null references private.plat_modules(code),
  primary key (module_code, requires_code));
create table private.plat_module_map (
  perm_module text primary key, module_code text not null references private.plat_modules(code));
create table private.plat_plans (
  code text primary key, name text not null, price_cents int check (price_cents >= 0),
  active boolean not null default true);
create table private.plat_plan_modules (
  plan_code text not null references private.plat_plans(code),
  module_code text not null references private.plat_modules(code),
  primary key (plan_code, module_code));

create table private.plat_licenses (
  church_id uuid primary key references app.churches(id),
  plan_code text references private.plat_plans(code),
  status text not null check (status in ('trial','active','courtesy','read_only','blocked','canceled')),
  valid_until date,
  grace_days int not null default 0 check (grace_days >= 0),
  read_only_days int check (read_only_days >= 0),   -- null: nunca bloqueia sozinho
  updated_at timestamptz not null default now(),
  updated_by uuid references app.user_accounts(id),
  created_at timestamptz not null default now());
create table private.plat_license_modules (
  church_id uuid not null references private.plat_licenses(church_id),
  module_code text not null references private.plat_modules(code),
  enabled boolean not null default true,
  source text not null check (source in ('plan','addon','trial','courtesy')),
  valid_until date,
  updated_at timestamptz not null default now(),
  primary key (church_id, module_code));

create table private.plat_purchases (
  id uuid primary key default gen_random_uuid(),
  user_account_id uuid references app.user_accounts(id),
  buyer_email text not null,
  church_id uuid references app.churches(id),
  plan_code text references private.plat_plans(code),
  modules text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending','paid','failed','refunded','canceled')),
  amount_cents int not null check (amount_cents >= 0),
  method text,
  provider text not null,
  provider_ref text not null,
  due_date date, paid_at timestamptz, released_at timestamptz,
  invoice_status text not null default 'pending' check (invoice_status in ('pending','issued','canceled','not_needed')),
  created_at timestamptz not null default now(),
  unique (provider, provider_ref));
create index plat_purchases_church_idx on private.plat_purchases (church_id);

create table private.plat_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid references app.user_accounts(id),
  church_id uuid references app.churches(id),
  purchase_id uuid references private.plat_purchases(id),
  action text not null, reason text, detail jsonb not null default '{}');
create index plat_events_church_idx on private.plat_events (church_id, at desc);

create function private.plat_events_imutavel() returns trigger language plpgsql set search_path = pg_catalog as $f$
begin raise exception 'PLAT_EVENTS_IMMUTABLE'; end $f$;
create trigger plat_events_imutavel before update or delete on private.plat_events
  for each row execute function private.plat_events_imutavel();

declare t text; begin
  foreach t in array array['plat_admins','plat_modules','plat_module_deps','plat_module_map','plat_plans',
    'plat_plan_modules','plat_licenses','plat_license_modules','plat_purchases','plat_events'] loop
    execute format('alter table private.%I enable row level security', t);
    execute format('revoke all on private.%I from public, anon, authenticated', t);
  end loop;
end;

insert into private.plat_modules (code, name, sort, is_base) values
  ('base','Base',10,true), ('gcs','GCs e Lar de Vida',20,false), ('ministries','Ministérios e escalas',30,false),
  ('kids','Kids',40,false), ('financial','Financeiro',50,false), ('institute','Instituto, Mercado e Farmácia',60,false),
  ('training','Treinamentos',70,false), ('whatsapp','Mensagens no WhatsApp',80,false), ('planning','Planejamento',90,false);
insert into private.plat_module_deps values ('kids','ministries');
-- módulo da permissão (app.permissions.module_code) -> módulo vendido. Sem linha aqui: não é controlado.
insert into private.plat_module_map (perm_module, module_code) values
  ('gcs','gcs'), ('life_home','gcs'), ('ministries','ministries'), ('kids','kids'), ('financial','financial'),
  ('institute','institute'), ('pharmacy','institute'), ('solidarity_inventory','institute'), ('solidarity_market','institute'),
  ('general_meetings','training'), ('atendimento','whatsapp'), ('planning','planning'),
  ('people','base'), ('access','base'), ('security','base'), ('audit','base'), ('auth','base'), ('files','base'),
  ('reports','base'), ('privacy','base'), ('events','base'), ('worship','base'), ('communication','base'), ('pastoral','base');
insert into private.plat_plans (code, name) values ('essencial','Essencial'), ('completo','Completo');
insert into private.plat_plan_modules select 'essencial', 'base';
insert into private.plat_plan_modules select 'completo', code from private.plat_modules;

create function private.v39_lic_estado(p_church_id uuid) returns text
language sql stable security definer set search_path = pg_catalog, private as $f$
  select coalesce((select case
      when l.status in ('read_only','blocked','canceled') then
           case l.status when 'read_only' then 'somente_leitura' when 'blocked' then 'bloqueada' else 'cancelada' end
      when l.valid_until is null or l.valid_until >= current_date then
           case l.status when 'trial' then 'teste' when 'courtesy' then 'cortesia' else 'ativa' end
      when current_date <= l.valid_until + l.grace_days then 'carencia'
      when l.read_only_days is not null and current_date > l.valid_until + l.grace_days + l.read_only_days then 'bloqueada'
      else 'somente_leitura' end
    from private.plat_licenses l where l.church_id = p_church_id), 'sem_licenca')
$f$;

create function private.v39_lic_modulo(p_church_id uuid, p_module text) returns boolean
language sql stable security definer set search_path = pg_catalog, private as $f$
  with e as (select private.v39_lic_estado(p_church_id) s),
  ligado as (select m.code from private.plat_modules m
              where m.is_base or exists (select 1 from private.plat_license_modules x
                 where x.church_id = p_church_id and x.module_code = m.code and x.enabled
                   and (x.valid_until is null or x.valid_until >= current_date)))
  select case
    when e.s = 'sem_licenca' then true      -- igreja anterior à venda: segue como hoje
    when e.s in ('bloqueada','cancelada') then false
    else p_module in (select code from ligado)
         and not exists (select 1 from private.plat_module_deps d
                          where d.module_code = p_module and d.requires_code not in (select code from ligado))
  end from e
$f$;

-- ponto de ligação da trava (LIC_2): recebe o module_code da permissão
create function private.v39_lic_permite(p_church_id uuid, p_perm_module text) returns boolean
language sql stable security definer set search_path = pg_catalog, private as $f$
  select coalesce((select private.v39_lic_modulo(p_church_id, m.module_code)
                     from private.plat_module_map m where m.perm_module = p_perm_module), true)
$f$;

create function private.v39_lic_escrita(p_church_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, private as $f$
  select private.v39_lic_estado(p_church_id) in ('sem_licenca','teste','cortesia','ativa','carencia')
$f$;

-- administrador da plataforma: conta ativa, na lista e com verificação em 2 etapas
create function private.v39_plat_need() returns uuid
language plpgsql stable security definer set search_path = pg_catalog, private, app, auth as $f$
declare v_me uuid := private.v39_fin_me();
begin
  if v_me is null or not exists (select 1 from private.plat_admins a where a.user_account_id = v_me and a.active) then
    perform app.raise_domain_error('NOT_PLATFORM_ADMIN', 'Acesso restrito ao administrador da plataforma');
  end if;
  if coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then
    perform app.raise_domain_error('MFA_REQUIRED', 'Entre com a verificação em 2 etapas');
  end if;
  return v_me;
end $f$;

create function app.v39_minha_licenca(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  if not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  return jsonb_build_object(
    'estado', private.v39_lic_estado(p_church_id),
    'escrita', private.v39_lic_escrita(p_church_id),
    'modulos', (select jsonb_agg(m.code order by m.sort) from private.plat_modules m where private.v39_lic_modulo(p_church_id, m.code)),
    'valeAte', case when private.has_active_profile_in_church(p_church_id, array['master'])
                    then (select valid_until from private.plat_licenses where church_id = p_church_id) end);
end $f$;

-- painel: só números da igreja, nenhum dado de membro ou financeiro
create function app.v39_plat_licencas() returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  perform private.v39_plat_need();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'igrejaId', c.id, 'igreja', c.name, 'desde', c.created_at, 'plano', l.plan_code,
      'estado', private.v39_lic_estado(c.id), 'valeAte', l.valid_until,
      'modulos', (select jsonb_agg(m.code order by m.sort) from private.plat_modules m where private.v39_lic_modulo(c.id, m.code)),
      'usuarios', (select count(*) from app.church_user_access a where a.church_id = c.id and a.status = 'active' and (a.ended_at is null or a.ended_at > now()))
    ) order by c.name)
    from app.churches c left join private.plat_licenses l on l.church_id = c.id where c.status = 'active'), '[]'::jsonb);
end $f$;

create function app.v39_plat_licenca_salvar(p_church_id uuid, p_plan text, p_status text, p_valid_until date,
  p_grace_days int, p_read_only_days int, p_modules text[], p_reason text) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := private.v39_plat_need(); v_mods text[] := coalesce(p_modules, '{}'); v_antes jsonb;
  v_motivo text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
begin
  if v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if not exists (select 1 from app.churches where id = p_church_id) then
    perform app.raise_domain_error('CHURCH_NOT_FOUND', 'Igreja não encontrada'); end if;
  if p_status is null or p_status not in ('trial','active','courtesy','read_only','blocked','canceled') then
    perform app.raise_domain_error('STATUS_INVALID', 'Situação inválida'); end if;
  if exists (select 1 from unnest(v_mods) u(c) where u.c is null or not exists (select 1 from private.plat_modules m where m.code = u.c)) then
    perform app.raise_domain_error('MODULE_INVALID', 'Módulo inválido'); end if;
  if exists (select 1 from private.plat_module_deps d where d.module_code = any (v_mods) and not d.requires_code = any (v_mods)) then
    perform app.raise_domain_error('MODULE_DEPENDENCY', 'Kids precisa de Ministérios e escalas'); end if;

  select jsonb_build_object('licenca', to_jsonb(l), 'modulos',
           (select jsonb_agg(x.module_code order by x.module_code) from private.plat_license_modules x where x.church_id = p_church_id and x.enabled))
    into v_antes from private.plat_licenses l where l.church_id = p_church_id;

  insert into private.plat_licenses as l (church_id, plan_code, status, valid_until, grace_days, read_only_days, updated_by)
  values (p_church_id, p_plan, p_status, p_valid_until, coalesce(p_grace_days, 0), p_read_only_days, v_me)
  on conflict (church_id) do update set plan_code = excluded.plan_code, status = excluded.status,
    valid_until = excluded.valid_until, grace_days = excluded.grace_days, read_only_days = excluded.read_only_days,
    updated_by = v_me, updated_at = now();

  -- nada é apagado: o que sai fica desligado
  update private.plat_license_modules set enabled = false, updated_at = now()
   where church_id = p_church_id and enabled and not module_code = any (v_mods);
  insert into private.plat_license_modules (church_id, module_code, enabled, source)
  select p_church_id, u.c, true, case p_status when 'trial' then 'trial' when 'courtesy' then 'courtesy' else 'addon' end
    from (select distinct c from unnest(v_mods) z(c)) u
  on conflict (church_id, module_code) do update set enabled = true, updated_at = now(), valid_until = null;

  insert into private.plat_events (actor, church_id, action, reason, detail)
  values (v_me, p_church_id, 'license_saved', v_motivo,
    jsonb_build_object('antes', v_antes, 'status', p_status, 'plano', p_plan, 'valeAte', p_valid_until, 'modulos', to_jsonb(v_mods)));
  return jsonb_build_object('ok', true, 'estado', private.v39_lic_estado(p_church_id));
end $f$;

revoke all on function private.v39_lic_estado(uuid), private.v39_lic_modulo(uuid, text), private.v39_lic_permite(uuid, text),
  private.v39_lic_escrita(uuid), private.v39_plat_need(), private.plat_events_imutavel() from public, anon, authenticated;
revoke all on function app.v39_minha_licenca(uuid), app.v39_plat_licencas(),
  app.v39_plat_licenca_salvar(uuid, text, text, date, int, int, text[], text) from public, anon;
grant execute on function app.v39_minha_licenca(uuid), app.v39_plat_licencas(),
  app.v39_plat_licenca_salvar(uuid, text, text, date, int, int, text[], text) to authenticated;

-- igrejas que já existem: cortesia sem prazo, com tudo
insert into private.plat_licenses (church_id, plan_code, status) select id, 'completo', 'courtesy' from app.churches;
insert into private.plat_license_modules (church_id, module_code, source)
  select c.id, m.code, 'courtesy' from app.churches c cross join private.plat_modules m;
insert into private.plat_events (church_id, action, reason) select id, 'license_seeded', 'LIC_1: igreja anterior à venda' from app.churches;

  -- ===== testes =====
  select c.church_id, c.id, u.id, u.auth_user_id into v_ch, v_cua, v_ua, v_auth
    from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id
    join app.user_profile_assignments a on a.church_user_access_id = c.id and (a.valid_until is null or a.valid_until > now())
    join app.access_profiles p on p.id = a.profile_id and p.code = 'master'
   where c.status = 'active' and u.status = 'active' and u.auth_user_id is not null and u.suspended_at is null and u.revoked_at is null
   limit 1;
  assert v_ch is not null, 'sem master para simular';
  assert private.v39_lic_estado(v_ch) = 'cortesia', 'T1 estado semente';
  assert private.v39_lic_estado(gen_random_uuid()) = 'sem_licenca' and private.v39_lic_modulo(gen_random_uuid(), 'financial'), 'T2 sem licenca libera';
  assert private.v39_lic_permite(v_ch, 'modulo_que_nao_existe'), 'T3 nao mapeado nao trava';
  v_ok := v_ok + 3;

  -- sem ser administrador, e administrador sem 2 etapas
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin perform app.v39_plat_licencas(); raise exception 'T4 falhou';
  exception when others then assert sqlerrm ~ 'NOT_PLATFORM_ADMIN', 'T4: ' || sqlerrm; end;
  begin perform 1 from private.plat_licenses; raise exception 'T5 falhou';
  exception when insufficient_privilege then null; end;
  reset role;
  insert into private.plat_admins (user_account_id, note) values (v_ua, 'teste');
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin perform app.v39_plat_licencas(); raise exception 'T6 falhou';
  exception when others then assert sqlerrm ~ 'MFA_REQUIRED', 'T6: ' || sqlerrm; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  j := app.v39_plat_licencas();
  assert jsonb_array_length(j) >= 1, 'T7 lista';
  begin perform app.v39_plat_licenca_salvar(v_ch, 'essencial', 'active', current_date + 30, 5, 10, array['kids'], 'x'); raise exception 'T8 falhou';
  exception when others then assert sqlerrm ~ 'MODULE_DEPENDENCY', 'T8: ' || sqlerrm; end;
  begin perform app.v39_plat_licenca_salvar(v_ch, 'essencial', 'active', current_date + 30, 5, 10, array['financial'], '  '); raise exception 'T9 falhou';
  exception when others then assert sqlerrm ~ 'REASON_REQUIRED', 'T9: ' || sqlerrm; end;
  j := app.v39_plat_licenca_salvar(v_ch, 'essencial', 'active', current_date + 30, 5, 10, array['financial'], 'teste');
  assert j->>'estado' = 'ativa', 'T10 salvar';
  j := app.v39_minha_licenca(v_ch);
  assert j->'modulos' = '["base","financial"]'::jsonb, 'T11 modulos: ' || (j->'modulos')::text;
  assert j->>'valeAte' is not null, 'T12 master ve validade';
  begin perform app.v39_minha_licenca(gen_random_uuid()); raise exception 'T13 falhou';
  exception when others then assert sqlerrm ~ 'ACCESS_DENIED', 'T13: ' || sqlerrm; end;
  reset role;
  v_ok := v_ok + 10;

  assert private.v39_lic_permite(v_ch, 'financial') and private.v39_lic_permite(v_ch, 'people')
     and not private.v39_lic_permite(v_ch, 'kids') and not private.v39_lic_permite(v_ch, 'solidarity_market'), 'T14 trava por modulo';
  assert (select count(*) from private.plat_license_modules where church_id = v_ch) = 9
     and (select count(*) from private.plat_license_modules where church_id = v_ch and enabled) = 1, 'T15 nada apagado';
  update private.plat_licenses set valid_until = current_date - 1 where church_id = v_ch;
  assert private.v39_lic_estado(v_ch) = 'carencia' and private.v39_lic_escrita(v_ch), 'T16 carencia';
  update private.plat_licenses set valid_until = current_date - 8 where church_id = v_ch;
  assert private.v39_lic_estado(v_ch) = 'somente_leitura' and not private.v39_lic_escrita(v_ch)
     and private.v39_lic_modulo(v_ch, 'financial'), 'T17 somente leitura';
  update private.plat_licenses set valid_until = current_date - 40 where church_id = v_ch;
  assert private.v39_lic_estado(v_ch) = 'bloqueada' and not private.v39_lic_modulo(v_ch, 'base'), 'T18 bloqueada';
  update private.plat_licenses set read_only_days = null where church_id = v_ch;
  assert private.v39_lic_estado(v_ch) = 'somente_leitura', 'T19 sem bloqueio automatico';
  begin update private.plat_events set reason = 'x' where church_id = v_ch; raise exception 'T20 falhou';
  exception when others then assert sqlerrm ~ 'PLAT_EVENTS_IMMUTABLE', 'T20: ' || sqlerrm; end;
  assert not has_function_privilege('anon', 'app.v39_plat_licencas()', 'execute'), 'T21 anon';
  v_ok := v_ok + 8;

  raise exception 'TESTE LIC_1 CONCLUIDO (nada foi gravado): % verificacoes ok', v_ok;
end $t$;
