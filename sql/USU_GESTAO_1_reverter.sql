-- USU_GESTAO_1 · REVERTER (remove só as funções novas; contas já revogadas continuam revogadas — nada é desfeito em dados)
begin;
drop function if exists app.edge_usu_excluir(uuid, uuid, text);
drop function if exists app.edge_usu_pedido_email(uuid, uuid, text);
drop function if exists app.edge_usu_pedido(uuid, uuid, boolean);
drop function if exists private.usu1_ator(uuid);
commit;
