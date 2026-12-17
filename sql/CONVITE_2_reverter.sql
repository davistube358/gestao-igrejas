-- CONVITE_2_reverter: remove a função (não há dados a desfazer).
drop function if exists app.event_audience_people(uuid, text, uuid);
