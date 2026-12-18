-- ATEND_LIMPAR_EQUIPE_2_teste_rollback: encerrar só as conversas escolhidas. Transação desfeita no fim.
--   T1 Master encerra só 2 escolhidas (as outras 'human' ficam); T2 id de outra igreja/inexistente/waiting é ignorado;
--   T3 lista vazia e motivo curto recusados; T4 usuário comum recusado; T5 nada apagado, log com escolhidas.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_LIMPAR_EQUIPE_2 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_outro text; v_total integer; v_ids uuid[]; v_wait uuid; v_res text := ''; v_r text; v_j jsonb; v_hum integer;
begin
  if to_regprocedure('app.atend_close_team_some(uuid,uuid[],text)') is not null then raise exception 'ja aplicado'; end if;
  if to_regprocedure('private.atend_master_ou_pastor(uuid)') is null then raise exception 'falta ATEND_LIMPAR_EQUIPE_1'; end if;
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
  create function app.atend_close_team_some(p_church_id uuid, p_ids uuid[], p_reason text)
  returns jsonb
  language plpgsql
  security definer
  set search_path to 'pg_catalog', 'app', 'private'
  as $f$
  declare
    v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply');
    v_r text := left(btrim(coalesce(p_reason, '')), 300);
    v_sens boolean := coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false);
    c record; v_n integer := 0; v_pul integer := 0; v_tot integer := coalesce(cardinality(p_ids), 0);
  begin
    if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master ou Pastor');
    end if;
    if length(v_r) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    if v_tot = 0 then perform app.raise_domain_error('NOTHING_SELECTED', 'Escolha pelo menos uma conversa'); end if;
    for c in select id, status, sensitivity, assigned_user_account_id from app.atend_conversations
              where church_id = p_church_id and status = 'human' and id = any (p_ids) for update
    loop
      if c.sensitivity = 'sensitive' and not (v_sens or c.assigned_user_account_id is not distinct from v_me) then
        v_pul := v_pul + 1; continue;
      end if;
      update app.atend_conversations
         set status = 'closed', closed_at = now(), closed_by_user_account_id = v_me, close_reason = v_r,
             ai_context = '{}'::jsonb, waiting_team_since = null, needs_human = false, updated_at = now()
       where id = c.id;
      perform private.atend_log(p_church_id, 'conversation', c.id, 'closed', v_r, jsonb_build_object('status_anterior', c.status, 'em_lote', true, 'escolhidas', true));
      v_n := v_n + 1;
    end loop;
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'team_conversations_cleared', v_r,
      jsonb_build_object('encerradas', v_n, 'sensiveis_mantidas', v_pul, 'escolhidas', v_tot));
    return jsonb_build_object('ok', true, 'encerradas', v_n, 'sensiveisMantidas', v_pul, 'ignoradas', v_tot - v_n - v_pul);
  end $f$;
  
  grant execute on function app.atend_close_team_some(uuid, uuid[], text) to authenticated;
  select ua.auth_user_id::text into v_master from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master'
   where (upa.valid_until is null or upa.valid_until > now()) limit 1;
  select ua.auth_user_id::text into v_outro from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                      where upa.church_user_access_id = cua.id and ap.code in ('master', 'pastor') and (upa.valid_until is null or upa.valid_until > now())) limit 1;
  if v_master is null or v_outro is null then raise exception 'falta master ou comum'; end if;
  select count(*) into v_total from app.atend_conversations where church_id = v_ch;
  select count(*) into v_hum from app.atend_conversations where church_id = v_ch and status = 'human' and sensitivity <> 'sensitive';
  select array_agg(id) into v_ids from (select id from app.atend_conversations where church_id = v_ch and status = 'human' and sensitivity <> 'sensitive' order by id limit 2) x;
  if coalesce(cardinality(v_ids), 0) < 2 then raise exception 'precisa de 2 conversas human'; end if;
  select id into v_wait from app.atend_conversations where church_id = v_ch and status = 'waiting' limit 1;

  v_r := pg_temp.g_como(v_outro, format('select app.atend_close_team_some(%L, %L::uuid[], %L)', v_ch, v_ids, 'teste escolhidas'));
  if v_r not like 'X:%' then raise exception 'T4 falhou: %', v_r; end if;
  v_res := v_res || 'T4 ';
  v_r := pg_temp.g_como(v_master, format('select app.atend_close_team_some(%L, %L::uuid[], %L)', v_ch, '{}', 'teste escolhidas'));
  if v_r not like 'X:%NOTHING_SELECTED%' then raise exception 'T3a falhou: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_close_team_some(%L, %L::uuid[], %L)', v_ch, v_ids, 'x'));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T3b falhou: %', v_r; end if;
  v_res := v_res || 'T3 ';
  v_ids := v_ids || gen_random_uuid() || coalesce(v_wait, gen_random_uuid());
  v_r := pg_temp.g_como(v_master, format('select app.atend_close_team_some(%L, %L::uuid[], %L)::text', v_ch, v_ids, 'teste escolhidas'));
  if v_r like 'X:%' then raise exception 'T1 falhou: %', v_r; end if;
  v_j := v_r::jsonb;
  if (v_j->>'encerradas')::int <> 2 or (v_j->>'ignoradas')::int <> 2 then raise exception 'T1/T2 contagem: %', v_r; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch and status = 'human' and sensitivity <> 'sensitive') <> v_hum - 2 then raise exception 'T1: encerrou mais que as escolhidas'; end if;
  v_res := v_res || 'T1 ';
  if v_wait is not null and (select status from app.atend_conversations where id = v_wait) <> 'waiting' then raise exception 'T2: mexeu em waiting'; end if;
  v_res := v_res || 'T2 ';
  if (select count(*) from app.atend_conversations where church_id = v_ch) <> v_total then raise exception 'T5: apagou'; end if;
  if (select count(*) from app.atend_history where church_id = v_ch and action = 'team_conversations_cleared' and reason = 'teste escolhidas' and (metadata->>'escolhidas')::int = 4) <> 1 then raise exception 'T5: log'; end if;
  v_res := v_res || 'T5';
  raise exception 'TESTE ATEND_LIMPAR_EQUIPE_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
