-- =====================================================================
-- GC_PERM_1B · REVERTER (só se precisar desfazer o GC_PERM_1B)
--   Volta app.v39_save_gc_meeting_summary como estava depois do GC_PERM_1.
-- =====================================================================
begin;
do $r$
declare v_def text;
begin
  select def into v_def from private.gc_perm1b_backup where fn = 'app.v39_save_gc_meeting_summary';
  if v_def is null then raise exception 'GC_PERM_1B REVERTER ABORTADO: GC_PERM_1B nao esta aplicado'; end if;
  execute v_def;
  alter table private.gc_perm1b_backup rename to gc_perm1b_backup_revertido;
end
$r$;
commit;
