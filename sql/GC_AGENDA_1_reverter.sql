-- GC_AGENDA_1 REVERTER: remove só a função de leitura (nenhum dado é tocado). O app volta a mostrar "dia não definido".
drop function if exists app.v39_gc_agendas(uuid);
