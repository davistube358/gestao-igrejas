-- =====================================================================
-- CAD_IGREJA_1 · Escolher a igreja na tela "Solicitar acesso" · REVERTER
-- Tira as funções novas. A configuração cadastro.public_signup fica em app.church_settings apenas INATIVADA
-- (nada é apagado). Sem as funções, a Edge volta a usar só a igreja configurada nela (DEFAULT_CHURCH_ID).
-- =====================================================================
begin;

-- CADIGREJA1-REVERTER-BEGIN
drop function if exists app.v39_signup_church_set(uuid, boolean);
drop function if exists app.v39_signup_church_get(uuid);
drop function if exists app.edge_signup_churches();
drop function if exists app.edge_signup_church_ok(uuid);
drop function if exists private.v39_signup_church_ok(uuid);
drop function if exists private.v39_signup_church_flag(uuid);
update app.church_settings set is_active = false, updated_at = now() where setting_key = 'cadastro.public_signup' and is_active;
-- CADIGREJA1-REVERTER-END

commit;

-- VERIFICACAO (deve dar tudo true)
select
  (select count(*) = 0 from pg_proc where proname in ('edge_signup_churches','edge_signup_church_ok','v39_signup_church_get','v39_signup_church_set',
                                                      'v39_signup_church_ok','v39_signup_church_flag')) as funcoes_removidas,
  (select count(*) = 0 from app.church_settings where setting_key = 'cadastro.public_signup' and is_active) as configuracao_inativa;
