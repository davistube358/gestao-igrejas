-- ATEND_LIMPAR_EQUIPE_1_teste_rollback: "Limpar conversas com a equipe" (só Master e Pastor). Roda numa transação e desfaz tudo.
-- Roda ANTES do aplicar: cria as funções dentro do próprio teste (mesmo texto do aplicar) e testa.
--   T1 Master encerra só as 'human' (motivo, closed_by, nada apagado; 'waiting' e 'ai' intactas); T2 motivo curto recusado;
--   T3 quem não é Master/Pastor é recusado; T4 app.atend_pode_limpar_equipe: true p/ Master, false p/ os outros; T5 log gravado.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_LIMPAR_EQUIPE_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_outro text; v_total integer; v_hum integer; v_wait integer; v_j text; v_res text := ''; v_r text; v_log integer;
begin
  if to_regprocedure('app.atend_close_team_all(uuid,text)') is not null then raise exception 'ATEND_LIMPAR_EQUIPE_1 já está aplicado'; end if;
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

  -- funções do aplicar (mesmo texto)
  create function private.atend_master_ou_pastor(p_church_id uuid) returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select app.current_user_account_id() is not null and p_church_id is not null
       and coalesce(app.v39_has_church_access(p_church_id), false)
       and exists (select 1 from app.user_profile_assignments upa
                     join app.church_user_access cua on cua.id = upa.church_user_access_id
                     join app.access_profiles ap on ap.id = upa.profile_id
                    where cua.user_account_id = app.current_user_account_id() and cua.church_id = p_church_id and cua.status = 'active'
                      and ap.code in ('master', 'pastor') and ap.is_active
                      and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
  $f$;
  create function app.atend_pode_limpar_equipe(p_church_id uuid) returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select coalesce(private.atend_master_ou_pastor(p_church_id), false) and coalesce(private.v39_pode(p_church_id, 'atend.conversations.reply'), false)
  $f$;
  create function app.atend_close_team_all(p_church_id uuid, p_reason text) returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply');
    v_r text := left(btrim(coalesce(p_reason, '')), 300);
    v_sens boolean := coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false);
    c record; v_n integer := 0; v_pul integer := 0;
  begin
    if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master ou Pastor');
    end if;
    if length(v_r) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    for c in select id, status, sensitivity, assigned_user_account_id from app.atend_conversations
              where church_id = p_church_id and status = 'human' for update
    loop
      if c.sensitivity = 'sensitive' and not (v_sens or c.assigned_user_account_id is not distinct from v_me) then
        v_pul := v_pul + 1; continue;
      end if;
      update app.atend_conversations
         set status = 'closed', closed_at = now(), closed_by_user_account_id = v_me, close_reason = v_r,
             ai_context = '{}'::jsonb, waiting_team_since = null, needs_human = false, updated_at = now()
       where id = c.id;
      perform private.atend_log(p_church_id, 'conversation', c.id, 'closed', v_r, jsonb_build_object('status_anterior', c.status, 'em_lote', true));
      v_n := v_n + 1;
    end loop;
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'team_conversations_cleared', v_r, jsonb_build_object('encerradas', v_n, 'sensiveis_mantidas', v_pul));
    return jsonb_build_object('ok', true, 'encerradas', v_n, 'sensiveisMantidas', v_pul);
  end $f$;
  grant execute on function app.atend_pode_limpar_equipe(uuid), app.atend_close_team_all(uuid, text) to authenticated;

  select ua.auth_user_id::text into v_master from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master'
   where (upa.valid_until is null or upa.valid_until > now()) limit 1;
  select ua.auth_user_id::text into v_outro from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
   where not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                      where upa.church_user_access_id = cua.id and ap.code in ('master', 'pastor') and (upa.valid_until is null or upa.valid_until > now()))
     and coalesce(private.v39_pode(v_ch, 'atend.conversations.reply'), false) is not null limit 1;
  if v_master is null or v_outro is null then raise exception 'TESTE: falta um Master ou um usuário comum na igreja'; end if;

  select count(*) into v_total from app.atend_conversations where church_id = v_ch;
  select count(*) into v_wait from app.atend_conversations where church_id = v_ch and status <> 'human' and status <> 'closed';
  select count(*) into v_hum from app.atend_conversations where church_id = v_ch and status = 'human' and sensitivity <> 'sensitive';

  -- T2 motivo curto
  v_r := pg_temp.g_como(v_master, format('select app.atend_close_team_all(%L, %L)', v_ch, 'x'));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'T2 falhou: %', v_r; end if;
  v_res := v_res || 'T2 ';
  -- T3 usuário comum
  v_r := pg_temp.g_como(v_outro, format('select app.atend_close_team_all(%L, %L)', v_ch, 'teste de limpeza'));
  if v_r not like 'X:%' then raise exception 'T3 falhou: %', v_r; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch and status = 'closed' and close_reason = 'teste de limpeza') <> 0 then raise exception 'T3: encerrou sem poder'; end if;
  v_res := v_res || 'T3 ';
  -- T4 pode_limpar
  if pg_temp.g_como(v_master, format('select app.atend_pode_limpar_equipe(%L)', v_ch)) <> 'true' then raise exception 'T4: master deveria poder'; end if;
  if pg_temp.g_como(v_outro, format('select app.atend_pode_limpar_equipe(%L)', v_ch)) <> 'false' then raise exception 'T4: comum não deveria poder'; end if;
  v_res := v_res || 'T4 ';
  -- T1 master encerra
  v_r := pg_temp.g_como(v_master, format('select app.atend_close_team_all(%L, %L)', v_ch, 'teste de limpeza'));
  if v_r like 'X:%' then raise exception 'T1 falhou: %', v_r; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch) <> v_total then raise exception 'T1: algo foi apagado'; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch and status = 'human' and sensitivity <> 'sensitive') <> 0 then raise exception 'T1: sobrou conversa com a equipe'; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch and close_reason = 'teste de limpeza' and closed_by_user_account_id is not null and closed_at is not null) < v_hum then raise exception 'T1: motivo/autor não gravados'; end if;
  if (select count(*) from app.atend_conversations where church_id = v_ch and status <> 'human' and status <> 'closed') <> v_wait then raise exception 'T1: mexeu em Aguardando/IA'; end if;
  v_res := v_res || 'T1 ';
  -- T5 log
  select count(*) into v_log from app.atend_history where church_id = v_ch and action = 'team_conversations_cleared' and reason = 'teste de limpeza';
  if v_log <> 1 then raise exception 'T5: log não gravado (%)', v_log; end if;
  v_res := v_res || 'T5';

  raise exception 'TESTE ATEND_LIMPAR_EQUIPE_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
