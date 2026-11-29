-- =====================================================================
-- CAD_IGREJA_1 · Escolher a igreja na tela "Solicitar acesso" · APLICAR
-- 28/11/2026 · pedido do Diogo (chat): "na tela de login deveria ter uma opção de selecionar qual igreja está solicitando acesso".
-- VALIDACAO: ver cabecalho de CAD_IGREJA_1_escolha_igreja_teste_rollback.sql
--
-- O que faz
--  1. Configuração por igreja em app.church_settings (chave cadastro.public_signup, boolean): "aceita cadastro pela tela
--     Solicitar acesso". Só o master marca (app.v39_signup_church_set); só pode marcar com Política de Privacidade publicada.
--     Semente: true para a(s) igreja(s) que já recebem cadastros pela Edge (hoje, a matriz). Demais: sem a chave (= não).
--  2. Edge (service_role): app.edge_signup_churches() lista só igrejas ativas, marcadas e com política publicada (id e nome);
--     app.edge_signup_church_ok(id) confere a igreja que veio do navegador antes de qualquer cadastro.
--  3. Master: app.v39_signup_church_get / app.v39_signup_church_set (com auditoria).
-- Não altera nenhuma função existente. O church_id do navegador nunca é prova de autorização: a Edge confere na lista acima,
-- e a aprovação continua exigindo access.request.approve na igreja do pedido.
-- Reverter: CAD_IGREJA_1_escolha_igreja_reverter.sql
-- =====================================================================
begin;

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

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 4 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('edge_signup_churches','edge_signup_church_ok','v39_signup_church_get','v39_signup_church_set')) as funcoes,
  (select count(*) >= 1 from app.church_settings where setting_key = 'cadastro.public_signup' and setting_value = 'true'::jsonb) as matriz_marcada,
  (select jsonb_array_length(app.edge_signup_churches()) >= 1) as lista_com_igreja;
