-- ATEND_ETQ_1_teste_rollback: atend_points_mode passa a devolver também 'canal' (filaLigada, numeroConectado, pausada) e 'nomes'.
-- Testa dentro de uma transação e desfaz tudo.
--   T1 chaves antigas e novas; T2 usuário de outra igreja barrado; T3 sem login barrado; T4 privilégios.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_ETQ_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_au text; v_fora text; v_r text; v_res text := ''; v_antes jsonb; v_depois jsonb;
begin
  if to_regprocedure('private.evmsg_canal(uuid)') is null then raise exception 'TESTE ATEND_ETQ_1: falta a ATEND_WA_4'; end if;
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  select ua.auth_user_id::text into v_au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
   where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null limit 1;
  select ua.auth_user_id::text into v_fora from app.user_accounts ua
   where ua.status = 'active' and ua.auth_user_id is not null
     and not exists (select 1 from app.church_user_access x where x.user_account_id = ua.id and x.church_id = v_ch and x.status = 'active') limit 1;
  if v_au is null then raise exception 'TESTE ATEND_ETQ_1: falta usuário da igreja'; end if;
  v_antes := pg_temp.g_como(v_au, format('select app.atend_points_mode(%L)::text', v_ch))::jsonb;

  -- ATEND_ETQ_1: a etiqueta "Envio automático ligado" nos módulos precisa saber se o número da igreja está enviando de fato
  -- (fila ligada, número conectado, sem pausa) e o nome de cada ponto. As chaves antigas (pausada, pontos) continuam iguais.
  create or replace function app.atend_points_mode(p_church_id uuid)
  returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
  begin
    if app.current_user_account_id() is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a igreja'); end if;
    return jsonb_build_object(
      'pausada', coalesce((select auto_paused from app.atend_settings where church_id = p_church_id), false),
      'pontos', coalesce((select jsonb_object_agg(c.code, coalesce(a.mode, 'manual'))
                            from app.atend_automation_catalog c
                            left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
                           where c.is_active and c.listed), '{}'::jsonb),
      'nomes', coalesce((select jsonb_object_agg(c.code, c.name) from app.atend_automation_catalog c where c.is_active and c.listed), '{}'::jsonb),
      'canal', private.evmsg_canal(p_church_id));
  end $f$;
  revoke all on function app.atend_points_mode(uuid) from public, anon;
  grant execute on function app.atend_points_mode(uuid) to authenticated;

  -- T1: chaves antigas iguais, novas presentes
  v_depois := pg_temp.g_como(v_au, format('select app.atend_points_mode(%L)::text', v_ch))::jsonb;
  if v_depois -> 'pontos' is distinct from v_antes -> 'pontos' or v_depois -> 'pausada' is distinct from v_antes -> 'pausada' then raise exception 'T1: chaves antigas mudaram'; end if;
  if jsonb_typeof(v_depois -> 'canal' -> 'filaLigada') <> 'boolean' or jsonb_typeof(v_depois -> 'canal' -> 'numeroConectado') <> 'boolean' then raise exception 'T1: canal % ', v_depois -> 'canal'; end if;
  if (v_depois -> 'nomes' ->> 'gc_falta_ausente') is null then raise exception 'T1: nomes %', v_depois -> 'nomes'; end if;
  v_res := v_res || 'T1 ';
  -- T2: outra igreja
  if v_fora is not null then
    v_r := pg_temp.g_como(v_fora, format('select app.atend_points_mode(%L)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: %', v_r; end if;
  end if;
  v_res := v_res || 'T2 ';
  -- T3: sem login
  v_r := pg_temp.g_como('00000000-0000-0000-0000-000000000000', format('select app.atend_points_mode(%L)::text', v_ch));
  if v_r not like 'X:%' then raise exception 'T3: %', v_r; end if;
  v_res := v_res || 'T3 ';
  -- T4: privilégios
  if has_function_privilege('anon', 'app.atend_points_mode(uuid)', 'execute') then raise exception 'T4: anon executa'; end if;
  if not has_function_privilege('authenticated', 'app.atend_points_mode(uuid)', 'execute') then raise exception 'T4: authenticated sem execute'; end if;
  v_res := v_res || 'T4';

  raise exception 'TESTE ATEND_ETQ_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
