-- CONF_EMAIL_1 teste com rollback: cria a função, testa e desfaz tudo (raise exception no fim). Nada é gravado.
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


do $t$
declare
  r app.access_requests%rowtype; v_master uuid; v_comum uuid; v_res jsonb; v_err text; v_ok text := ''; v_h0 int; v_a0 int;
begin
  -- pedido aguardando, com login ainda não confirmado, numa igreja que tem master ativo
  select ar.* into r from app.access_requests ar join auth.users u on u.id = ar.requested_auth_user_id
   where ar.status in ('pending', 'under_review', 'correction_requested') and u.email_confirmed_at is null
     and exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
                 join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.church_id = ar.church_id and cua.status = 'active' and lower(ap.code) = 'master')
   order by ar.requested_at desc limit 1;
  if r.id is null then raise exception 'T0 FALHOU: nenhum pedido aguardando com e-mail não confirmado'; end if;
  select ua.auth_user_id into v_master from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
    join app.access_profiles ap on ap.id = upa.profile_id join app.user_accounts ua on ua.id = cua.user_account_id
   where cua.church_id = r.church_id and cua.status = 'active' and lower(ap.code) = 'master' and ua.status = 'active'
     and ua.revoked_at is null and ua.suspended_at is null limit 1;
  select ua.auth_user_id into v_comum from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
   where cua.church_id = r.church_id and cua.status = 'active' and ua.status = 'active' and ua.revoked_at is null and ua.suspended_at is null
     and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                      where upa.church_user_access_id = cua.id and lower(ap.code) = 'master') limit 1;

  -- T1: quem não é master é recusado
  begin perform app.edge_usu_pedido_confirmar_email(v_comum, r.id, r.email, 'conferido pessoalmente', false); v_err := 'passou';
  exception when others then v_err := sqlerrm; end;
  if v_err <> 'MASTER_ONLY_CONFIRM' then raise exception 'T1 FALHOU: %', v_err; end if;
  v_ok := v_ok || 'T1 ';

  -- T2: e-mail diferente do pedido é recusado
  begin perform app.edge_usu_pedido_confirmar_email(v_master, r.id, 'outro@exemplo.com', 'conferido pessoalmente', false); v_err := 'passou';
  exception when others then v_err := sqlerrm; end;
  if v_err <> 'EMAIL_MISMATCH' then raise exception 'T2 FALHOU: %', v_err; end if;
  v_ok := v_ok || 'T2 ';

  -- T3: motivo curto ou vazio é recusado
  begin perform app.edge_usu_pedido_confirmar_email(v_master, r.id, upper(r.email), '  ok  ', false); v_err := 'passou';
  exception when others then v_err := sqlerrm; end;
  if v_err <> 'REASON_REQUIRED' then raise exception 'T3 FALHOU: %', v_err; end if;
  v_ok := v_ok || 'T3 ';

  -- T4: conferência do master devolve a conta, não confirmado; registrar antes de confirmar no Auth é recusado
  v_res := app.edge_usu_pedido_confirmar_email(v_master, r.id, ' ' || upper(r.email) || ' ', 'conferido pessoalmente no culto', false);
  if (v_res->>'auth_user_id')::uuid <> r.requested_auth_user_id or (v_res->>'confirmado')::boolean then raise exception 'T4 FALHOU: %', v_res; end if;
  begin perform app.edge_usu_pedido_confirmar_email(v_master, r.id, r.email, 'conferido pessoalmente no culto', true); v_err := 'passou';
  exception when others then v_err := sqlerrm; end;
  if v_err <> 'EMAIL_NOT_CONFIRMED' then raise exception 'T4 FALHOU (registrar antes): %', v_err; end if;
  v_ok := v_ok || 'T4 ';

  -- T5: depois que o Auth confirma (simulado), registrar grava histórico e auditoria
  update auth.users set email_confirmed_at = now() where id = r.requested_auth_user_id;
  select count(*) into v_h0 from app.access_history where access_request_id = r.id;
  select count(*) into v_a0 from audit.events where entity_id = r.id::text and action = 'access_request.email_confirmed_manually';
  v_res := app.edge_usu_pedido_confirmar_email(v_master, r.id, r.email, 'conferido pessoalmente no culto', true);
  if not (v_res->>'confirmado')::boolean then raise exception 'T5 FALHOU: %', v_res; end if;
  if (select count(*) from app.access_history where access_request_id = r.id) <> v_h0 + 1 then raise exception 'T5 FALHOU: histórico'; end if;
  if (select metadata->>'acao' from app.access_history where access_request_id = r.id order by id desc limit 1) <> 'email_confirmado_manual'
    then raise exception 'T5 FALHOU: metadata do histórico'; end if;
  if (select count(*) from audit.events where entity_id = r.id::text and action = 'access_request.email_confirmed_manually') <> v_a0 + 1
    then raise exception 'T5 FALHOU: auditoria'; end if;
  if (select actor_user_account_id from audit.events where entity_id = r.id::text order by id desc limit 1)
     <> (select id from app.user_accounts where auth_user_id = v_master) then raise exception 'T5 FALHOU: autor da auditoria'; end if;
  if (select status from app.access_requests where id = r.id) <> r.status then raise exception 'T5 FALHOU: status do pedido mudou'; end if;
  v_ok := v_ok || 'T5 ';

  -- T6: só a Edge (service_role) executa
  if has_function_privilege('anon', 'app.edge_usu_pedido_confirmar_email(uuid,uuid,text,text,boolean)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_usu_pedido_confirmar_email(uuid,uuid,text,text,boolean)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_usu_pedido_confirmar_email(uuid,uuid,text,text,boolean)', 'execute')
    then raise exception 'T6 FALHOU: permissões'; end if;
  v_ok := v_ok || 'T6 ';

  raise exception 'TESTE CONF_EMAIL_1 CONCLUIDO (nada foi gravado): %', v_ok;
end
$t$;
