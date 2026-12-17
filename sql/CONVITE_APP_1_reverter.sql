-- =====================================================================
-- CONVITE_APP_1 · REVERTER
-- Tira as funções do convite: ninguém cria nem aceita convite. A tabela app.app_invites e as contas já criadas
-- por convite FICAM (nada é apagado). Para invalidar convites pendentes antes de reverter:
--   update app.app_invites set status = 'cancelled', cancelled_at = now(), cancel_reason = 'CONVITE_APP_1 revertido'
--    where status = 'pending';   -- cancelled_by_user_account_id fica nulo (reversão pelo SQL)
-- =====================================================================
drop function if exists app.edge_invite_accept(text, uuid, text, text, text, text);
drop function if exists app.edge_invite_check(text);
drop function if exists app.v39_invite_status(uuid, uuid);
drop function if exists app.v39_invite_cancel(uuid, uuid, text);
drop function if exists app.v39_invite_create(uuid, uuid, text, text);
drop function if exists private.v39_convite_barreira(uuid, uuid);
