-- LOG_1B: "Falha ao entrar" na lista Acessos e erros (Configurações › Sobre, só Master).
-- A Edge auth já chama app.edge_login_register_failure quando a senha está errada (conta existente).
-- Esta etapa faz essa função gravar também em app.v39_app_events (uma linha por igreja com acesso ativo da conta).
-- Sem mudança na Edge nem no app. Usuário inexistente não é registrado.
-- O bloqueio por tentativas (private.auth_login_register_failure) continua igual e roda primeiro;
-- se o registro do log falhar, o bloqueio não é afetado.
-- Teste antes: sql/LOG_1B_teste_rollback.sql. Reverter: sql/LOG_1B_reverter.sql.

create or replace function app.edge_login_register_failure(p_user_account_id uuid, p_request_fingerprint text default null)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare
  v_n int; v_lock timestamptz; v_det text;
begin
  perform private.auth_login_register_failure(p_user_account_id, p_request_fingerprint);   -- igual a antes

  begin   -- LOG_1B: registro na lista Acessos e erros; nunca atrapalha o bloqueio
    select s.failed_attempts, s.locked_until into v_n, v_lock
      from private.auth_login_state s where s.user_account_id = p_user_account_id;
    v_det := case when v_lock > now() then 'senha incorreta · conta bloqueada por 10 minutos'
                  else 'senha incorreta · tentativa ' || coalesce(v_n, 1) || ' de 5' end;
    perform private.v39_app_events_servico(a.church_id, p_user_account_id, 'login_falhou', v_det, null)
      from app.church_user_access a
     where a.user_account_id = p_user_account_id
       and a.status = 'active' and a.ended_at is null;
  exception when others then
    null;
  end;
end
$function$;

comment on function app.edge_login_register_failure(uuid, text) is
  'Edge auth: conta tentativa de senha errada (bloqueio) e, desde LOG_1B, registra login_falhou em app.v39_app_events.';
