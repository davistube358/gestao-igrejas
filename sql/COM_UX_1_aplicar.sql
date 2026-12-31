-- COM_UX_1: a lista de comunicados passa a devolver o caminho do anexo (midia.caminho), para "Replanejar" e
-- "Editar e enviar de novo" levarem o mesmo arquivo. Só atend.manage lê a lista (regra atual, inalterada).
-- Reverter: trocar de volta o mesmo trecho.
do $t$
declare v_def text := pg_get_functiondef('app.atend_broadcast_list(uuid)'::regprocedure);
  v_de text := $s$jsonb_build_object('tipo', b.media_kind, 'nome', b.media_name)$s$;
  v_para text := $s$jsonb_build_object('tipo', b.media_kind, 'nome', b.media_name, 'caminho', b.media_path)$s$;
begin
  if position($s$'caminho', b.media_path$s$ in v_def) > 0 then raise notice 'COM_UX_1 já aplicado'; return; end if;
  if (length(v_def) - length(replace(v_def, v_de, ''))) / length(v_de) <> 1 then
    raise exception 'COM_UX_1: trecho esperado não encontrado em app.atend_broadcast_list'; end if;
  execute replace(v_def, v_de, v_para);
end $t$;
