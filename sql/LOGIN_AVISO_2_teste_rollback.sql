-- LOGIN_AVISO_2 (teste, nada e gravado): senha temporaria vencida passa a ser registrada com o motivo certo (antes: "conta sem acesso ativo").
do $t$
declare d text; v_user text; v_ua uuid; v_det text;
begin
  d := pg_get_functiondef('app.edge_login_register_event(text,text,uuid)'::regprocedure);
  if position('senha_temp_vencida' in d) = 0 then
    if position('''conta_bloqueada'', ''conta_travada'')' in d) = 0 or position('when ''conta_travada''' in d) = 0 then
      raise exception 'LOGIN_AVISO_2: trecho nao encontrado';
    end if;
    d := replace(d, '''conta_bloqueada'', ''conta_travada'')', '''conta_bloqueada'', ''conta_travada'', ''senha_temp_vencida'')');
    d := replace(d, 'when ''conta_travada''', 'when ''senha_temp_vencida''  then ''senha temporária vencida (72 horas)''' || E'\n      when ''conta_travada''');
    execute d;
  end if;
  select ua.username, ua.id into v_user, v_ua from app.user_accounts ua
    join app.church_user_access a on a.user_account_id = ua.id and a.status = 'active' and a.ended_at is null
   where ua.status = 'active' limit 1;
  perform app.edge_login_register_event(v_user, 'senha_temp_vencida', null);
  select e.detail into v_det from app.v39_app_events e where e.user_account_id = v_ua order by e.id desc limit 1;
  if v_det is distinct from 'senha temporária vencida (72 horas)' then raise exception 'F1: %', v_det; end if;
  perform app.edge_login_register_event(v_user, 'conta_bloqueada', null);
  select e.detail into v_det from app.v39_app_events e where e.user_account_id = v_ua order by e.id desc limit 1;
  if v_det is distinct from 'conta sem acesso ativo' then raise exception 'F2: %', v_det; end if;
  perform app.edge_login_register_event(v_user, 'conta_travada', null);
  select e.detail into v_det from app.v39_app_events e where e.user_account_id = v_ua order by e.id desc limit 1;
  if v_det is distinct from 'conta travada por tentativas (10 minutos)' then raise exception 'F3: %', v_det; end if;
  if has_function_privilege('anon', 'app.edge_login_register_event(text,text,uuid)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_login_register_event(text,text,uuid)', 'execute') then raise exception 'F4: permissao mudou'; end if;
  raise exception 'TESTE LOGIN_AVISO_2 CONCLUIDO (nada foi gravado): tudo ok';
end $t$;
