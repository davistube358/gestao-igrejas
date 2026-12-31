-- Gerado por sql/gerar_fin_p6.py. Não editar à mão.
-- Volta as 4 funções ao corpo guardado antes do FIN_P6. Vínculos de convênio já migrados permanecem.
begin;
do $wrap$
declare r record;
begin
for r in select def from app.v39_fin_p6_backup loop execute r.def; end loop;
end $wrap$;
commit;
