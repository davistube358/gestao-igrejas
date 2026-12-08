-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- CAD_LIDER_1 · REVERTER
-- Volta approve_access_request e list_access_requests ao texto de antes e tira as funções novas (_v5 do cadastro,
-- _v4 da liberação e v39_nivel_lidera). A coluna access_requests.requested_gc_as_leader FICA (nada é apagado): sem as
-- funções, ninguém lê nem grava nela. Antes de reverter, volte a Edge auth e o front para a versão anterior
-- (senão o cadastro cai na _v4 sozinho, que continua existindo, e a liberação cai na _v3).
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;

do $p$
declare d text;
  v_new text := 'if (v_req.requested_gc_as_leader is null and v_code = ''leader'') or (v_req.requested_gc_as_leader is true and private.v39_nivel_lidera(p_profile_id)) then   /* CAD_LIDER_1 */';
begin
  d := pg_get_functiondef('app.approve_access_request(uuid,uuid,text,uuid,uuid,text,text)'::regprocedure);
  if position(v_new in d) = 0 then raise notice 'approve_access_request já estava sem o CAD_LIDER_1'; return; end if;
  execute replace(d, v_new, 'if v_code = ''leader'' then');
end $p$;

do $p$
declare d text; v_new text := ' ''requested_gc_as_leader'', x.requested_gc_as_leader,';
begin
  d := pg_get_functiondef('app.list_access_requests(uuid,text,integer,integer)'::regprocedure);
  if position(v_new in d) = 0 then raise notice 'list_access_requests já estava sem o CAD_LIDER_1'; return; end if;
  execute replace(d, v_new, '');
end $p$;

drop function if exists app.v39_access_approve_v4(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb, boolean);
drop function if exists app.edge_create_access_request_with_consent_v5(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb, boolean);
drop function if exists private.v39_nivel_lidera(uuid);

notify pgrst, 'reload schema';
commit;
