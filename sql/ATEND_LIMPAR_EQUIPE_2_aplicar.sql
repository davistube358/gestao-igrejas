-- ATEND_LIMPAR_EQUIPE_2: escolher quais conversas "Com a equipe" encerrar (além do "todas" do ATEND_LIMPAR_EQUIPE_1).
-- app.atend_close_team_some(igreja, ids, motivo): mesma regra do atend_close_team_all (Master/Pastor, motivo obrigatório,
-- nada apagado, sensíveis ficam de fora sem atend.sensitive.view), mas só nas conversas listadas que estejam em 'human'
-- e sejam desta igreja. Ids de outra igreja, inexistentes ou em outro status são ignorados e contados em "ignoradas".
-- Teste antes: sql/ATEND_LIMPAR_EQUIPE_2_teste_rollback.sql.
begin;

create or replace function app.atend_close_team_some(p_church_id uuid, p_ids uuid[], p_reason text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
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
end $function$;
revoke all on function app.atend_close_team_some(uuid, uuid[], text) from public, anon;
grant execute on function app.atend_close_team_some(uuid, uuid[], text) to authenticated;

commit;

select to_regprocedure('app.atend_close_team_some(uuid,uuid[],text)') is not null as limpar_escolhidas;
