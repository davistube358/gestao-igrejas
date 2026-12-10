-- ATEND_IA_1_teste_rollback: chave Ligar/Desligar a IA dos atendimentos.
-- Testa dentro de uma transação e desfaz tudo.
--   T1 desligar sem motivo; T2 sem permissão; T3 ligar; T4 desligar passa as conversas para a equipe;
--   T5 mensagem com a IA desligada vai para a equipe; T6 franquia zerada vai para a equipe, com franquia a IA responde;
--   T7 desligar pelos ajustes; T8 canal novo nasce com a escolha dos ajustes; T9 privilégios.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_IA_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8 T9
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_k uuid; v_ct uuid; v_cv uuid; v_r text; v_j jsonb; v_res text := ''; v_fone text := '5599' || lpad((floor(random() * 1e9))::bigint::text, 9, '0');
begin
  if to_regprocedure('app.atend_settings_save(uuid,jsonb)') is null then raise exception 'TESTE ATEND_IA_1: falta a ATEND_WA_1C'; end if;
  if to_regprocedure('app.atend_ai_toggle(uuid,boolean,text)') is not null then raise exception 'ATEND_IA_1 já está aplicado'; end if;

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
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  for v_r in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'true' then v_master := v_r; end if;
    if v_sem is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'false' then v_sem := v_r; end if;
  end loop;
  if v_master is null then raise exception 'TESTE ATEND_IA_1: ninguém com atend.manage'; end if;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE ATEND_IA_1: igreja de teste sem canal'; end if;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;
  insert into app.atend_contacts (church_id, phone_digits, wa_name) values (v_ch, v_fone, 'Teste IA_1') returning id into v_ct;
  insert into app.atend_conversations (church_id, channel_id, contact_id, status) values (v_ch, v_k, v_ct, 'ai') returning id into v_cv;

