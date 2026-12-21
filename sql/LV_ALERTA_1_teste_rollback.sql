-- LV_ALERTA_1: visita nao executada de casa cancelada/concluida deixa de ficar "em aberto" para sempre.
-- app.v39_lv_relatorio: fora do periodo, so entram avisos abertos de casas ainda em acompanhamento;
-- dentro do periodo o historico continua, agora com 'situacao' (status do acompanhamento).
-- Nenhum dado e alterado.
-- TESTE COM ROLLBACK: termina em excecao de proposito.
do $t$
declare
  v_def text;
  v_a1 text := $s$'resolvidaEm', al.resolved_at,$s$;
  v_n1 text := $s$'situacao', j.status, 'resolvidaEm', al.resolved_at,$s$;
  v_a2 text := $s$(al.expected_until between v_de and v_ate or al.resolved_at is null)$s$;
  v_n2 text := $s$(al.expected_until between v_de and v_ate or (al.resolved_at is null and j.status not in ('cancelled', 'completed')))$s$;
  v_ch uuid; v_j uuid; v_fim date; v_au uuid; r record; v_r jsonb; v_antes jsonb; v_depois jsonb; v_fora_antes jsonb; v_fora jsonb; v_de date; v_ate date;
begin
  select al.church_id, j.id, al.expected_until into v_ch, v_j, v_fim
    from app.life_home_visit_alerts al join app.life_home_journeys j on j.id = al.journey_id
   where al.alert_level = 1 and al.resolved_at is null and j.status = 'cancelled' order by al.created_at desc limit 1;
  if v_j is null then raise exception 'FALHOU: sem caso de casa cancelada com aviso aberto para testar'; end if;
  v_ate := private.v39_lv_hoje(); v_de := v_ate - 30;
  for r in select auth_user_id from app.user_accounts where auth_user_id is not null loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.auth_user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', r.auth_user_id::text, true);
    begin
      v_r := app.v39_lv_relatorio(v_ch, v_de, v_ate);
      if v_r->'naoExecutadas' @> jsonb_build_array(jsonb_build_object('journeyId', v_j)) then v_au := r.auth_user_id; v_antes := v_r; exit; end if;
    exception when others then null;
    end;
  end loop;
  if v_au is null then raise exception 'FALHOU: nenhum usuario enxerga o caso'; end if;
  v_fora_antes := app.v39_lv_relatorio(v_ch, v_fim + 1, greatest(v_ate, v_fim + 1));

  v_def := pg_get_functiondef('app.v39_lv_relatorio(uuid, date, date)'::regprocedure);
  if position('''situacao'', j.status' in v_def) > 0 then raise exception 'LV_ALERTA_1 ja aplicado'; end if;
  if position(v_a1 in v_def) = 0 or position(v_a2 in v_def) = 0 then raise exception 'LV_ALERTA_1: a funcao mudou; revisar o script'; end if;
  execute replace(replace(v_def, v_a1, v_n1), v_a2, v_n2);

  v_depois := app.v39_lv_relatorio(v_ch, v_de, v_ate);
  v_fora := app.v39_lv_relatorio(v_ch, v_fim + 1, greatest(v_ate, v_fim + 1));
  -- T1 antes: aparecia mesmo fora do periodo
  if not v_fora_antes->'naoExecutadas' @> jsonb_build_array(jsonb_build_object('journeyId', v_j)) then raise exception 'FALHOU T1'; end if;
  -- T2 depois: fora do periodo nao aparece
  if v_fora->'naoExecutadas' @> jsonb_build_array(jsonb_build_object('journeyId', v_j)) then raise exception 'FALHOU T2'; end if;
  -- T3 dentro do periodo o historico continua, marcado como cancelada
  if v_fim between v_de and v_ate and not v_depois->'naoExecutadas' @> jsonb_build_array(jsonb_build_object('journeyId', v_j, 'situacao', 'cancelled'))
    then raise exception 'FALHOU T3'; end if;
  -- T4 casas em acompanhamento: mesmos itens de antes
  if (select coalesce(jsonb_agg(e - 'situacao' order by e::text), '[]') from jsonb_array_elements(v_depois->'naoExecutadas') e
        join app.life_home_journeys j on j.id = (e->>'journeyId')::uuid and j.status not in ('cancelled', 'completed'))
     is distinct from
     (select coalesce(jsonb_agg(e order by e::text), '[]') from jsonb_array_elements(v_antes->'naoExecutadas') e
        join app.life_home_journeys j on j.id = (e->>'journeyId')::uuid and j.status not in ('cancelled', 'completed'))
    then raise exception 'FALHOU T4'; end if;
  -- T5 visitas registradas nao mudam e o resumo acompanha a lista
  if v_depois->'visitas' is distinct from v_antes->'visitas'
     or (v_depois->'resumo'->>'naoExecutadas')::int <> jsonb_array_length(v_depois->'naoExecutadas') then raise exception 'FALHOU T5'; end if;
  raise exception 'TESTE LV_ALERTA_1 CONCLUIDO (nada foi gravado): T1-T5 ok; fora do periodo antes=% depois=%',
    jsonb_array_length(v_fora_antes->'naoExecutadas'), jsonb_array_length(v_fora->'naoExecutadas');
end $t$;
