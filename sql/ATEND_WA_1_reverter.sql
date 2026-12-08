-- ATEND_WA_1_reverter (06/12/2026): desfaz a ATEND_WA_1 (módulo Atendimento WhatsApp + IA).
-- Só roda se o módulo ainda não tiver uso real: aborta se houver qualquer canal, contato, conversa, mensagem
-- ou envio automático (nada que tenha histórico é apagado).
-- Remove: RPCs e funções atend_*, as 12 tabelas app.atend_*, as 4 permissões atend.* e o módulo "atendimento"
-- (com as linhas de nível e de menu ligadas a eles).

begin;

do $r$
begin
  if to_regclass('app.atend_channels') is null then raise exception 'ATEND_WA_1 não está aplicado'; end if;
  if exists (select 1 from app.atend_channels) or exists (select 1 from app.atend_contacts)
     or exists (select 1 from app.atend_messages) or exists (select 1 from app.atend_auto_sends) then
    raise exception 'ATEND_WA_1_reverter: o módulo já tem dados (canal, contato, mensagem ou envio). Desative em vez de reverter.';
  end if;

  -- funções (app e private)
  drop function app.atend_automations_list(uuid);
  drop function app.atend_automation_save(uuid, jsonb);
  drop function app.edge_atend_enqueue_auto(uuid, text, uuid, text, text, timestamptz);
  drop function app.atend_inbox(uuid, text);
  drop function app.atend_conversation_messages(uuid, uuid, integer);
  drop function app.atend_reply(uuid, uuid, text, boolean);
  drop function app.atend_close(uuid, uuid, text);
  drop function app.atend_mark_sensitive(uuid, uuid, text, text);
  drop function app.atend_contact_link(uuid, uuid, uuid, text);
  drop function app.atend_contact_promote_visitor(uuid, uuid, text);
  drop function app.atend_knowledge_save(uuid, jsonb);
  drop function app.edge_atend_channel_by_hash(text);
  drop function app.edge_atend_inbound(uuid, text, text, text, text, text, text);
  drop function app.edge_atend_channel_event(uuid, text, text, timestamptz, jsonb);
  drop function app.edge_atend_claim_outbound(integer);
  drop function app.edge_atend_mark_outbound(uuid, boolean, text, text);
  drop function app.edge_atend_reserve_ai(uuid, timestamptz);
  drop function app.edge_atend_ai_usage(uuid, bigint, bigint, numeric);
  drop function private.atend_retention_run();
  drop function private.atend_ai_situation(uuid);
  drop function private.atend_log(uuid, text, uuid, text, text, jsonb);
  drop function private.atend_need(uuid, text);
  drop function private.atend_match(uuid, text);
  drop function private.atend_phone_keys(text);

  -- tabelas (dependentes primeiro)
  drop table app.atend_auto_sends;
  drop table app.atend_automations;
  drop table app.atend_automation_catalog;
  drop table app.atend_history;
  drop table app.atend_ai_usage;
  drop table app.atend_knowledge;
  drop table app.atend_messages;
  drop table app.atend_conversations;
  drop table app.atend_contacts;
  drop table app.atend_channel_events;
  drop table app.atend_channels;
  drop table app.atend_settings;

  -- permissões, níveis, menu e módulo
  delete from app.level_permission_defaults where permission_id in (select id from app.permissions where code like 'atend.%');
  delete from app.access_module_functions where module_code = 'atendimento';
  delete from app.level_modules where module_code = 'atendimento';
  delete from app.access_modules where code = 'atendimento';
  delete from app.permissions where code like 'atend.%';
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from pg_tables where schemaname = 'app' and tablename like 'atend\_%') = 0 as tabelas_removidas,
       not exists (select 1 from app.permissions where code like 'atend.%') as permissoes_removidas,
       not exists (select 1 from app.access_modules where code = 'atendimento') as modulo_removido,
       to_regprocedure('private.atend_need(uuid,text)') is null as funcoes_removidas;
