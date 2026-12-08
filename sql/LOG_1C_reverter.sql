-- LOG_1C reverter: remove a função. As linhas já gravadas em app.v39_app_events ficam (saem na guarda de 90 dias).
-- Reverta a Edge auth antes (ou junto): sem a função, a chamada da Edge só falha calada.
begin;
drop function if exists app.edge_login_register_event(text, text, uuid);
commit;
