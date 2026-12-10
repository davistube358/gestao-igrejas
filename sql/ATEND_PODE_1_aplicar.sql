-- ATEND_PODE_1: o app pergunta "posso ver o Atendimento?" sem provocar erro.
-- Hoje o módulo Atendimento descobre o acesso chamando app.atend_channel_status, que responde PERMISSION_DENIED
-- para quem não tem atend.conversations.view (8 erros em 09/12/2026, um por abertura do app). Esta função usa
-- exatamente a mesma regra de private.atend_need (conta ativa, acesso à igreja e private.v39_pode), mas devolve
-- true/false. Não muda tabela nem permissão; não devolve dado nenhum além do sim/não da própria pessoa.
-- Teste antes: sql/ATEND_PODE_1_teste_rollback.sql. Reverter: sql/ATEND_PODE_1_reverter.sql.
begin;

create or replace function app.atend_pode_ver(p_church_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select app.current_user_account_id() is not null and p_church_id is not null
     and coalesce(app.v39_has_church_access(p_church_id), false)
     and coalesce(private.v39_pode(p_church_id, 'atend.conversations.view'), false)
$function$;

comment on function app.atend_pode_ver(uuid) is
  'ATEND_PODE_1: mesma regra de private.atend_need(church, atend.conversations.view), devolvendo true/false (o app consulta sem gerar PERMISSION_DENIED).';

revoke all on function app.atend_pode_ver(uuid) from public, anon;
grant execute on function app.atend_pode_ver(uuid) to authenticated, service_role;

commit;
