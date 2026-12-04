-- =====================================================================
-- LV_DECISAO_1 · REVERTER (só se precisar desfazer o LV_DECISAO_1)
--   Volta as 5 funções como estavam (LV_VISITA_2). Nada é apagado: colunas e funções novas ficam, sem uso pelo app.
-- =====================================================================
begin;
do $r$
declare r record;
begin
  if to_regclass('private.lvdecisao1_backup') is null then
    raise exception 'LV_DECISAO_1 REVERTER ABORTADO: LV_DECISAO_1 nao esta aplicado';
  end if;
  for r in select fn, def from private.lvdecisao1_backup loop
    execute r.def;
  end loop;
  /* as funcoes novas ficam sem acesso para o app (nada e apagado) */
  revoke all on function app.v39_lv_concluir(uuid, uuid, jsonb), app.v39_lv_decidir(uuid, uuid, jsonb) from authenticated;
  alter table private.lvdecisao1_backup rename to lvdecisao1_backup_revertido;
end
$r$;
commit;
