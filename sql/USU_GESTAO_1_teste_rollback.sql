-- =====================================================================
-- USU_GESTAO_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   Pedido do Diogo (06/12/2026): excluir usuário cadastrado errado, trocar o e-mail e reenviar a confirmação.
--   Funções só para a Edge "auth": edge_usu_pedido, edge_usu_pedido_email, edge_usu_excluir (+ private.usu1_ator).
-- =====================================================================
begin;
-- USU_GESTAO_1 · corpo comum (igual no _aplicar e no _teste_rollback). Não rodar sozinho.
-- Funções só para a Edge "auth" (service_role). A Edge confere o JWT e passa o auth.uid de quem pediu; aqui o banco
-- confere a permissão desse ator na igreja do alvo. Nada é apagado: excluir = revogar (status, datas e histórico).

do $g$
begin
  if to_regclass('app.access_requests') is null or to_regclass('app.church_user_access') is null
     or to_regprocedure('private.v32_has_master_profile(uuid,uuid)') is null
     or to_regprocedure('private.v32_count_other_masters(uuid,uuid)') is null then
    raise exception 'USU_GESTAO_1 ABORTADO: estrutura de acessos nao encontrada. Nada foi alterado.';
  end if;
end $g$;

-- ator da Edge: conta ativa; aponta auth.uid() para ele nesta transação (has_permission lê o JWT)
create or replace function private.usu1_ator(p_actor_auth_user_id uuid)
returns uuid language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_actor uuid;
begin
  select ua.id into v_actor from app.user_accounts ua
   where ua.auth_user_id = p_actor_auth_user_id and ua.status = 'active' and ua.revoked_at is null and ua.suspended_at is null;
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  perform set_config('request.jwt.claim.sub', p_actor_auth_user_id::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_actor_auth_user_id, 'role', 'authenticated')::text, true);
  return v_actor;
end $f$;
revoke all on function private.usu1_ator(uuid) from public, anon, authenticated;

-- 1) cadastro aguardando liberação: dados de login (e registra o reenvio da confirmação, quando pedido)
create or replace function app.edge_usu_pedido(p_actor_auth_user_id uuid, p_request_id uuid, p_registrar_reenvio boolean default false)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
declare v_actor uuid := private.usu1_ator(p_actor_auth_user_id); r app.access_requests%rowtype; v_conf boolean;
begin
  select * into r from app.access_requests where id = p_request_id;
  if not found then perform app.raise_domain_error('ACCESS_REQUEST_NOT_FOUND', 'Solicitacao nao encontrada'); end if;
  if not app.has_permission('access.request.approve', r.church_id, 'church', r.church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if r.status not in ('pending', 'under_review', 'correction_requested') then
    perform app.raise_domain_error('ACCESS_REQUEST_NOT_PENDING', 'Solicitacao indisponivel');
  end if;
  if r.requested_auth_user_id is null then perform app.raise_domain_error('ACCESS_REQUEST_NO_LOGIN', 'Cadastro antigo, sem conta de login'); end if;
  select (u.email_confirmed_at is not null) into v_conf from auth.users u where u.id = r.requested_auth_user_id;
  if p_registrar_reenvio then
    insert into app.access_history (action, church_id, access_request_id, performed_by_user_account_id, previous_status, new_status, reason, metadata)
    values ('access_reviewed', r.church_id, r.id, v_actor, r.status, r.status, 'Confirmacao de e-mail reenviada', jsonb_build_object('acao', 'confirmacao_reenviada'));
  end if;
  return jsonb_build_object('pedido_id', r.id, 'church_id', r.church_id, 'auth_user_id', r.requested_auth_user_id,
                            'email', r.email, 'usuario', r.requested_username, 'confirmado', coalesce(v_conf, false), 'ator', v_actor);
end $f$;

-- 2) cadastro aguardando liberação: troca do e-mail (a Edge troca no Auth antes; se aqui falhar, ela desfaz)
create or replace function app.edge_usu_pedido_email(p_actor_auth_user_id uuid, p_request_id uuid, p_email text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
declare v_actor uuid := private.usu1_ator(p_actor_auth_user_id); r app.access_requests%rowtype;
        v_mail text := lower(btrim(coalesce(p_email, '')));
begin
  if v_mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_mail) > 254 then perform app.raise_domain_error('EMAIL_INVALID', 'E-mail invalido'); end if;
  select * into r from app.access_requests where id = p_request_id for update;
  if not found then perform app.raise_domain_error('ACCESS_REQUEST_NOT_FOUND', 'Solicitacao nao encontrada'); end if;
  if not app.has_permission('access.request.approve', r.church_id, 'church', r.church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if r.status not in ('pending', 'under_review', 'correction_requested') then
    perform app.raise_domain_error('ACCESS_REQUEST_NOT_PENDING', 'Solicitacao indisponivel');
  end if;
  if exists (select 1 from auth.users u where lower(u.email::text) = v_mail and u.id is distinct from r.requested_auth_user_id) then
    perform app.raise_domain_error('EMAIL_IN_USE', 'E-mail ja usado por outra conta');
  end if;
  if lower(r.email) = v_mail then return jsonb_build_object('ok', true, 'mudou', false, 'email', v_mail); end if;
  update app.access_requests set email = v_mail where id = r.id;
  -- e-mail novo precisa ser confirmado pela pessoa (a Edge reenvia a confirmação para ele)
  update auth.users set email_confirmed_at = null, updated_at = now() where id = r.requested_auth_user_id and email_confirmed_at is not null;
  -- o e-mail em si não vai para o histórico (minimização); só o registro de que mudou e quem mudou
  insert into app.access_history (action, church_id, access_request_id, performed_by_user_account_id, previous_status, new_status, reason, metadata)
  values ('access_reviewed', r.church_id, r.id, v_actor, r.status, r.status, 'E-mail do cadastro alterado', jsonb_build_object('acao', 'email_alterado'));
  return jsonb_build_object('ok', true, 'mudou', true, 'email', v_mail);
end $f$;

-- 3) excluir usuário = revogar a conta em todas as igrejas (só master; nunca a própria; nunca o último master).
--    A pessoa (cadastro, GC, histórico) continua. O nome de usuário fica livre (vira excluido_<id>; o antigo vai para o histórico) e a Edge libera o e-mail no Auth.
create or replace function app.edge_usu_excluir(p_actor_auth_user_id uuid, p_user_account_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
declare v_actor uuid := private.usu1_ator(p_actor_auth_user_id); ua app.user_accounts%rowtype; c record;
        v_motivo text := btrim(coalesce(p_reason, '')); v_n integer := 0; v_sess integer := 0;
begin
  if length(v_motivo) < 10 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo (minimo de 10 caracteres)'); end if;
  select * into ua from app.user_accounts where id = p_user_account_id for update;
  if not found then perform app.raise_domain_error('USER_ACCOUNT_NOT_FOUND', 'Usuario nao encontrado'); end if;
  if ua.id = v_actor then perform app.raise_domain_error('SELF_ACTION_FORBIDDEN', 'Voce nao pode excluir o proprio usuario'); end if;
  if ua.status = 'revoked' then perform app.raise_domain_error('ACCOUNT_ALREADY_REVOKED', 'Este usuario ja foi excluido'); end if;
  for c in select cua.id, cua.church_id, cua.status from app.church_user_access cua
            where cua.user_account_id = ua.id and cua.status in ('active', 'suspended', 'pending') for update loop
    v_n := v_n + 1;
    if not private.v32_has_master_profile(v_actor, c.church_id) then
      perform app.raise_domain_error('MASTER_ONLY', 'Somente o master exclui usuarios');
    end if;
    if private.v32_has_master_profile(ua.id, c.church_id) and private.v32_count_other_masters(c.church_id, ua.id) = 0 then
      perform app.raise_domain_error('LAST_MASTER_PROTECTED', 'Nao e possivel excluir o unico master ativo da igreja');
    end if;
  end loop;
  if v_n = 0 then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;

  for c in select cua.id, cua.church_id, cua.status from app.church_user_access cua
            where cua.user_account_id = ua.id and cua.status in ('active', 'suspended', 'pending') loop
    update app.church_user_access set status = 'revoked', ended_at = greatest(now(), coalesce(started_at, now())),
           end_reason = v_motivo, updated_by = v_actor where id = c.id;
    update app.user_profile_assignments set valid_until = greatest(now(), valid_from)
     where church_user_access_id = c.id and (valid_until is null or valid_until > now());
    insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, previous_status, new_status, reason, metadata)
    values ('revoked', c.church_id, c.id, ua.id, v_actor, c.status, 'revoked', v_motivo, jsonb_build_object('acao', 'usuario_excluido', 'usuario', ua.username));
  end loop;
  update app.user_accounts set status = 'revoked', revoked_at = now(), username = 'excluido_' || substr(replace(ua.id::text, '-', ''), 1, 12), updated_by = v_actor where id = ua.id;
  delete from auth.sessions where user_id = ua.auth_user_id;
  get diagnostics v_sess = row_count;
  return jsonb_build_object('ok', true, 'auth_user_id', ua.auth_user_id, 'usuario', ua.username, 'igrejas', v_n, 'sessoes', v_sess);
end $f$;

revoke all on function app.edge_usu_pedido(uuid, uuid, boolean) from public, anon, authenticated;
revoke all on function app.edge_usu_pedido_email(uuid, uuid, text) from public, anon, authenticated;
revoke all on function app.edge_usu_excluir(uuid, uuid, text) from public, anon, authenticated;
grant execute on function app.edge_usu_pedido(uuid, uuid, boolean) to service_role;
grant execute on function app.edge_usu_pedido_email(uuid, uuid, text) to service_role;
grant execute on function app.edge_usu_excluir(uuid, uuid, text) to service_role;

create or replace function pg_temp.err(p_sql text) returns text language plpgsql as $e$
begin execute p_sql; return 'SEM ERRO'; exception when others then return sqlerrm; end $e$;

do $t$
declare v_ch uuid; v_m uuid; v_m_acc uuid; v_n uuid; v_t uuid; v_t_user text; u record; v_r jsonb; v_e text; v_p uuid; v_p_auth uuid; v_outro text; v_res text := '';
begin
  -- igreja com master ativo
  for u in select ua.id, ua.auth_user_id, cua.church_id from app.user_accounts ua
             join app.church_user_access cua on cua.user_account_id = ua.id and cua.status = 'active'
            where ua.status = 'active' loop
    if private.v32_has_master_profile(u.id, u.church_id) then v_ch := u.church_id; v_m := u.auth_user_id; v_m_acc := u.id; exit; end if;
  end loop;
  if v_m is null then raise exception 'TESTE USU_GESTAO_1: sem master'; end if;
  -- alvo e outro ator: usuarios ativos, nao master, da mesma igreja
  select ua.id, ua.username into v_t, v_t_user from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where ua.status = 'active' and not private.v32_has_master_profile(ua.id, v_ch) order by ua.created_at desc limit 1;
  select ua.auth_user_id into v_n from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where ua.status = 'active' and ua.id <> v_t and not private.v32_has_master_profile(ua.id, v_ch) order by ua.created_at limit 1;
  if v_t is null or v_n is null then raise exception 'TESTE USU_GESTAO_1: faltam usuarios comuns'; end if;

  v_e := pg_temp.err(format('select app.edge_usu_excluir(%L, %L, %L)', v_m, v_t, 'curto'));
  if v_e not like '%REASON_REQUIRED%' then raise exception 'T1 FALHOU (motivo curto): %', v_e; end if;
  v_e := pg_temp.err(format('select app.edge_usu_excluir(%L, %L, %L)', v_n, v_t, 'Cadastro feito errado pela pessoa'));
  if v_e not like '%MASTER_ONLY%' and v_e not like '%PERMISSION_DENIED%' then raise exception 'T2 FALHOU (nao master excluiu): %', v_e; end if;
  v_e := pg_temp.err(format('select app.edge_usu_excluir(%L, %L, %L)', v_m, v_m_acc, 'Cadastro feito errado pela pessoa'));
  if v_e not like '%SELF_ACTION_FORBIDDEN%' then raise exception 'T3 FALHOU (excluiu a si mesmo): %', v_e; end if;

  v_r := app.edge_usu_excluir(v_m, v_t, 'Cadastro feito errado pela pessoa');
  if not exists (select 1 from app.user_accounts where id = v_t and status = 'revoked' and revoked_at is not null and username like 'excluido_%') then raise exception 'T4 FALHOU: conta nao revogada'; end if;
  if exists (select 1 from app.church_user_access where user_account_id = v_t and status in ('active','suspended','pending')) then raise exception 'T4 FALHOU: acesso continua'; end if;
  if exists (select 1 from app.user_profile_assignments upa join app.church_user_access c on c.id = upa.church_user_access_id
              where c.user_account_id = v_t and (upa.valid_until is null or upa.valid_until > now())) then raise exception 'T4 FALHOU: perfil continua valido'; end if;
  if not exists (select 1 from app.access_history where user_account_id = v_t and action = 'revoked' and metadata->>'acao' = 'usuario_excluido' and metadata->>'usuario' = v_t_user) then raise exception 'T4 FALHOU: sem historico'; end if;
  if (select person_id from app.user_accounts where id = v_t) is null then raise exception 'T4 FALHOU: perdeu a pessoa'; end if;
  v_res := v_res || 'T4 ok (' || (v_r->>'igrejas') || ' igreja) ';
  v_e := pg_temp.err(format('select app.edge_usu_excluir(%L, %L, %L)', v_m, v_t, 'Cadastro feito errado pela pessoa'));
  if v_e not like '%ACCOUNT_ALREADY_REVOKED%' then raise exception 'T5 FALHOU (excluiu duas vezes): %', v_e; end if;
  if not app.edge_username_available(v_t_user) then raise exception 'T5b FALHOU: nome de usuario nao ficou livre'; end if;

  -- cadastros aguardando
  select r.id, r.requested_auth_user_id into v_p, v_p_auth from app.access_requests r
   where r.church_id = v_ch and r.status = 'pending' and r.requested_auth_user_id is not null order by r.requested_at desc limit 1;
  if v_p is null then
    v_res := v_res || '| sem cadastro pendente nesta igreja: T6-T8 pulados ';
  else
    v_r := app.edge_usu_pedido(v_m, v_p, false);
    if v_r->>'auth_user_id' is distinct from v_p_auth::text then raise exception 'T6 FALHOU: %', v_r; end if;
    perform app.edge_usu_pedido(v_m, v_p, true);
    if not exists (select 1 from app.access_history where access_request_id = v_p and metadata->>'acao' = 'confirmacao_reenviada') then raise exception 'T6 FALHOU: reenvio sem historico'; end if;
    v_e := pg_temp.err(format('select app.edge_usu_pedido(%L, %L, false)', v_n, v_p));
    v_res := v_res || '| T7 comum no pedido: ' || case when v_e like '%PERMISSION_DENIED%' then 'negado' else 'PERMITIDO (tem access.request.approve?)' end || ' ';
    v_e := pg_temp.err(format('select app.edge_usu_pedido_email(%L, %L, %L)', v_m, v_p, 'sem-arroba'));
    if v_e not like '%EMAIL_INVALID%' then raise exception 'T8a FALHOU: %', v_e; end if;
    select au.email into v_outro from auth.users au where au.id <> v_p_auth and au.email is not null limit 1;
    v_e := pg_temp.err(format('select app.edge_usu_pedido_email(%L, %L, %L)', v_m, v_p, v_outro));
    if v_e not like '%EMAIL_IN_USE%' then raise exception 'T8b FALHOU (e-mail de outra conta): %', v_e; end if;
    v_r := app.edge_usu_pedido_email(v_m, v_p, 'Teste.Usu1@Exemplo.invalid');
    if (select email from app.access_requests where id = v_p) <> 'teste.usu1@exemplo.invalid' then raise exception 'T8c FALHOU: e-mail nao gravado'; end if;
    if not exists (select 1 from app.access_history where access_request_id = v_p and metadata->>'acao' = 'email_alterado') then raise exception 'T8c FALHOU: sem historico'; end if;
    if exists (select 1 from auth.users where id = v_p_auth and email_confirmed_at is not null) then raise exception 'T8d FALHOU: e-mail novo ficou confirmado'; end if;
    v_res := v_res || '| T6 T8 ok ';
  end if;

  if has_function_privilege('authenticated', 'app.edge_usu_excluir(uuid,uuid,text)', 'execute')
     or has_function_privilege('anon', 'app.edge_usu_pedido_email(uuid,uuid,text)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_usu_pedido(uuid,uuid,boolean)', 'execute') then raise exception 'T9 FALHOU: anon/authenticated executam'; end if;

  raise exception 'TESTE USU_GESTAO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
