-- LOGIN_AVISO_2: senha temporaria vencida passa a ser registrada com o motivo certo (antes: "conta sem acesso ativo").
do $p$
declare d text;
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
end $p$;
