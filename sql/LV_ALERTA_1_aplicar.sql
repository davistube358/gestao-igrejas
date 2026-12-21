-- LV_ALERTA_1: visita nao executada de casa cancelada/concluida deixa de ficar "em aberto" para sempre.
-- app.v39_lv_relatorio: fora do periodo, so entram avisos abertos de casas ainda em acompanhamento;
-- dentro do periodo o historico continua, agora com 'situacao' (status do acompanhamento).
-- Nenhum dado e alterado.
do $m$
declare
  v_def text;
  v_a1 text := $s$'resolvidaEm', al.resolved_at,$s$;
  v_n1 text := $s$'situacao', j.status, 'resolvidaEm', al.resolved_at,$s$;
  v_a2 text := $s$(al.expected_until between v_de and v_ate or al.resolved_at is null)$s$;
  v_n2 text := $s$(al.expected_until between v_de and v_ate or (al.resolved_at is null and j.status not in ('cancelled', 'completed')))$s$;
begin
  v_def := pg_get_functiondef('app.v39_lv_relatorio(uuid, date, date)'::regprocedure);
  if position('''situacao'', j.status' in v_def) > 0 then raise exception 'LV_ALERTA_1 ja aplicado'; end if;
  if position(v_a1 in v_def) = 0 or position(v_a2 in v_def) = 0 then raise exception 'LV_ALERTA_1: a funcao mudou; revisar o script'; end if;
  execute replace(replace(v_def, v_a1, v_n1), v_a2, v_n2);
end $m$;
