-- =====================================================================
-- GC_ENCERRAR_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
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

do $t$
declare
  c_church constant uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  c_master_auth constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- master (Diogo)
  c_comum_auth  constant uuid := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';   -- conta de teste ativa, não master
  c_gc_hist  constant uuid := '02700000-0000-4000-8000-000000000020';     -- GC de QA inativo: agenda + participante antigo
  c_gc_lider constant uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';     -- GC inativo com líder ainda aberto e histórico grande
  c_gc_ativo constant uuid := (select g.id from app.growth_groups g where g.church_id = c_church and g.status = 'active'
                                  and exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id
                                               and m.role_type = 'participant' and m.ended_at is null and m.status <> 'ended') limit 1);
  v_log text := ''; v_ok boolean; v_r jsonb; v_g app.growth_groups%rowtype; v_n int;
begin
  -- T1: quem não é master não exclui
  perform set_config('request.jwt.claims', json_build_object('sub', c_comum_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_comum_auth::text, true);
  v_ok := false;
  begin perform app.delete_growth_group(c_church, c_gc_hist, 'motivo de teste valido');
  exception when others then v_ok := sqlerrm like 'PERMISSION_DENIED%'; if not v_ok then raise exception 'T1 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T1 falhou'; end if;
  v_log := 'T1 ok';

  perform set_config('request.jwt.claims', json_build_object('sub', c_master_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_master_auth::text, true);

  -- T2: motivo curto
  v_ok := false;
  begin perform app.delete_growth_group(c_church, c_gc_hist, 'curto');
  exception when others then v_ok := sqlerrm like 'REASON_REQUIRED%'; if not v_ok then raise exception 'T2 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T2 falhou'; end if;
  v_log := v_log || ' | T2 ok';

  -- T3: GC com participante ativo não encerra
  if c_gc_ativo is null then raise exception 'T3: nenhum GC ativo com participante para testar'; end if;
  v_ok := false;
  begin perform app.delete_growth_group(c_church, c_gc_ativo, 'motivo de teste valido');
  exception when others then v_ok := sqlerrm like 'GC_HAS_ACTIVE_PARTICIPANTS%'; if not v_ok then raise exception 'T3 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T3 falhou'; end if;
  v_log := v_log || ' | T3 ok';

  -- T4: GC com histórico (antes sempre recusado) encerra; nada apagado
  v_r := app.delete_growth_group(c_church, c_gc_hist, 'Teste GC_ENCERRAR_1: GC de QA');
  select * into v_g from app.growth_groups where id = c_gc_hist;
  if v_g.status <> 'closed' or v_g.ended_at is null or v_g.end_reason is null then raise exception 'T4 falhou: %', to_jsonb(v_g); end if;
  if exists (select 1 from app.growth_group_schedules where growth_group_id = c_gc_hist and valid_until is null) then raise exception 'T4 falhou: agenda aberta'; end if;
  if not exists (select 1 from app.growth_group_memberships where growth_group_id = c_gc_hist) then raise exception 'T4 falhou: historico sumiu'; end if;
  if not exists (select 1 from audit.events where entity_id = c_gc_hist::text and action = 'gc_closed') then raise exception 'T4 falhou: sem auditoria'; end if;
  v_log := v_log || ' | T4 ok (' || (v_r->>'agendas_encerradas') || ' agenda)';

  -- T5: excluir de novo -> GC_ALREADY_CLOSED
  v_ok := false;
  begin perform app.delete_growth_group(c_church, c_gc_hist, 'motivo de teste valido');
  exception when others then v_ok := sqlerrm like 'GC_ALREADY_CLOSED%'; if not v_ok then raise exception 'T5 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T5 falhou'; end if;
  v_log := v_log || ' | T5 ok';

  -- T6: GC com líder aberto: liderança encerrada com motivo, histórico (encontros, LV) fica
  select count(*) into v_n from app.growth_group_meetings where growth_group_id = c_gc_lider;
  v_r := app.delete_growth_group(c_church, c_gc_lider, 'Teste GC_ENCERRAR_1: GC inativo com lider');
  if (v_r->>'liderancas_encerradas')::int < 1 then raise exception 'T6 falhou: lideranca nao encerrada %', v_r; end if;
  if exists (select 1 from app.growth_group_memberships where growth_group_id = c_gc_lider and ended_at is null and status <> 'ended') then
    raise exception 'T6 falhou: vinculo aberto'; end if;
  if (select count(*) from app.growth_group_meetings where growth_group_id = c_gc_lider) <> v_n then raise exception 'T6 falhou: encontros mudaram'; end if;
  v_log := v_log || ' | T6 ok (' || (v_r->>'liderancas_encerradas') || ' lideranca, ' || v_n || ' encontros guardados)';

  -- T7: GC encerrado não volta por "Ativo" (situação do GC)
  v_ok := false;
  begin perform app.v39_set_growth_group_status(c_gc_hist, 'Ativo');
  exception when others then v_ok := true; end;
  v_log := v_log || ' | T7 ' || case when v_ok then 'ok (reativar recusado)' else 'AVISO: reativou' end;

  raise exception 'TESTE GC_ENCERRAR_1 CONCLUIDO (nada foi gravado): %', v_log;
end $t$;
