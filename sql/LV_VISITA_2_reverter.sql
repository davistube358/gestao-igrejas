-- =====================================================================
-- LV_VISITA_2 · REVERTER (só se precisar desfazer o LV_VISITA_2)
--   Volta as 6 funções como estavam no LV_VISITA_1. Nada é apagado: as colunas novas ficam com o que já foi gravado, sem uso.
--   Depois de reverter, o LV_VISITA_2 não pode ser aplicado de novo sem ajuste (as colunas já existem).
-- =====================================================================
begin;
do $r$
declare r record;
begin
  if to_regclass('private.lvvisita2_backup') is null then
    raise exception 'LV_VISITA_2 REVERTER ABORTADO: LV_VISITA_2 nao esta aplicado';
  end if;
  for r in select fn, def from private.lvvisita2_backup loop
    execute r.def;
  end loop;
  alter table private.lvvisita2_backup rename to lvvisita2_backup_revertido;
end
$r$;
commit;
