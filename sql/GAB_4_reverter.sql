-- GAB_4 · reverter: tira as funções de leitura. Nenhum dado é tocado. O front volta sozinho ao comportamento anterior
-- (Gabinete só com a agenda; Relatórios com a contagem antiga). Rodar o arquivo inteiro de uma vez.
set local lock_timeout = '3s';
-->
drop function if exists app.v39_gab_pending(uuid);
-->
drop function if exists app.v39_gab_panel(uuid,text);
-->
drop function if exists app.v39_rel_visitantes(uuid,date,date,date,date);
-->
drop function if exists private.v39_gab_fila(uuid);
-->
notify pgrst, 'reload schema';
