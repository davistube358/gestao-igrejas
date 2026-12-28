-- LOGIN_ERROS_1: falha do servidor no login passa a aparecer em "Acessos e erros" (motivo servidor_instavel).
-- Teste: tudo é desfeito pelo raise do final. Nada é gravado.
do $t$
declare v_def text; v_antes int; v_depois int; v_acl text; v_user text;
begin
  select proacl::text into v_acl from pg_proc where oid = 'app.edge_login_register_event(text,text,uuid)'::regprocedure;
  v_def := pg_get_functiondef('app.edge_login_register_event(text,text,uuid)'::regprocedure);
  if position('servidor_instavel' in v_def) = 0 then
    if position($q$'senha_temp_vencida') then$q$ in v_def) = 0
       or position($q$when 'conta_travada'        then 'conta travada por tentativas (10 minutos)'$q$ in v_def) = 0 then
      raise exception 'LOGIN_ERROS_1: a função mudou, revisar o script';
    end if;
    v_def := replace(v_def, $q$'senha_temp_vencida') then$q$, $q$'senha_temp_vencida', 'servidor_instavel') then$q$);
    v_def := replace(v_def, $q$when 'conta_travada'        then 'conta travada por tentativas (10 minutos)'$q$,
      $q$when 'conta_travada'        then 'conta travada por tentativas (10 minutos)'$q$
      || chr(10) || $q$      when 'servidor_instavel'    then 'falha do servidor ao entrar (senha não recusada)'$q$);
    execute v_def;
  end if;
  select username into v_user from app.user_accounts ua
   where ua.status = 'active' and exists (select 1 from app.church_user_access a where a.user_account_id = ua.id and a.status = 'active' and a.ended_at is null)
   limit 1;
  select count(*) into v_antes from app.v39_app_events where detail = 'falha do servidor ao entrar (senha não recusada)';
  perform app.edge_login_register_event(v_user, 'servidor_instavel', null);
  select count(*) into v_depois from app.v39_app_events where detail = 'falha do servidor ao entrar (senha não recusada)';
  if v_depois <= v_antes then raise exception 'T1 falhou: evento não gravado'; end if;
  perform app.edge_login_register_event(v_user, 'motivo_qualquer', null);
  if (select count(*) from app.v39_app_events where detail = 'falha do servidor ao entrar (senha não recusada)') <> v_depois then raise exception 'T2 falhou'; end if;
  if (select proacl::text from pg_proc where oid = 'app.edge_login_register_event(text,text,uuid)'::regprocedure) is distinct from v_acl then raise exception 'T3 falhou: permissões mudaram'; end if;
  raise exception 'TESTE LOGIN_ERROS_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok';
end
$t$;
