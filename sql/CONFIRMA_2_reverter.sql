-- CONFIRMA_2_reverter: devolve a rota antiga e tira a função nova (a coluna note fica; não apaga histórico)
grant execute on function app.event_rsvp_set(uuid, text, uuid, uuid, text) to authenticated;
drop function if exists app.event_rsvp_confirm(uuid, text, uuid, uuid, text);
-- event_rsvp_list: reaplique a definição de ATEND_WA_4/CONVITE_1 se precisar voltar (os campos novos são só acréscimo)
