-- =====================================================================
-- ENCAMINHA_GC_1 · REVERTER
-- Tira o gatilho e as funções. A tabela app.person_gc_routing fica (com o histórico), sem uso: nada é apagado.
-- O app continua funcionando: sem as RPCs, a fila mostra "Encaminhamento em cálculo" como antes.
-- =====================================================================
begin;

-- ENCAMINHA1-REV-BEGIN
drop trigger if exists trg_v39_gc_routing_close on app.growth_group_memberships;
drop function if exists private.v39_gc_routing_close_on_member();
drop function if exists app.v39_gc_route_pending(uuid);
drop function if exists app.v39_gc_routing_list(uuid);
drop function if exists app.v39_gc_routing_return(uuid, uuid, text);
drop function if exists app.v39_gc_routing_reroute(uuid, uuid);
drop function if exists private.v39_gc_route_open(uuid, uuid, uuid, text);
drop function if exists private.v39_gc_route_pick(uuid, uuid);
drop function if exists private.v39_gc_route_candidates(uuid);
drop function if exists private.v39_gc_tipo(text);
drop function if exists private.v39_sexo(text);
drop function if exists private.v39_cidade_chave(text);
-- ENCAMINHA1-REV-END

commit;
