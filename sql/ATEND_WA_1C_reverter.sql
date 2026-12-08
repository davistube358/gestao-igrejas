-- ATEND_WA_1C_reverter (06/12/2026): desfaz a ATEND_WA_1C (funções da Edge "atend" e das telas).
-- Não apaga dados. Aborta se já houver mensagem da equipe enviada pelo celular (sem usuário do app): a regra antiga a recusaria.
-- Antes de reverter, desligue a fila (update private.atend_cfg set ativo = false) e despublique a Edge "atend".

begin;

do $r$
begin
  if to_regprocedure('app.atend_channel_create(uuid,text,text)') is null then raise exception 'ATEND_WA_1C não está aplicado'; end if;
  if exists (select 1 from app.atend_messages where author = 'human' and author_user_account_id is null) then
    raise exception 'ATEND_WA_1C_reverter: já há mensagens da equipe enviadas pelo celular; a regra antiga não pode voltar.';
  end if;

  drop function app.atend_channel_create(uuid, text, text);
  drop function app.atend_channel_manage(uuid);
  drop function app.atend_channel_status(uuid);
  drop function app.atend_settings_save(uuid, jsonb);
  drop function app.atend_settings_get(uuid);
  drop function app.atend_knowledge_list(uuid);
  drop function app.atend_return_to_ai(uuid, uuid);
  drop function app.atend_channel_deactivate(uuid, text);
  drop function app.edge_atend_channel_attach(uuid, text, text);
  drop function app.edge_atend_ai_context(uuid);
  drop function app.edge_atend_ai_reply(uuid, text[], jsonb);
  drop function app.edge_atend_prayer(uuid, text);
  drop function app.edge_atend_need_human(uuid, text, text);
  drop function app.edge_atend_contact_name(uuid, text);
  drop function app.edge_atend_phone_echo(uuid, text, text, text, boolean);
  drop function app.edge_atend_delivery(uuid, text, text);

  alter table app.atend_messages drop constraint atend_messages_human_author_chk;
  alter table app.atend_messages add constraint atend_messages_check1 check (author <> 'human' or author_user_account_id is not null);
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select to_regprocedure('app.atend_channel_create(uuid,text,text)') is null as funcoes_removidas,
       exists (select 1 from pg_constraint where conname = 'atend_messages_check1') as regra_antiga_de_volta,
       not exists (select 1 from pg_constraint where conname = 'atend_messages_human_author_chk') as regra_nova_removida;
