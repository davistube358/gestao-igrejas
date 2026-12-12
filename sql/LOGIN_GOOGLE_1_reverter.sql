-- LOGIN_GOOGLE_1 · REVERTER (o "Entrar com Google" volta a dar erro 500)
begin;
drop function if exists app.edge_google_pedido(uuid);
commit;
