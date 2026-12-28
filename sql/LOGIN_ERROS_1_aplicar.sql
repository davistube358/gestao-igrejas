-- LOGIN_ERROS_1: falha do servidor no login passa a aparecer em "Acessos e erros" (motivo servidor_instavel).
do $a$
declare v_def text;
begin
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
end
$a$;
