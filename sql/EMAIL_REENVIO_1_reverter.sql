-- EMAIL_REENVIO_1 — REVERTER: cancela os reenvios que ainda estão na fila (os já enviados não voltam).
-- Nada é apagado: a mensagem fica como 'cancelled', com data.
update app.outbound_messages
   set status = 'cancelled', cancelled_at = now(), failure_reason = coalesce(failure_reason, 'EMAIL_REENVIO_1 revertido')
 where channel_type = 'email' and status = 'queued' and source_type = 'access_request'
   and created_by_user_account_id = '59486bd2-df4f-4a29-92ac-f72a3f307d4f'
   and template_code is null and queued_at >= date '2026-12-06';
