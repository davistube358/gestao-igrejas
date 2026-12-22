-- LV_LIDER_GC_1: volta a funcao anterior
begin;
do $r$
declare d text;
begin
  select def into d from private.lvgc1_backup where nome = 'v39_save_life_home';
  if d is null then raise exception 'sem copia para restaurar'; end if;
  execute d;
end $r$;
drop function if exists private.v39_lv_lider_da_casa(uuid, uuid);
drop function if exists private.v39_lv_gc_origem(uuid, uuid, uuid);
notify pgrst, 'reload schema';
commit;
