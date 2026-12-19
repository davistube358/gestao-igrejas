-- ENVIO_24H_1 (teste): fim da janela de envio passa a aceitar de 14h a 24h. Nada é gravado (a exceção final desfaz tudo).
do $t$
declare v_n integer; v_ruim smallint; v_falhou boolean;
begin
  alter table app.atend_settings drop constraint atend_settings_auto_window_end_check;
  alter table app.atend_settings add constraint atend_settings_auto_window_end_check check (auto_window_end between 14 and 24);

  update app.atend_settings set auto_window_end = 23;
  update app.atend_settings set auto_window_end = 24;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'FALHA: nenhuma linha em atend_settings para testar'; end if;

  foreach v_ruim in array array[13, 25]::smallint[] loop
    v_falhou := false;
    begin
      update app.atend_settings set auto_window_end = v_ruim;
    exception when check_violation then v_falhou := true;
    end;
    if not v_falhou then raise exception 'FALHA: aceitou fim = %', v_ruim; end if;
  end loop;

  -- com fim 24, a última hora do dia (23h) continua dentro da janela
  if exists (select 1 from app.atend_settings where 23 >= coalesce(auto_window_end, 21)) then
    raise exception 'FALHA: 23h ficaria fora da janela';
  end if;

  raise exception 'TESTE ENVIO_24H_1 CONCLUIDO (nada foi gravado): 23 e 24 aceitos, 13 e 25 recusados, % linha(s).', v_n;
end
$t$;
