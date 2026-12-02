-- =====================================================================
-- EMAIL_CADASTRO_1 · REVERTER
--   Tira os gatilhos e as funções. A fila app.outbound_messages e o histórico de envios ficam como estão.
--   Depois de reverter, a aprovação volta a aceitar e-mail não confirmado e o e-mail de aprovação não é mais enfileirado.
-- =====================================================================
begin;
-- EMAIL1-REVERTER-BEGIN
drop trigger if exists access_requests_email_guard on app.access_requests;
drop trigger if exists access_requests_approved_mail on app.access_requests;
drop function if exists private.v39_access_email_guard();
drop function if exists private.v39_access_approved_mail();
drop function if exists app.v39_access_requests_email_status(uuid);
drop function if exists app.edge_outbound_claim(integer);
drop function if exists app.edge_outbound_mark(uuid, text, text, text);
-- EMAIL1-REVERTER-END
commit;
