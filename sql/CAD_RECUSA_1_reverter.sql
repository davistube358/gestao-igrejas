-- =====================================================================
-- CAD_RECUSA_1 · REVERTER: tira a função. Quem foi recusado volta a não conseguir se cadastrar com o mesmo e-mail.
-- =====================================================================
begin;
-- RECUSA1-REVERTER-BEGIN
drop function if exists app.edge_signup_reuse_auth(text);
-- RECUSA1-REVERTER-END
commit;
