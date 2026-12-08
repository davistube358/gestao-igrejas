-- CONF_EMAIL_1 reverter: remove a função. Históricos e auditorias já gravados ficam.
-- Reverta a Edge auth junto (sem a função, o botão responde 'Função ainda não ativada').
begin;
drop function if exists app.edge_usu_pedido_confirmar_email(uuid, uuid, text, text, boolean);
commit;
