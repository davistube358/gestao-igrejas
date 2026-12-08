-- LOG_1C teste com rollback: cria a função, testa e desfaz tudo (raise exception no fim). Nada é gravado.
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

do $t$
declare
  v_req_user text; v_req_church uuid; v_ch uuid; v_ua uuid; v_ua_user text; v_n0 int; v_n int; v_det text; v_i int; v_ok text := '';
begin
  -- T1: pedido de acesso pendente (sem conta) + e-mail não confirmado → 1 linha na igreja do pedido, usuário no texto
  select ar.requested_username, ar.church_id into v_req_user, v_req_church from app.access_requests ar
   where ar.status in ('pending', 'under_review', 'correction_requested') and ar.requested_username is not null
     and not exists (select 1 from app.user_accounts ua where ua.username = ar.requested_username)
   order by ar.requested_at desc limit 1;
  if v_req_user is null then raise exception 'T1 FALHOU: nenhum pedido pendente para testar'; end if;
  select count(*) into v_n0 from app.v39_app_events where church_id = v_req_church and kind = 'login_falhou';
  perform app.edge_login_register_event(v_req_user, 'email_nao_confirmado', null);
  select count(*) into v_n from app.v39_app_events where church_id = v_req_church and kind = 'login_falhou';
  if v_n <> v_n0 + 1 then raise exception 'T1 FALHOU: esperado 1 linha, veio %', v_n - v_n0; end if;
  select detail into v_det from app.v39_app_events where church_id = v_req_church and kind = 'login_falhou' order by id desc limit 1;
  if v_det <> 'e-mail ainda não confirmado · usuário ' || v_req_user then raise exception 'T1 FALHOU: detalhe %', v_det; end if;
  v_ok := v_ok || 'T1 ';

  -- T2: usuário inexistente → só com igreja ativa; usuário mascarado
  select id into v_ch from app.churches where status = 'active' order by created_at limit 1;
  select count(*) into v_n0 from app.v39_app_events where church_id = v_ch and kind = 'login_falhou' and user_account_id is null;
  perform app.edge_login_register_event('naoexiste_log1c', 'usuario_inexistente', null);          -- sem igreja: nada
  perform app.edge_login_register_event('naoexiste_log1c', 'usuario_inexistente', v_ch);
  select count(*) into v_n from app.v39_app_events where church_id = v_ch and kind = 'login_falhou' and user_account_id is null;
  if v_n <> v_n0 + 1 then raise exception 'T2 FALHOU: esperado 1 linha, veio %', v_n - v_n0; end if;
  select detail into v_det from app.v39_app_events where church_id = v_ch and kind = 'login_falhou' order by id desc limit 1;
  if v_det <> 'usuário não encontrado · digitado: na*************' then raise exception 'T2 FALHOU: detalhe %', v_det; end if;
  v_ok := v_ok || 'T2 ';

  -- T3: conta ativa travada → uma linha por igreja com acesso ativo, com a conta
  select a.user_account_id into v_ua from app.church_user_access a
   where a.status = 'active' and a.ended_at is null group by 1 having count(*) = 1 limit 1;
  select username into v_ua_user from app.user_accounts where id = v_ua;
  select count(*) into v_n0 from app.v39_app_events where user_account_id = v_ua and kind = 'login_falhou';
  perform app.edge_login_register_event(v_ua_user, 'conta_travada', null);
  select count(*) into v_n from app.v39_app_events where user_account_id = v_ua and kind = 'login_falhou';
  if v_n <> v_n0 + 1 then raise exception 'T3 FALHOU: esperado 1 linha, veio %', v_n - v_n0; end if;
  if (select detail from app.v39_app_events where user_account_id = v_ua order by id desc limit 1) <> 'conta travada por tentativas (10 minutos)'
    then raise exception 'T3 FALHOU: detalhe'; end if;
  v_ok := v_ok || 'T3 ';

  -- T4: motivo inválido ou usuário vazio → nada, sem erro
  select count(*) into v_n0 from app.v39_app_events;
  perform app.edge_login_register_event(v_ua_user, 'qualquer', null);
  perform app.edge_login_register_event(null, 'email_nao_confirmado', null);
  perform app.edge_login_register_event('', 'cadastro_pendente', null);
  select count(*) into v_n from app.v39_app_events;
  if v_n <> v_n0 then raise exception 'T4 FALHOU: gravou % linhas', v_n - v_n0; end if;
  v_ok := v_ok || 'T4 ';

  -- T5: trava de 30 por hora para usuário inexistente
  for v_i in 1..40 loop perform app.edge_login_register_event('robo' || v_i, 'usuario_inexistente', v_ch); end loop;
  select count(*) into v_n from app.v39_app_events where church_id = v_ch and kind = 'login_falhou' and user_account_id is null
     and detail like 'usuário não encontrado%' and occurred_at > now() - interval '1 hour';
  if v_n <> 30 then raise exception 'T5 FALHOU: esperado 30 na hora, veio %', v_n; end if;
  v_ok := v_ok || 'T5 ';

  -- T6: só a Edge (service_role) chama
  if has_function_privilege('anon', 'app.edge_login_register_event(text,text,uuid)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_login_register_event(text,text,uuid)', 'execute')
    then raise exception 'T6 FALHOU: anon/authenticated podem executar'; end if;
  if not has_function_privilege('service_role', 'app.edge_login_register_event(text,text,uuid)', 'execute')
    then raise exception 'T6 FALHOU: service_role sem permissão'; end if;
  v_ok := v_ok || 'T6 ';

  raise exception 'TESTE LOG_1C CONCLUIDO (nada foi gravado): %', v_ok;
end
$t$;
