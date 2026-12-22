-- PLAN_3: excluir estratégia ou objetivo leva junto objetivos, metas e ações abaixo (antes continuavam ativos e gerando lembrete).
-- Troca só app.v39_sp_status.
create or replace function app.v39_sp_status(p_church_id uuid, p_entidade text, p_id uuid, p_status text, p_motivo text default null, p_resultado text default null)
returns void language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_ger boolean; v_acc uuid := app.current_user_account_id(); v_me uuid; a app.sp_actions; v_tab text; v_motivo text := nullif(btrim(p_motivo), '');
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id); v_me := private.v39_sp_person();
  if p_status in ('cancelled','blocked') and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  perform set_config('app.sp_reason', coalesce(v_motivo, ''), true);
  if p_entidade = 'acao' then
    select * into a from app.sp_actions where id = p_id and church_id = p_church_id;
    if a.id is null then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if;
    if not (v_ger or private.v39_sp_leads(p_church_id, 'action', p_id)
        or (p_status <> 'cancelled' and coalesce(a.responsible_person_id = v_me or v_me = any (a.participant_ids), false))) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao nesta acao'); end if;
    if exists (select 1 from app.sp_objectives o join app.sp_plans p on p.id = o.plan_id
          where o.id = a.objective_id and p.status in ('closed','cancelled')) then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado'); end if;
    if p_status = 'done' and exists (select 1 from app.sp_actions d where d.id = any (a.depends_on) and d.status not in ('done','cancelled')) then
      perform app.raise_domain_error('DEPENDENCY_PENDING', 'Conclua antes as acoes das quais esta depende'); end if;
    update app.sp_actions set status = p_status, status_reason = v_motivo, actual_result = coalesce(nullif(btrim(p_resultado), ''), actual_result),
      done_at = case when p_status = 'done' then now() end, updated_at = now(), updated_by = v_acc where id = p_id;
    return;
  end if;
  if p_entidade = 'compromisso' then
    if p_status not in ('planned','cancelled') then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
    update app.sp_events set status = p_status, status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where id = p_id and church_id = p_church_id and (v_ger or created_by = v_acc);
    if not found then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste compromisso'); end if;
    return;
  end if;
  if not v_ger then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  v_tab := case p_entidade when 'plano' then 'sp_plans' when 'ciclo' then 'sp_cycles' when 'material' then 'sp_materials'
    when 'objetivo' then 'sp_objectives' when 'meta' then 'sp_goals' when 'estrategia' then 'sp_strategies' end;
  -- publicar e encerrar têm função própria: aqui só cancelar
  if v_tab is null or p_status <> 'cancelled' then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
  execute format('update app.%I set status = $1, status_reason = $2, updated_at = now(), updated_by = $3 where id = $4 and church_id = $5 and status <> ''closed''', v_tab)
    using p_status, v_motivo, v_acc, p_id, p_church_id;
  if not found then perform app.raise_domain_error('NOT_FOUND', 'Item nao encontrado ou encerrado'); end if;
  -- excluir um nível leva junto o que está abaixo dele (nada é apagado; o histórico registra cada item)
  if p_entidade = 'estrategia' then
    update app.sp_objectives set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where strategy_id = p_id and church_id = p_church_id and status = 'active';
  end if;
  if p_entidade in ('estrategia','objetivo') then
    update app.sp_goals set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status = 'active' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
    update app.sp_actions set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status <> 'cancelled' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
  end if;
end $f$;

notify pgrst, 'reload schema';
