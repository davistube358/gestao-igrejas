-- COM_UX_1: teste. Termina em erro de propósito (desfaz tudo).
do $t$
declare v_def text := pg_get_functiondef('app.atend_broadcast_list(uuid)'::regprocedure);
  v_de text := $s$jsonb_build_object('tipo', b.media_kind, 'nome', b.media_name)$s$;
  v_para text := $s$jsonb_build_object('tipo', b.media_kind, 'nome', b.media_name, 'caminho', b.media_path)$s$;
begin
  if position($s$'caminho', b.media_path$s$ in v_def) > 0 then raise notice 'COM_UX_1 já aplicado'; return; end if;
  if (length(v_def) - length(replace(v_def, v_de, ''))) / length(v_de) <> 1 then
    raise exception 'COM_UX_1: trecho esperado não encontrado em app.atend_broadcast_list'; end if;
  execute replace(v_def, v_de, v_para);
  if position($s$'caminho', b.media_path$s$ in pg_get_functiondef('app.atend_broadcast_list(uuid)'::regprocedure)) = 0 then
    raise exception 'FALHA: a troca não entrou'; end if;
  raise exception 'TESTE COM_UX_1 CONCLUIDO (nada foi gravado): midia.caminho incluído na lista';
end $t$;
