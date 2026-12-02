-- =====================================================================
-- FUSO_1 · VERIFICAÇÃO (rodar DEPOIS de aplicar e reiniciar o projeto; só leitura)
--   Esperado: fuso = America/Sao_Paulo; hoje_banco = hoje_brasilia; config_banco com timezone=America/Sao_Paulo.
-- =====================================================================
select current_setting('TimeZone') as fuso,
       current_date as hoje_banco,
       (now() at time zone 'America/Sao_Paulo')::date as hoje_brasilia,
       current_date = (now() at time zone 'America/Sao_Paulo')::date as ok,
       to_jsonb(now()) as hora_como_sai_para_o_app,
       (select array_to_string(s.setconfig, '; ') from pg_db_role_setting s join pg_database d on d.oid = s.setdatabase
         where d.datname = current_database() and s.setrole = 0) as config_banco;
