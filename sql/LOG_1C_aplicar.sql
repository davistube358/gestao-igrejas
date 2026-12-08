-- LOG_1C: recusas de login que não aparecem na lista Acessos e erros (Configurações › Sobre, só Master).
-- Hoje só "senha incorreta" é registrada (LOG_1B). Esta etapa cria app.edge_login_register_event, chamada pela Edge auth
-- quando o login é recusado por: e-mail não confirmado, usuário inexistente, cadastro pendente/recusado, conta sem acesso
-- ou conta travada por tentativas. Grava em app.v39_app_events (kind login_falhou); não muda tabela nem permissões.
-- Precisa da Edge auth com LOG-1C (sem ela a função só fica parada; sem a função a Edge segue igual, a chamada falha calada).
-- Teste antes: sql/LOG_1C_teste_rollback.sql. Reverter: sql/LOG_1C_reverter.sql.
begin;

create or replace function app.edge_login_register_event(p_username text, p_motivo text, p_church_id uuid default null)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
-- LOG_1C: registra em app.v39_app_events (kind login_falhou) as recusas de login que o LOG_1B não pega.
--   p_motivo: email_nao_confirmado | usuario_inexistente | cadastro_pendente | cadastro_recusado | conta_bloqueada | conta_travada
--   Conta existente: uma linha por igreja com acesso ativo; sem acesso ativo, a igreja do último pedido de acesso.
--   Só pedido de acesso (sem conta): a igreja do pedido.
--   Usuário inexistente: só na igreja p_church_id (a configurada na Edge), com o usuário mascarado, no máximo 30 por hora.
--   Nunca dá erro para a Edge: qualquer falha aqui é ignorada.
declare
  v_user text := app.normalize_username(p_username);
  v_ua uuid; v_ua_status text;
  v_req_church uuid;
  v_det text; v_n int := 0;
begin
  if p_motivo is null or p_motivo not in ('email_nao_confirmado', 'usuario_inexistente', 'cadastro_pendente',
                                          'cadastro_recusado', 'conta_bloqueada', 'conta_travada') then
    return;
  end if;

  begin
    v_det := case p_motivo
      when 'email_nao_confirmado' then 'e-mail ainda não confirmado'
      when 'usuario_inexistente'  then 'usuário não encontrado'
      when 'cadastro_pendente'    then 'cadastro aguardando liberação'
      when 'cadastro_recusado'    then 'cadastro recusado'
      when 'conta_bloqueada'      then 'conta sem acesso ativo'
      when 'conta_travada'        then 'conta travada por tentativas (10 minutos)'
    end;

    if p_motivo = 'usuario_inexistente' then
      if p_church_id is null or not exists (select 1 from app.churches c where c.id = p_church_id and c.status = 'active') then
        return;
      end if;
      if (select count(*) from app.v39_app_events e
           where e.church_id = p_church_id and e.kind = 'login_falhou' and e.user_account_id is null
             and e.detail like 'usuário não encontrado%' and e.occurred_at > now() - interval '1 hour') >= 30 then
        return;   -- trava contra robô enchendo a tabela
      end if;
      perform private.v39_app_events_servico(p_church_id, null, 'login_falhou',
        v_det || ' · digitado: ' || coalesce(left(v_user, 2), '') || repeat('*', greatest(coalesce(length(v_user), 0) - 2, 0)), null);
      return;
    end if;

    if v_user is null then return; end if;

    select ua.id, ua.status into v_ua, v_ua_status from app.user_accounts ua where ua.username = v_user;
    select ar.church_id into v_req_church from app.access_requests ar
     where ar.requested_username = v_user order by ar.requested_at desc limit 1;

    if v_ua is not null then
      with ins as (
        select private.v39_app_events_servico(a.church_id, v_ua, 'login_falhou', v_det, null) ok
          from app.church_user_access a
         where a.user_account_id = v_ua and a.status = 'active' and (a.ended_at is null or a.ended_at > now())
      ) select count(*) into v_n from ins;
      if v_n = 0 and v_req_church is not null then
        perform private.v39_app_events_servico(v_req_church, v_ua, 'login_falhou', v_det, null);
      end if;
    elsif v_req_church is not null then
      -- sem conta ainda: a lista não tem como mostrar o usuário pela conta, então vai no texto
      perform private.v39_app_events_servico(v_req_church, null, 'login_falhou', v_det || ' · usuário ' || v_user, null);
    end if;
  exception when others then
    null;
  end;
end
$function$;

comment on function app.edge_login_register_event(text, text, uuid) is
  'LOG_1C: Edge auth registra recusas de login sem senha errada (e-mail não confirmado, usuário inexistente, cadastro pendente/recusado, conta bloqueada/travada) em app.v39_app_events.';

revoke all on function app.edge_login_register_event(text, text, uuid) from public, anon, authenticated;
grant execute on function app.edge_login_register_event(text, text, uuid) to service_role;

commit;
