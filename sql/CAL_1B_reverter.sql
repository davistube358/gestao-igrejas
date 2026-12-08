-- =====================================================================
-- CAL_1B · REVERTER — desfaz o CAL_1B_aplicar.sql
-- Para sem mexer em nada se já houver dado do CAL_1B gravado (local cadastrado, evento com local, quem vê diferente de
-- "Só o ministério", aprovação, sala do Kids com local ou função liberada/bloqueada na ficha): nada é apagado.
-- =====================================================================
do $cal1bR$
declare
  d text; a text[]; b text[]; i int; k int; v_n int;
begin
  if to_regclass('app.church_locations') is null then raise exception 'CAL_1B nao esta aplicado'; end if;
  select (select count(*) from app.church_locations) + (select count(*) from app.church_events where location_id is not null or visibility <> 'ministry' or approval_status is not null)
       + (select count(*) from app.kids_rooms where location_id is not null)
       + (select count(*) from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
           where p.code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view'))
       + (select count(*) from app.level_permission_changes c join app.permissions p on p.id = c.permission_id
           where p.code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view'))
    into v_n;
  if v_n > 0 then raise exception 'CAL_1B: ha % registro(s) usando locais, quem ve, aprovacao ou as funcoes novas; reverter cancelado (nada e apagado)', v_n; end if;

  -- 7c/7b/7a ao contrário: os trechos inseridos saem e os corpos voltam ao que eram
  d := pg_get_functiondef('app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  a := array[$q$'local', e.location_text, 'obs', e.notes,$q$];
  b := array[$q$'local', e.location_text, 'localId', e.location_id, 'localNome', (select l.name from app.church_locations l where l.id = e.location_id),
             'visibilidade', e.visibility, 'aprovacao', e.approval_status, 'motivoAprovacao', e.approval_reason, 'obs', e.notes,$q$];
  for i in reverse array_length(b, 1) .. 1 loop
    k := (length(d) - length(replace(d, b[i], ''))) / length(b[i]);
    if k <> 1 then raise exception 'CAL_1B reverter: trecho % de v39_min_events encontrado % vez(es)', i, k; end if;
    d := replace(d, b[i], a[i]);
  end loop;
  execute d;

  d := pg_get_functiondef('app.v39_min_event_save(uuid,jsonb)'::regprocedure);
  a := array[
    $q$v_motivo text := nullif(btrim(p->>'motivo'), ''); v_ini timestamptz; v_fim timestamptz;$q$,
    $q$if v_status = 'cancelled' and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo do cancelamento'); end if;$q$,
    $q$update app.church_events set location_text = coalesce(nullif(btrim(p->>'local'), ''), location_text), notes = nullif(p->>'obs', ''),$q$,
    $q$cancelled_at, cancellation_reason, created_by_user_account_id, updated_by_user_account_id, ministry_id)$q$,
    $q$case when v_status = 'cancelled' then now() end, case when v_status = 'cancelled' then v_motivo end, v_me, v_me, m.id)$q$,
    $q$notes = nullif(p->>'obs', ''), status = v_status, cancelled_at = case$q$];
  b := array[
    $q$v_motivo text := nullif(btrim(p->>'motivo'), ''); v_ini timestamptz; v_fim timestamptz;
  v_loc uuid := nullif(btrim(coalesce(p->>'localId', '')), '')::uuid; v_tem_loc boolean := p ? 'localId';   /* CAL_1B */
  v_vis text := nullif(lower(btrim(coalesce(p->>'visibilidade', ''))), '');   /* CAL_1B: ministry | leadership | church */$q$,
    $q$if v_status = 'cancelled' and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo do cancelamento'); end if;
  if v_vis is not null and v_vis not in ('ministry','leadership','church') then perform app.raise_domain_error('VISIBILITY_INVALID', 'Quem ve o evento: invalido'); end if;   /* CAL_1B */
  if v_loc is not null and nullif(btrim(coalesce(p->>'local', '')), '') is null then p := p || jsonb_build_object('local', (select l.name from app.church_locations l where l.id = v_loc and l.church_id = p_church_id)); end if;   /* CAL_1B */$q$,
    $q$update app.church_events set location_text = coalesce(nullif(btrim(p->>'local'), ''), location_text), notes = nullif(p->>'obs', ''),
           location_id = case when v_tem_loc then v_loc else location_id end,   /* CAL_1B */$q$,
    $q$cancelled_at, cancellation_reason, created_by_user_account_id, updated_by_user_account_id, ministry_id, location_id, visibility)$q$,
    $q$case when v_status = 'cancelled' then now() end, case when v_status = 'cancelled' then v_motivo end, v_me, v_me, m.id, v_loc, coalesce(v_vis, 'ministry'))$q$,
    $q$notes = nullif(p->>'obs', ''), location_id = case when v_tem_loc then v_loc else location_id end, visibility = coalesce(v_vis, visibility), status = v_status, cancelled_at = case$q$];
  for i in reverse array_length(b, 1) .. 1 loop
    k := (length(d) - length(replace(d, b[i], ''))) / length(b[i]);
    if k <> 1 then raise exception 'CAL_1B reverter: trecho % de v39_min_event_save encontrado % vez(es)', i, k; end if;
    d := replace(d, b[i], a[i]);
  end loop;
  execute d;

  d := pg_get_functiondef('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure);
  a := array[
    $q$v_antes integer; v_depois integer; /* VISITA_JANELA_1 */$q$,
    $q$/* VISITA_JANELA_1 fim */$q$,
    $q$completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min$q$,
    $q$v_notes,v_actor,v_actor,v_antes,v_depois$q$,
    $q$visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end$q$];
  b := array[
    $q$v_antes integer; v_depois integer; /* VISITA_JANELA_1 */ v_loc uuid; v_tem_loc boolean := false; /* CAL_1B */$q$,
    $q$/* VISITA_JANELA_1 fim */
  /* CAL_1B inicio: local do cadastro de Locais; sem a chave no payload, o local de hoje fica */
  v_tem_loc := (p_payload ? 'location_id') or (p_payload ? 'localId');
  v_loc := nullif(btrim(coalesce(p_payload->>'location_id', p_payload->>'localId', '')), '')::uuid;
  if v_loc is not null and v_location is null then select l.name into v_location from app.church_locations l where l.id = v_loc and l.church_id = p_church_id; end if;
  /* CAL_1B fim */$q$,
    $q$completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min,location_id$q$,
    $q$v_notes,v_actor,v_actor,v_antes,v_depois,v_loc$q$,
    $q$visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end,location_id=case when v_tem_loc then v_loc else location_id end$q$];
  for i in reverse array_length(b, 1) .. 1 loop
    k := (length(d) - length(replace(d, b[i], ''))) / length(b[i]);
    if k <> 1 then raise exception 'CAL_1B reverter: trecho % de v39_save_church_event encontrado % vez(es)', i, k; end if;
    d := replace(d, b[i], a[i]);
  end loop;
  execute d;

  -- permissões
  delete from app.level_permission_defaults where permission_id in (select id from app.permissions where code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view'));
  delete from app.access_module_functions where permission_id in (select id from app.permissions where code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view'));
  delete from app.permissions where code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view');

  -- funções, gatilho, colunas e tabela
  drop function app.v39_cal_eventos_ministerios(uuid, date, date);
  drop function app.v39_cal_decidir(uuid, uuid, text, text);
  drop function app.v39_cal_aprovacoes(uuid);
  drop function app.v39_kids_sala_local(uuid, uuid, uuid);
  drop function app.v39_local_livre(uuid, uuid, date, text, text, uuid, uuid);
  drop function app.v39_local_situacao(uuid, uuid, text, text);
  drop function app.v39_local_salvar(uuid, jsonb);
  drop function app.v39_locais(uuid);
  drop trigger trg_v39_zcal_guard on app.church_events;
  drop function private.v39_cal_evento_guard();
  drop function private.v39_cal_msg_choque(uuid, text, uuid, text, text, timestamptz, timestamptz);
  drop function private.v39_cal_pode_ver(uuid, uuid);
  drop function private.v39_cal_lideranca(uuid);
  drop function private.v39_cal_reservas(uuid, uuid, timestamptz, timestamptz, uuid);
  drop function private.v39_cal_fim(timestamptz, timestamptz, text);
  drop function private.v39_cal_tz(uuid);
  alter table app.kids_rooms drop column location_id;
  drop index app.church_events_approval_idx;
  drop index app.church_events_location_idx;
  alter table app.church_events
    drop constraint church_events_rejection_reason, drop constraint church_events_approval_ministry,
    drop constraint church_events_approval_chk, drop constraint church_events_visibility_chk;
  alter table app.church_events
    drop column approval_reason, drop column approval_decided_by_user_account_id, drop column approval_decided_at,
    drop column approval_status, drop column visibility, drop column location_id;
  drop table app.church_locations;
  raise notice 'CAL_1B revertido';
end $cal1bR$;
