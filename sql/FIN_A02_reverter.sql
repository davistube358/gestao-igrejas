-- FIN_A02: devolve as 19 funções como eram. A função nova fica, sem uso.
begin;
do $volta$
declare r record;
begin
  for r in select def from app.v39_a02_backup loop execute r.def; end loop;
end $volta$;
commit;
