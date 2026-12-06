-- LOG_1B teste com rollback: aplica, testa e desfaz tudo (raise exception no fim). Nada é gravado.
begin;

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

do $t$
declare
  v_um uuid; v_multi uuid; v_nmulti int; v_ev0 bigint; v_ev bigint; v_le0 bigint; v_le bigint;
  v_det text; v_i int; v_ok text := '';
begin
  -- conta com 1 igreja ativa e conta com mais de uma (se houver)
  select a.user_account_id into v_um from app.church_user_access a
   where a.status='active' and a.ended_at is null group by 1 having count(*)=1 limit 1;
  select a.user_account_id, count(*) into v_multi, v_nmulti from app.church_user_access a
   where a.status='active' and a.ended_at is null group by 1 having count(*)>1 limit 1;
  if v_um is null then raise exception 'T0 FALHOU: nenhuma conta com acesso ativo'; end if;
  delete from private.auth_login_state where user_account_id in (v_um, v_multi);   -- começa do zero (desfeito no fim)

  -- T1: 1ª senha errada → bloqueio conta 1 e log grava 1 linha "tentativa 1 de 5"
  select count(*) into v_ev0 from app.v39_app_events where user_account_id=v_um and kind='login_falhou';
  select count(*) into v_le0 from private.auth_login_events where user_account_id=v_um and event_type='failure';
  perform app.edge_login_register_failure(v_um, 'fp-teste-log1b');
  select count(*) into v_ev from app.v39_app_events where user_account_id=v_um and kind='login_falhou';
  select count(*) into v_le from private.auth_login_events where user_account_id=v_um and event_type='failure';
  if v_le <> v_le0+1 then raise exception 'T1 FALHOU: bloqueio não contou (% → %)', v_le0, v_le; end if;
  if (select failed_attempts from private.auth_login_state where user_account_id=v_um) <> 1 then raise exception 'T1 FALHOU: failed_attempts'; end if;
  if v_ev <> v_ev0+1 then raise exception 'T1 FALHOU: log % → %', v_ev0, v_ev; end if;
  select detail into v_det from app.v39_app_events where user_account_id=v_um and kind='login_falhou' order by id desc limit 1;
  if v_det <> 'senha incorreta · tentativa 1 de 5' then raise exception 'T1 FALHOU: detalhe %', v_det; end if;
  v_ok := v_ok || 'T1 ';

  -- T2: até a 5ª → conta bloqueada, detalhe diz bloqueio
  for v_i in 2..5 loop perform app.edge_login_register_failure(v_um, null); end loop;
  if (select locked_until from private.auth_login_state where user_account_id=v_um) <= now() then raise exception 'T2 FALHOU: não bloqueou'; end if;
  select detail into v_det from app.v39_app_events where user_account_id=v_um and kind='login_falhou' order by id desc limit 1;
  if v_det <> 'senha incorreta · conta bloqueada por 10 minutos' then raise exception 'T2 FALHOU: detalhe %', v_det; end if;
  select count(*) into v_ev from app.v39_app_events where user_account_id=v_um and kind='login_falhou';
  if v_ev <> v_ev0+5 then raise exception 'T2 FALHOU: esperado % linhas, veio %', v_ev0+5, v_ev; end if;
  v_ok := v_ok || 'T2 ';

  -- T3: conta com mais de uma igreja → uma linha por igreja ativa, cada uma na sua igreja
  if v_multi is not null then
    select count(*) into v_ev0 from app.v39_app_events where user_account_id=v_multi and kind='login_falhou';
    perform app.edge_login_register_failure(v_multi, null);
    select count(*) into v_ev from app.v39_app_events where user_account_id=v_multi and kind='login_falhou';
    if v_ev <> v_ev0 + v_nmulti then raise exception 'T3 FALHOU: % igrejas, % linhas', v_nmulti, v_ev - v_ev0; end if;
    if exists (select 1 from app.v39_app_events e where e.user_account_id=v_multi and e.kind='login_falhou'
                and not exists (select 1 from app.church_user_access a where a.user_account_id=v_multi and a.church_id=e.church_id and a.status='active' and a.ended_at is null))
      then raise exception 'T3 FALHOU: linha em igreja sem acesso'; end if;
    v_ok := v_ok || 'T3(' || v_nmulti || ' igrejas) ';
  else v_ok := v_ok || 'T3(sem conta multi, pulado) '; end if;

  -- T4: se o log falhar, o bloqueio continua (simula: tabela de log inacessível por trigger que dá erro)
  create function pg_temp.log1b_quebra() returns trigger language plpgsql as $q$ begin raise exception 'quebrado'; end $q$;
  create trigger log1b_quebra before insert on app.v39_app_events for each row execute function pg_temp.log1b_quebra();
  select count(*) into v_le0 from private.auth_login_events where user_account_id=v_um and event_type='failure';
  perform app.edge_login_register_failure(v_um, null);
  select count(*) into v_le from private.auth_login_events where user_account_id=v_um and event_type='failure';
  if v_le <> v_le0+1 then raise exception 'T4 FALHOU: bloqueio não contou com o log quebrado'; end if;
  drop trigger log1b_quebra on app.v39_app_events;
  v_ok := v_ok || 'T4 ';

  -- T5: permissões iguais (só a Edge, via service_role, chama)
  if has_function_privilege('anon', 'app.edge_login_register_failure(uuid,text)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_login_register_failure(uuid,text)', 'execute')
    then raise exception 'T5 FALHOU: anon/authenticated podem executar'; end if;
  if not has_function_privilege('service_role', 'app.edge_login_register_failure(uuid,text)', 'execute')
    then raise exception 'T5 FALHOU: service_role não executa'; end if;
  v_ok := v_ok || 'T5 ';

  raise exception 'TESTE LOG_1B CONCLUIDO (nada foi gravado): %', v_ok;
end
$t$;
