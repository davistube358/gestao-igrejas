-- =====================================================================
-- GC_ENCERRAR_1 · APLICAR (só depois do teste com rollback passar e com aprovação do Diogo)
--   "Excluir GC" passa a encerrar o GC (status closed, motivo, data); nada é apagado.
-- =====================================================================
begin;
-- GC_ENCERRAR_1 · corpo comum (igual no _aplicar e no _teste_rollback). Não rodar sozinho.
-- Pedido do Diogo (06/12/2026): o botão "Excluir GC" não excluía nada. O delete_growth_group apagava a linha do GC e,
-- como todo GC tem agenda (e quase todos têm histórico), o banco sempre recusava (GC_HAS_DEPENDENCIES).
-- Agora "Excluir GC" = ENCERRAR (nada é apagado): status 'closed', data e motivo no GC, agendas e lideranças encerradas
-- com motivo, registro na auditoria. O GC sai das telas; participantes, encontros, Lar de Vida e histórico ficam guardados.
-- Travas: só o master; motivo com 10+ letras; GC com participante ativo não encerra (mudar as pessoas de GC antes).

do $g$
begin
  if to_regprocedure('app.delete_growth_group(uuid,uuid,text)') is null
     or to_regprocedure('private.v39_audit_log(uuid,text,text,text,text,text,uuid,text,text,text,jsonb)') is null
     or to_regprocedure('private.has_active_profile_in_church(uuid,text[])') is null then
    raise exception 'GC_ENCERRAR_1 ABORTADO: estrutura nao encontrada. Nada foi alterado.';
  end if;
end $g$;

create or replace function app.delete_growth_group(p_church_id uuid, p_growth_group_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_motivo text := btrim(coalesce(p_reason, ''));
  v_g app.growth_groups%rowtype; v_m record; v_part integer; v_lid integer := 0; v_ag integer := 0;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if;
  if not private.has_active_profile_in_church(p_church_id, array['master']::text[]) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master exclui GC');
  end if;
  if length(v_motivo) < 10 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo (minimo de 10 caracteres)'); end if;

  select * into v_g from app.growth_groups where id = p_growth_group_id and church_id = p_church_id for update;
  if not found then perform app.raise_domain_error('GC_NOT_FOUND', 'GC nao encontrado'); end if;
  if v_g.status = 'closed' then perform app.raise_domain_error('GC_ALREADY_CLOSED', 'Este GC ja foi excluido'); end if;

  select count(*) into v_part from app.growth_group_memberships
   where growth_group_id = v_g.id and role_type = 'participant' and ended_at is null and status <> 'ended';
  if v_part > 0 then
    perform app.raise_domain_error('GC_HAS_ACTIVE_PARTICIPANTS',
      'O GC ainda tem ' || v_part || ' participante(s) ativo(s): mude essas pessoas de GC antes de excluir',
      jsonb_build_object('participantes', v_part));
  end if;

  -- lideranças e supervisão abertas: encerradas com data e motivo (direto: a pessoa pode já ter saído da igreja,
  -- e aí o set_growth_group_membership recusa com PERSON_NOT_IN_CHURCH)
  update app.growth_group_memberships set status = 'ended', ended_at = greatest(current_date, coalesce(started_at, current_date)),
         end_reason = 'GC excluido (encerrado): ' || v_motivo, updated_at = now(), updated_by = v_actor
   where growth_group_id = v_g.id and ended_at is null and status <> 'ended';
  get diagnostics v_lid = row_count;

  -- agendas: deixam de valer
  update app.growth_group_schedules set is_active = false, valid_until = greatest(current_date, valid_from),
         updated_at = now(), updated_by = v_actor
   where growth_group_id = v_g.id and valid_until is null;
  get diagnostics v_ag = row_count;

  update app.growth_groups set status = 'closed', ended_at = greatest(current_date, coalesce(started_at, current_date)),
         end_reason = v_motivo, updated_at = now(), updated_by = v_actor
   where id = v_g.id;

  perform private.v39_audit_log(p_church_id, 'status_change', 'gc_closed', 'app', 'growth_groups', v_g.id::text, null, 'standard', 'success',
    v_motivo, jsonb_build_object('nome', v_g.name, 'status_anterior', v_g.status, 'liderancas_encerradas', v_lid, 'agendas_encerradas', v_ag));

  return jsonb_build_object('ok', true, 'id', v_g.id, 'name', v_g.name, 'reason', v_motivo, 'closed', true, 'status', 'closed',
                            'liderancas_encerradas', v_lid, 'agendas_encerradas', v_ag);
end $f$;

revoke all on function app.delete_growth_group(uuid, uuid, text) from public, anon;
grant execute on function app.delete_growth_group(uuid, uuid, text) to authenticated;

commit;
