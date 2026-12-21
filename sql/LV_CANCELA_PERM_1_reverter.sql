-- LV_CANCELA_PERM_1: volta a funcao anterior (mantem LV_LIDER_GC_1)
begin;
do $r$
declare d text;
begin
  select def into d from private.lvgc1_backup where nome = 'v39_save_life_home_antes_cancela';
  if d is null then raise exception 'sem copia para restaurar'; end if;
  execute d;
end $r$;
notify pgrst, 'reload schema';
commit;
