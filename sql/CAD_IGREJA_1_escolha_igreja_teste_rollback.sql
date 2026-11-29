-- =====================================================================
-- CAD_IGREJA_1 · Escolher a igreja na tela "Solicitar acesso" · TESTE COM ROLLBACK
-- Rodar inteiro no SQL Editor. Resultado esperado (é um ERRO de propósito, nada fica gravado):
--   ERROR P0001: TESTE CAD_IGREJA_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok; T5 ok; T6 ok (REVERTER ok)
--   T1  semente: a igreja que já recebe cadastros pela Edge aparece; igreja sem política não aparece
--   T2  só o master marca; sem política publicada não deixa marcar
--   T3  com política, master marca: igreja aparece na lista e passa na conferência da Edge
--   T4  master desmarca: some da lista e é recusada na conferência
--   T5  id inexistente recusado; leitura exige master; outra igreja recusada; usuário comum não chama a função da Edge
--   T6  REVERTER: funções saem, configuração fica inativa
-- =====================================================================
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au_m uuid := gen_random_uuid(); v_au_d uuid := gen_random_uuid();
  v_p_m uuid; v_p_d uuid; v_ua uuid; v_cua uuid; v_prof uuid; r jsonb; v_s text; v_res text := '';
begin
  -- APLICAR (identico ao _aplicar, sem begin/commit)
-- CADIGREJA1-BODY-BEGIN
do $g$
begin
  if to_regprocedure('private.v39_privacy_current(uuid)') is null or to_regprocedure('private.v39_audit_log(uuid,text,text,text,text,text,uuid,text,text,text,jsonb)') is null then
    raise exception 'CAD_IGREJA_1 ABORTADO: B63 (politica/auditoria) nao aplicado. Nada foi alterado.';
  end if;
  if to_regprocedure('app.edge_signup_churches()') is not null then
    raise exception 'CAD_IGREJA_1 ABORTADO: ja aplicado (app.edge_signup_churches existe). Nada foi alterado.';
  end if;
end $g$;

-- semente: quem já recebe cadastros pela Edge continua recebendo
insert into app.church_settings (church_id, setting_key, setting_value, value_type, description, is_active)
select c.id, 'cadastro.public_signup', 'true'::jsonb, 'boolean', 'Aceita cadastro pela tela Solicitar acesso (CAD_IGREJA_1)', true
  from app.churches c
 where c.status = 'active'
   and exists (select 1 from app.access_requests ar where ar.church_id = c.id and ar.requested_auth_user_id is not null)
   and not exists (select 1 from app.church_settings s where s.church_id = c.id and s.setting_key = 'cadastro.public_signup');

create or replace function private.v39_signup_church_flag(p_church_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app as $f$
  select coalesce((select (s.setting_value #>> '{}')::boolean from app.church_settings s
                    where s.church_id = p_church_id and s.setting_key = 'cadastro.public_signup' and s.is_active
                    order by s.updated_at desc limit 1), false)
$f$;

create or replace function private.v39_signup_church_ok(p_church_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select p_church_id is not null
     and exists (select 1 from app.churches c where c.id = p_church_id and c.status = 'active')
     and private.v39_signup_church_flag(p_church_id)
     and (private.v39_privacy_current(p_church_id)).id is not null
$f$;

create or replace function app.edge_signup_church_ok(p_church_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select private.v39_signup_church_ok(p_church_id)
$f$;

create or replace function app.edge_signup_churches()
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'nome', x.nome, 'matriz', x.matriz) order by x.matriz desc, x.nome), '[]'::jsonb)
    from (select c.id,
                 coalesce(nullif(btrim((select s.setting_value #>> '{}' from app.church_settings s
                                          where s.church_id = c.id and s.setting_key = 'identity.display_name' and s.is_active
                                          order by s.updated_at desc limit 1)), ''), c.name) as nome,
                 c.parent_church_id is null as matriz
            from app.churches c
           where c.status = 'active' and private.v39_signup_church_ok(c.id)) x
$f$;

create or replace function app.v39_signup_church_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_pol app.v39_privacy_policy_versions;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  v_pol := private.v39_privacy_current(p_church_id);
  return jsonb_build_object('ok', true, 'aceita', private.v39_signup_church_flag(p_church_id),
                            'temPolitica', v_pol.id is not null, 'versaoPolitica', v_pol.version,
                            'aparece', private.v39_signup_church_ok(p_church_id));
end $f$;

create or replace function app.v39_signup_church_set(p_church_id uuid, p_aceita boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_me uuid := app.current_user_account_id(); v_n integer; v_antes boolean;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  if p_aceita is null then perform app.raise_domain_error('CONFIG_INVALIDA', 'Informe sim ou nao'); end if;
  if p_aceita and (private.v39_privacy_current(p_church_id)).id is null then
    perform app.raise_domain_error('SIGNUP_POLICY_REQUIRED', 'Publique a Politica de Privacidade desta igreja antes de aceitar cadastros');
  end if;
  v_antes := private.v39_signup_church_flag(p_church_id);
  update app.church_settings set setting_value = to_jsonb(p_aceita), value_type = 'boolean', updated_at = now(), updated_by_user_account_id = v_me
   where church_id = p_church_id and setting_key = 'cadastro.public_signup' and is_active;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    insert into app.church_settings (church_id, setting_key, setting_value, value_type, description, is_active, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, 'cadastro.public_signup', to_jsonb(p_aceita), 'boolean', 'Aceita cadastro pela tela Solicitar acesso (CAD_IGREJA_1)', true, v_me, v_me);
  end if;
  perform private.v39_audit_log(p_church_id, 'administrative', 'church_public_signup_set', 'app', 'church_settings', p_church_id::text, null,
                                'standard', 'success', null, jsonb_build_object('antes', v_antes, 'depois', p_aceita));
  return jsonb_build_object('ok', true, 'aceita', p_aceita, 'aparece', private.v39_signup_church_ok(p_church_id));
end $f$;

revoke all on function private.v39_signup_church_flag(uuid) from public;
revoke all on function private.v39_signup_church_ok(uuid) from public;
revoke all on function app.edge_signup_church_ok(uuid) from public, anon, authenticated;
revoke all on function app.edge_signup_churches() from public, anon, authenticated;
grant execute on function app.edge_signup_church_ok(uuid) to service_role;
grant execute on function app.edge_signup_churches() to service_role;
revoke all on function app.v39_signup_church_get(uuid) from public, anon;
revoke all on function app.v39_signup_church_set(uuid, boolean) from public, anon;
grant execute on function app.v39_signup_church_get(uuid) to authenticated;
grant execute on function app.v39_signup_church_set(uuid, boolean) to authenticated;
-- CADIGREJA1-BODY-END

  create function pg_temp.c1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p::text, true) $x$;
  create function pg_temp.c1_q(p_sql text) returns jsonb language plpgsql as $x$
    declare v jsonb; begin execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return v; end $x$;
  create function pg_temp.c1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'set local role authenticated'; execute 'select (' || p_sql || ')'; execute 'reset role'; return 'OK';
    exception when others then return sqlerrm; end $x$;

  -- T1 semente
  if not exists (select 1 from jsonb_array_elements(app.edge_signup_churches()) x
                  where (x->>'id')::uuid in (select ar.church_id from app.access_requests ar where ar.requested_auth_user_id is not null)) then
    raise exception 'FALHOU T1a: igreja que recebe cadastros sumiu da lista: %', app.edge_signup_churches(); end if;
  if exists (select 1 from jsonb_array_elements(app.edge_signup_churches()) x where (private.v39_privacy_current((x->>'id')::uuid)).id is null) then
    raise exception 'FALHOU T1b: igreja sem politica na lista'; end if;
  v_res := v_res || 'T1 ok; ';

  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste CAD_IGREJA_1', 'teste-cadigreja1-' || left(v_ch::text, 8));
  insert into auth.users (id, email) values (v_au_m, 'c1m@teste.invalid'), (v_au_d, 'c1d@teste.invalid');
  insert into app.people (full_name) values ('C1 Master') returning id into v_p_m;
  insert into app.people (full_name) values ('C1 Discipulo') returning id into v_p_d;
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_p_m, 'active'), (v_ch, v_p_d, 'active');
  select id into v_prof from app.access_profiles where code = 'master';
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au_m, v_p_m, 'active', now(), 'c1master') returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
  select id into v_prof from app.access_profiles where code = 'disciple';
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au_d, v_p_d, 'active', now(), 'c1disc') returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');

  perform pg_temp.c1_as(v_au_d);
  v_s := pg_temp.c1_err(format('app.v39_signup_church_set(%L, true)', v_ch));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T2a (discipulo marcou): %', v_s; end if;
  perform pg_temp.c1_as(v_au_m);
  v_s := pg_temp.c1_err(format('app.v39_signup_church_set(%L, true)', v_ch));
  if v_s not like '%SIGNUP_POLICY_REQUIRED%' then raise exception 'FALHOU T2b (marcou sem politica): %', v_s; end if;
  v_res := v_res || 'T2 ok; ';

  insert into app.v39_privacy_policy_versions (church_id, version, body, body_sha256, is_current)
  values (v_ch, 'teste-1', 'Politica de teste', encode(sha256(convert_to('Politica de teste', 'UTF8')), 'hex'), true);
  r := pg_temp.c1_q(format('app.v39_signup_church_set(%L, true)', v_ch));
  if not (r->>'aparece')::boolean then raise exception 'FALHOU T3a: %', r; end if;
  if not app.edge_signup_church_ok(v_ch) then raise exception 'FALHOU T3b: conferencia recusou'; end if;
  if not exists (select 1 from jsonb_array_elements(app.edge_signup_churches()) x where x->>'id' = v_ch::text and x->>'nome' = 'Igreja Teste CAD_IGREJA_1') then
    raise exception 'FALHOU T3c: igreja fora da lista'; end if;
  r := pg_temp.c1_q(format('app.v39_signup_church_get(%L)', v_ch));
  if not (r->>'aceita')::boolean or not (r->>'temPolitica')::boolean then raise exception 'FALHOU T3d: %', r; end if;
  if not exists (select 1 from audit.events where church_id = v_ch and action = 'church_public_signup_set') then raise exception 'FALHOU T3e: sem auditoria'; end if;
  v_res := v_res || 'T3 ok; ';

  r := pg_temp.c1_q(format('app.v39_signup_church_set(%L, false)', v_ch));
  if app.edge_signup_church_ok(v_ch) or exists (select 1 from jsonb_array_elements(app.edge_signup_churches()) x where x->>'id' = v_ch::text) then
    raise exception 'FALHOU T4a: continuou na lista depois de desmarcar'; end if;
  if (select count(*) from app.church_settings where church_id = v_ch and setting_key = 'cadastro.public_signup') <> 1 then raise exception 'FALHOU T4b: duplicou a configuracao'; end if;
  v_res := v_res || 'T4 ok; ';

  if app.edge_signup_church_ok(gen_random_uuid()) or coalesce(app.edge_signup_church_ok(null), false) then raise exception 'FALHOU T5a: aceitou igreja inexistente'; end if;
  perform pg_temp.c1_as(v_au_d);
  v_s := pg_temp.c1_err(format('app.v39_signup_church_get(%L)', v_ch));
  if v_s not like '%PERMISSION_DENIED%' then raise exception 'FALHOU T5b: %', v_s; end if;
  perform pg_temp.c1_as(v_au_m);
  v_s := pg_temp.c1_err(format('app.v39_signup_church_set(%L, true)', (select id from app.churches where id <> v_ch and status = 'active' limit 1)));
  if v_s not like '%ACCESS_DENIED%' then raise exception 'FALHOU T5c (marcou outra igreja): %', v_s; end if;
  v_s := pg_temp.c1_err('app.edge_signup_churches()');
  if v_s = 'OK' then raise exception 'FALHOU T5d: usuario comum chamou a funcao da Edge'; end if;
  v_res := v_res || 'T5 ok; ';

  reset role;
  -- REVERTER (identico ao _reverter, sem begin/commit)
-- CADIGREJA1-REVERTER-BEGIN
drop function if exists app.v39_signup_church_set(uuid, boolean);
drop function if exists app.v39_signup_church_get(uuid);
drop function if exists app.edge_signup_churches();
drop function if exists app.edge_signup_church_ok(uuid);
drop function if exists private.v39_signup_church_ok(uuid);
drop function if exists private.v39_signup_church_flag(uuid);
update app.church_settings set is_active = false, updated_at = now() where setting_key = 'cadastro.public_signup' and is_active;
-- CADIGREJA1-REVERTER-END
  if to_regprocedure('app.edge_signup_churches()') is not null then raise exception 'FALHOU T6a: funcao ficou'; end if;
  if exists (select 1 from app.church_settings where setting_key = 'cadastro.public_signup' and is_active) then raise exception 'FALHOU T6b: configuracao ativa'; end if;
  v_res := v_res || 'T6 ok (REVERTER ok)';

  raise exception 'TESTE CAD_IGREJA_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
