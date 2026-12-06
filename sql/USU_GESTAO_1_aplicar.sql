-- =====================================================================
-- USU_GESTAO_1 · APLICAR (só depois do teste com rollback passar e com aprovação do Diogo)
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

commit;
