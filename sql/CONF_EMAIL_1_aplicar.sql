-- CONF_EMAIL_1: o Master confirma na mão o e-mail de um cadastro aguardando liberação (quando a pessoa não recebe
-- ou não abre o e-mail de confirmação). Decisão do Diogo em 08/12/2026: só o Master; motivo obrigatório.
-- A Edge auth (ação pedidoConfirmarEmail) chama esta função duas vezes:
--   1) p_registrar = false: confere tudo e devolve a conta de login do pedido;
--   2) depois de confirmar o e-mail no Supabase Auth, p_registrar = true: confere que ficou confirmado e grava
--      o histórico do pedido (app.access_history) e a auditoria (audit.events, categoria security).
-- O Master precisa mandar o e-mail que está vendo na tela: se o pedido tiver outro e-mail, recusa (EMAIL_MISMATCH).
-- Não muda tabela. Só a Edge (service_role) executa.
-- Teste antes: sql/CONF_EMAIL_1_teste_rollback.sql. Reverter: sql/CONF_EMAIL_1_reverter.sql.
begin;

create or replace function app.edge_usu_pedido_confirmar_email(p_actor_auth_user_id uuid, p_request_id uuid, p_email text,
                                                               p_motivo text, p_registrar boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private', 'auth'
as $function$
declare
  v_actor uuid := private.usu1_ator(p_actor_auth_user_id);   -- conta ativa; define auth.uid() para as conferências abaixo
  r app.access_requests%rowtype;
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_conf boolean;
begin
  select * into r from app.access_requests where id = p_request_id;
  if not found then perform app.raise_domain_error('ACCESS_REQUEST_NOT_FOUND', 'Solicitacao nao encontrada'); end if;
  if not private.has_active_profile_in_church(r.church_id, array['master']) then
    perform app.raise_domain_error('MASTER_ONLY_CONFIRM', 'Somente o master confirma e-mail');
  end if;
  if r.status not in ('pending', 'under_review', 'correction_requested') then
    perform app.raise_domain_error('ACCESS_REQUEST_NOT_PENDING', 'Solicitacao indisponivel');
  end if;
  if r.requested_auth_user_id is null then perform app.raise_domain_error('ACCESS_REQUEST_NO_LOGIN', 'Cadastro antigo, sem conta de login'); end if;
  if lower(btrim(coalesce(p_email, ''))) <> lower(btrim(r.email)) then
    perform app.raise_domain_error('EMAIL_MISMATCH', 'O e-mail do pedido mudou; abra o pedido de novo');
  end if;
  if length(v_motivo) < 10 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo (minimo 10 caracteres)'); end if;

  select (u.email_confirmed_at is not null) into v_conf from auth.users u where u.id = r.requested_auth_user_id;
  if v_conf is null then perform app.raise_domain_error('ACCESS_REQUEST_NO_LOGIN', 'Conta de login nao encontrada'); end if;

  if not p_registrar then
    return jsonb_build_object('pedido_id', r.id, 'auth_user_id', r.requested_auth_user_id, 'confirmado', v_conf);
  end if;

  if not v_conf then perform app.raise_domain_error('EMAIL_NOT_CONFIRMED', 'O e-mail ainda nao consta como confirmado'); end if;
  insert into app.access_history (action, church_id, access_request_id, performed_by_user_account_id, previous_status, new_status, reason, metadata)
  values ('access_reviewed', r.church_id, r.id, v_actor, r.status, r.status,
          left('E-mail confirmado manualmente pelo master: ' || v_motivo, 500),
          jsonb_build_object('acao', 'email_confirmado_manual', 'email', r.email));
  perform private.v39_audit_log(r.church_id, 'security', 'access_request.email_confirmed_manually', 'app', 'access_requests',
                                r.id::text, r.person_id, 'personal', 'success', v_motivo,
                                jsonb_build_object('auth_user_id', r.requested_auth_user_id));
  return jsonb_build_object('pedido_id', r.id, 'confirmado', true);
end
$function$;

comment on function app.edge_usu_pedido_confirmar_email(uuid, uuid, text, text, boolean) is
  'CONF_EMAIL_1: Edge auth (pedidoConfirmarEmail) - só o Master confirma na mão o e-mail de um cadastro aguardando, com motivo; grava access_history e audit.events.';

revoke all on function app.edge_usu_pedido_confirmar_email(uuid, uuid, text, text, boolean) from public, anon, authenticated;
grant execute on function app.edge_usu_pedido_confirmar_email(uuid, uuid, text, text, boolean) to service_role;

commit;
