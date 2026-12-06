-- =====================================================================
-- GC_CHAMADA_VINC_1 · chamada não trava por quem já saiu da igreja · TESTE COM ROLLBACK
-- ULTIMA EXECUCAO (06/12/2026, conector Supabase, pelo Claude):
--   ERROR P0001: TESTE GC_CHAMADA_VINC_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok (REVERTER ok)
-- Gerado a partir do _aplicar e do _reverter (corpo identico, sem begin/commit/notify).
-- Casos:
--   T1  chamada com A (vinculada) + B (saiu da igreja, presença já gravada, sem mudança): grava
--   T2  corrigir a presença de B (presente -> falta): grava e registra no histórico
--   T3  incluir C, que não tem vínculo com a igreja: continua recusado (PERSON_NOT_IN_CHURCH)
--   T4  REVERTER: a chamada do T1 volta a ser recusada
-- NAO GRAVA NADA: tudo e desfeito pelo raise final.
-- =====================================================================
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au uuid := gen_random_uuid(); v_pp uuid; v_ua uuid; v_cua uuid; v_past uuid;
  v_gg uuid; v_m uuid; v_a uuid; v_b uuid; v_c uuid; r jsonb; v_n int; v_res text := '';
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  -- APLICAR (identico ao _aplicar, sem begin/commit)
create or replace function app.save_gc_attendance(p_meeting_id uuid, p_items jsonb, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid:=app.current_user_account_id(); v_m app.growth_group_meetings%rowtype; v_admin boolean; v_leader boolean;
        v_item jsonb; v_person uuid; v_status text; v_type text; v_just text; v_notes text; v_added boolean; v_a app.growth_group_attendance%rowtype;
        v_action text; v_reason text:=nullif(btrim(p_reason),''); v_n integer:=0;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;
  if not found or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.view')) then perform app.raise_domain_error('GC_MEETING_NOT_FOUND','Encontro nao encontrado'); end if;
  v_admin:=private.has_active_profile_in_church(v_m.church_id,array['master','pastor']);
  v_leader:=private.v39_gc_pode(v_m.growth_group_id, 'gcs.attendance.manage') and (private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.create') or (v_m.status in ('planned','open') and private.v39_gc_janela(v_m.meeting_date, v_m.starts_at))); /* GC_PERM_1 */
  if not (v_admin or v_leader) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  if v_m.status='cancelled' then perform app.raise_domain_error('GC_MEETING_CLOSED','Encontro cancelado nao aceita chamada'); end if;
  if v_m.status='completed' and v_reason is null then perform app.raise_domain_error('REASON_REQUIRED','Correcao pos-fechamento exige justificativa'); end if;
  if jsonb_typeof(p_items)<>'array' then perform app.raise_domain_error('GC_ATTENDANCE_INVALID','A chamada deve ser uma lista'); end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_person:=nullif(v_item->>'person_id','')::uuid; v_status:=coalesce(nullif(v_item->>'attendance_status',''),'not_recorded');
    v_type:=coalesce(nullif(v_item->>'participant_type',''),'member'); v_just:=nullif(btrim(v_item->>'justification'),'');
    v_notes:=nullif(v_item->>'notes',''); v_added:=coalesce(nullif(v_item->>'was_added_during_roll_call','')::boolean,false);
    if v_person is null or v_status not in ('present','absent','justified','not_recorded') or v_type not in ('member','visitor','guest') then
      perform app.raise_domain_error('GC_ATTENDANCE_INVALID','Pessoa, presenca ou tipo invalido');
    end if;
    if v_status='justified' and v_just is null then perform app.raise_domain_error('GC_ATTENDANCE_JUSTIFICATION_REQUIRED','Informe a justificativa'); end if;
    select * into v_a from app.growth_group_attendance where meeting_id=p_meeting_id and person_id=v_person for update;
    if not found then
      -- GC_CHAMADA_VINC_1: vínculo ativo com a igreja só para incluir a pessoa na chamada
      if not exists(select 1 from app.church_people cp join app.people p on p.id=cp.person_id where cp.church_id=v_m.church_id and cp.person_id=v_person and cp.ended_at is null and p.status<>'merged') then
        perform app.raise_domain_error('PERSON_NOT_IN_CHURCH','Pessoa nao vinculada a igreja');
      end if;
      insert into app.growth_group_attendance(meeting_id,person_id,attendance_status,participant_type,was_added_during_roll_call,justification,notes,recorded_by_user_account_id,updated_by_user_account_id)
      values(p_meeting_id,v_person,v_status,v_type,v_added,v_just,v_notes,v_actor,v_actor) returning * into v_a;
      insert into app.growth_group_attendance_history(attendance_id,action,previous_attendance_status,new_attendance_status,previous_participant_type,new_participant_type,performed_by_user_account_id,reason,metadata)
      values(v_a.id,'created',null,v_status,null,v_type,v_actor,v_reason,jsonb_build_object('was_added_during_roll_call',v_added));
    else
      if v_a.attendance_status is distinct from v_status or v_a.participant_type is distinct from v_type or v_a.justification is distinct from v_just or v_a.notes is distinct from v_notes or v_a.was_added_during_roll_call is distinct from v_added then
        v_action:=case when v_a.attendance_status is distinct from v_status then 'status_changed' when v_a.participant_type is distinct from v_type then 'participant_type_changed' else 'corrected' end;
        insert into app.growth_group_attendance_history(attendance_id,action,previous_attendance_status,new_attendance_status,previous_participant_type,new_participant_type,performed_by_user_account_id,reason,metadata)
        values(v_a.id,v_action,v_a.attendance_status,v_status,v_a.participant_type,v_type,v_actor,v_reason,jsonb_build_object('previous_justification',v_a.justification,'new_justification',v_just,'previous_notes',v_a.notes,'new_notes',v_notes));
        update app.growth_group_attendance set attendance_status=v_status,participant_type=v_type,was_added_during_roll_call=v_added,justification=v_just,notes=v_notes,updated_by_user_account_id=v_actor where id=v_a.id;
      end if;
    end if;
    v_n:=v_n+1;
  end loop;
  return jsonb_build_object('ok',true,'meeting_id',p_meeting_id,'processed',v_n);
exception when invalid_text_representation or check_violation or unique_violation then
  perform app.raise_domain_error('GC_ATTENDANCE_INVALID','Dados da chamada invalidos'); return null;
end $f$;

  select id into v_past from app.access_profiles where code = 'pastor' and is_active;
  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste VINC1', 'teste-vinc1-' || left(v_ch::text, 8), 'America/Sao_Paulo');
  insert into auth.users (id, email) values (v_au, 'tvinc1@teste.invalid');
  insert into app.people (full_name) values ('VINC1 Pastor') returning id into v_pp;
  insert into app.people (full_name) values ('VINC1 A') returning id into v_a;
  insert into app.people (full_name) values ('VINC1 B saiu') returning id into v_b;
  insert into app.people (full_name) values ('VINC1 C sem vinculo') returning id into v_c;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_pp, 'active', now(), 'tvinc1') returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_past, true, now() - interval '1 day');
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_pp, 'active'), (v_ch, v_a, 'active'), (v_ch, v_b, 'active');
  insert into app.growth_groups (church_id, name) values (v_ch, 'GC VINC1') returning id into v_gg;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status) values (v_ch, v_gg, v_hoje, 'open') returning id into v_m;
  insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (v_m, v_b, 'present');
  update app.church_people set status = 'closed', ended_at = now() where church_id = v_ch and person_id = v_b;

  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  begin
    set local role authenticated;
    r := app.save_gc_attendance(v_m, jsonb_build_array(jsonb_build_object('person_id', v_a, 'attendance_status', 'present'), jsonb_build_object('person_id', v_b, 'attendance_status', 'present')), null);
    reset role;
  exception when others then reset role; raise exception 'FALHOU T1: % %', sqlstate, sqlerrm;
  end;
  if (r->>'processed')::int <> 2 then raise exception 'FALHOU T1b: %', r; end if;
  v_res := v_res || 'T1 ok; ';

  begin
    set local role authenticated;
    r := app.save_gc_attendance(v_m, jsonb_build_array(jsonb_build_object('person_id', v_b, 'attendance_status', 'absent')), null);
    reset role;
  exception when others then reset role; raise exception 'FALHOU T2: % %', sqlstate, sqlerrm;
  end;
  select count(*) into v_n from app.growth_group_attendance a join app.growth_group_attendance_history h on h.attendance_id = a.id
   where a.meeting_id = v_m and a.person_id = v_b and a.attendance_status = 'absent' and h.action = 'status_changed';
  if v_n <> 1 then raise exception 'FALHOU T2b: correção sem histórico'; end if;
  v_res := v_res || 'T2 ok; ';

  begin
    set local role authenticated;
    r := app.save_gc_attendance(v_m, jsonb_build_array(jsonb_build_object('person_id', v_c, 'attendance_status', 'present')), null);
    reset role; raise exception 'FALHOU T3';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERSON_NOT_IN_CHURCH' then raise exception 'FALHOU T3: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T3 ok; ';

  -- REVERTER (identico ao _reverter, sem begin/commit)
create or replace function app.save_gc_attendance(p_meeting_id uuid, p_items jsonb, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid:=app.current_user_account_id(); v_m app.growth_group_meetings%rowtype; v_admin boolean; v_leader boolean;
        v_item jsonb; v_person uuid; v_status text; v_type text; v_just text; v_notes text; v_added boolean; v_a app.growth_group_attendance%rowtype;
        v_action text; v_reason text:=nullif(btrim(p_reason),''); v_n integer:=0;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;
  if not found or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.view')) then perform app.raise_domain_error('GC_MEETING_NOT_FOUND','Encontro nao encontrado'); end if;
  v_admin:=private.has_active_profile_in_church(v_m.church_id,array['master','pastor']);
  v_leader:=private.v39_gc_pode(v_m.growth_group_id, 'gcs.attendance.manage') and (private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.create') or (v_m.status in ('planned','open') and private.v39_gc_janela(v_m.meeting_date, v_m.starts_at))); /* GC_PERM_1 */
  if not (v_admin or v_leader) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  if v_m.status='cancelled' then perform app.raise_domain_error('GC_MEETING_CLOSED','Encontro cancelado nao aceita chamada'); end if;
  if v_m.status='completed' and v_reason is null then perform app.raise_domain_error('REASON_REQUIRED','Correcao pos-fechamento exige justificativa'); end if;
  if jsonb_typeof(p_items)<>'array' then perform app.raise_domain_error('GC_ATTENDANCE_INVALID','A chamada deve ser uma lista'); end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_person:=nullif(v_item->>'person_id','')::uuid; v_status:=coalesce(nullif(v_item->>'attendance_status',''),'not_recorded');
    v_type:=coalesce(nullif(v_item->>'participant_type',''),'member'); v_just:=nullif(btrim(v_item->>'justification'),'');
    v_notes:=nullif(v_item->>'notes',''); v_added:=coalesce(nullif(v_item->>'was_added_during_roll_call','')::boolean,false);
    if v_person is null or v_status not in ('present','absent','justified','not_recorded') or v_type not in ('member','visitor','guest') then
      perform app.raise_domain_error('GC_ATTENDANCE_INVALID','Pessoa, presenca ou tipo invalido');
    end if;
    if v_status='justified' and v_just is null then perform app.raise_domain_error('GC_ATTENDANCE_JUSTIFICATION_REQUIRED','Informe a justificativa'); end if;
    if not exists(select 1 from app.church_people cp join app.people p on p.id=cp.person_id where cp.church_id=v_m.church_id and cp.person_id=v_person and cp.ended_at is null and p.status<>'merged') then
      perform app.raise_domain_error('PERSON_NOT_IN_CHURCH','Pessoa nao vinculada a igreja');
    end if;
    select * into v_a from app.growth_group_attendance where meeting_id=p_meeting_id and person_id=v_person for update;
    if not found then
      insert into app.growth_group_attendance(meeting_id,person_id,attendance_status,participant_type,was_added_during_roll_call,justification,notes,recorded_by_user_account_id,updated_by_user_account_id)
      values(p_meeting_id,v_person,v_status,v_type,v_added,v_just,v_notes,v_actor,v_actor) returning * into v_a;
      insert into app.growth_group_attendance_history(attendance_id,action,previous_attendance_status,new_attendance_status,previous_participant_type,new_participant_type,performed_by_user_account_id,reason,metadata)
      values(v_a.id,'created',null,v_status,null,v_type,v_actor,v_reason,jsonb_build_object('was_added_during_roll_call',v_added));
    else
      if v_a.attendance_status is distinct from v_status or v_a.participant_type is distinct from v_type or v_a.justification is distinct from v_just or v_a.notes is distinct from v_notes or v_a.was_added_during_roll_call is distinct from v_added then
        v_action:=case when v_a.attendance_status is distinct from v_status then 'status_changed' when v_a.participant_type is distinct from v_type then 'participant_type_changed' else 'corrected' end;
        insert into app.growth_group_attendance_history(attendance_id,action,previous_attendance_status,new_attendance_status,previous_participant_type,new_participant_type,performed_by_user_account_id,reason,metadata)
        values(v_a.id,v_action,v_a.attendance_status,v_status,v_a.participant_type,v_type,v_actor,v_reason,jsonb_build_object('previous_justification',v_a.justification,'new_justification',v_just,'previous_notes',v_a.notes,'new_notes',v_notes));
        update app.growth_group_attendance set attendance_status=v_status,participant_type=v_type,was_added_during_roll_call=v_added,justification=v_just,notes=v_notes,updated_by_user_account_id=v_actor where id=v_a.id;
      end if;
    end if;
    v_n:=v_n+1;
  end loop;
  return jsonb_build_object('ok',true,'meeting_id',p_meeting_id,'processed',v_n);
exception when invalid_text_representation or check_violation or unique_violation then
  perform app.raise_domain_error('GC_ATTENDANCE_INVALID','Dados da chamada invalidos'); return null;
end $f$;

  begin
    set local role authenticated;
    r := app.save_gc_attendance(v_m, jsonb_build_array(jsonb_build_object('person_id', v_a, 'attendance_status', 'present'), jsonb_build_object('person_id', v_b, 'attendance_status', 'absent')), null);
    reset role; raise exception 'FALHOU T4';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'PERSON_NOT_IN_CHURCH' then raise exception 'FALHOU T4: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T4 ok (REVERTER ok)';

  raise exception 'TESTE GC_CHAMADA_VINC_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
