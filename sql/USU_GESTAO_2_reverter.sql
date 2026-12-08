-- USU_GESTAO_2 · REVERTER: tira o trecho do v39_save_person e remove a função auxiliar.
-- Não desfaz exclusões já feitas (usuários revogados continuam revogados; reativar exige novo cadastro ou SQL manual).
begin;
do $r$
declare
  c_patch constant text := E'    perform private.usu2_pessoa_excluida(p_church_id, v_id, v_actor);   /* USU_GESTAO_2 */\r\n';
  v_def text;
begin
  v_def := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position(c_patch in v_def) > 0 then execute replace(v_def, c_patch, ''); end if;
end $r$;
drop function if exists private.usu2_pessoa_excluida(uuid, uuid, uuid);
commit;
