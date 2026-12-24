-- ESCALA_EXCLUIR_1: excluir a escala de um culto (rascunho ou publicada). A pedido do dono: apaga de verdade, sem historico.
-- Excecao a "nada e apagado", valida SO dentro desta funcao (marca local app.escala_apagar).
create or replace function private.v39_min_esc_no_delete()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  if coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
  perform app.raise_domain_error('MIN_ESC_NO_DELETE', 'Nada se apaga: cancele ou retire com motivo');
  return old;
end $f$;

create or replace function private.v39_kids_transfer_no_delete()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  if coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
  perform app.raise_domain_error('KIDS_TRANSFER_NO_DELETE', 'Transferencia nao se apaga: cancele ou recuse');
  return old;
end $f$;

create or replace function private.v39_kids_room_guard()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare e app.church_events; v_ev uuid;
begin
  if tg_op = 'DELETE' then
    if tg_table_name = 'kids_event_room_staff' and coalesce(current_setting('app.escala_apagar', true), '') = 'on' then return old; end if;
    perform app.raise_domain_error('KIDS_ROOM_NO_DELETE', 'Sala nao se apaga: feche ou retire com motivo');
  end if;
  if tg_table_name = 'kids_event_rooms' then v_ev := old.event_id;
  else select r.event_id into v_ev from app.kids_event_rooms r where r.id = old.event_room_id; end if;
  select * into e from app.church_events where id = v_ev;
  if e.id is not null and now() > private.v39_trava_evento(e) and not private.v39_trava_liberada(e.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Evento encerrado ha mais de 24h: edicao travada. Peca ao pastor para reabrir.');
  end if;
  return new;
end $f$;

create or replace function app.v39_min_event_schedule_delete(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_min uuid := nullif(p->>'ministerioId','')::uuid; v_ev uuid := nullif(p->>'eventoId','')::uuid;
  m app.ministries; e app.church_events; v_ids uuid[]; v_avisar uuid[]; v_pes uuid;
begin
  select * into m from app.ministries where id = v_min and church_id = p_church_id;
  if m.kind = 'kids' then
    m := private.v39_kids_need(p_church_id, v_min, 'ministries.schedules.manage');
    e := private.v39_kids_event_ok(p_church_id, v_min, v_ev);
  else
    m := private.v39_min_esc_need(p_church_id, v_min, 'leader');
    e := private.v39_min_esc_event_ok(p_church_id, v_min, v_ev);
  end if;
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  if now() > private.v39_trava_evento(e) and not private.v39_trava_liberada(e.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Evento encerrado ha mais de 24h: edicao travada. Peca ao pastor para reabrir.');
  end if;
  perform set_config('app.escala_apagar', 'on', true);
  if m.kind = 'kids' then
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(distinct s.person_id) filter (where s.status = 'active'), '{}') into v_ids, v_avisar
      from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id where r.event_id = e.id and s.church_id = p_church_id;
    delete from app.kids_staff_transfers where staff_id = any (v_ids) or new_staff_id = any (v_ids);
    delete from app.notifications where church_id = p_church_id and source_type = 'kids_event_room_staff' and source_id = any (v_ids);
    delete from app.kids_event_room_staff where id = any (v_ids);
  else
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(distinct s.person_id) filter (where s.status = 'active' and s.published_at is not null), '{}') into v_ids, v_avisar
      from app.ministry_event_staff s where s.event_id = e.id and s.ministry_id = m.id and s.church_id = p_church_id;
    delete from app.ministry_staff_transfers where staff_id = any (v_ids) or new_staff_id = any (v_ids);
    delete from app.notifications where church_id = p_church_id and source_type = 'ministry_event_staff' and source_id = any (v_ids);
    delete from app.ministry_event_staff where id = any (v_ids);
  end if;
  perform set_config('app.escala_apagar', 'off', true);
  -- quem ja tinha sido avisado precisa saber que nao esta mais escalado
  if e.starts_at > now() then
    foreach v_pes in array v_avisar loop
      perform private.v39_notify(p_church_id, v_pes, case when m.kind = 'kids' then 'kids_escala_removida' else 'min_escala_removida' end,
        'Escala excluída: ' || m.name, private.v39_min_esc_label(e) || ': a escala foi excluída.', 'church_events', e.id,
        jsonb_build_object('event_id', e.id, 'ministry_id', m.id));
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'apagadas', coalesce(array_length(v_ids, 1), 0));
end $f$;
revoke all on function app.v39_min_event_schedule_delete(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_event_schedule_delete(uuid, jsonb) to authenticated;

do $t$
declare v_church uuid; v_min uuid; v_ev uuid; v_lid uuid; v_vol uuid; v_p1 uuid; v_p2 uuid; r jsonb; n int; v_err text; v_kids text := 'sem culto futuro do Kids com sala para testar'; k record;
begin
  select m.church_id, m.id, ua.auth_user_id, e.id into v_church, v_min, v_lid, v_ev
    from app.ministries m
    join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type = 'leader'
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = m.church_id and c.status = 'active'
    join app.church_events e on e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now()
   where m.kind <> 'kids' and m.status = 'active'
     and (select count(*) from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
            join app.church_user_access a on a.user_account_id = u.id and a.church_id = m.church_id and a.status = 'active'
           where x.ministry_id = m.id and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator')) >= 2
   limit 1;
  if v_min is null then raise exception 'sem ministerio para o teste'; end if;
  select x.person_id, u.auth_user_id into v_p1, v_vol from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access a on a.user_account_id = u.id and a.church_id = v_church and a.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') limit 1;
  select x.person_id into v_p2 from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access a on a.user_account_id = u.id and a.church_id = v_church and a.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') and x.person_id <> v_p1 limit 1;
  delete from app.ministry_schedule_rules where ministry_id = v_min and person_id in (v_p1, v_p2);
  perform set_config('request.jwt.claim.sub', v_lid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid, 'role', 'authenticated')::text, true);
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', true, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1))));
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1), jsonb_build_object('pessoaId', v_p2))));
  v_err := null;
  begin delete from app.ministry_event_staff where event_id = v_ev; exception when others then v_err := sqlerrm; end;
  if v_err is null then raise exception 'T1 apagou direto'; end if;
  perform set_config('request.jwt.claim.sub', v_vol::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol, 'role', 'authenticated')::text, true);
  if not coalesce(private.v39_min_role(v_church, v_min) in ('admin','leader'), false) then
    v_err := null;
    begin perform app.v39_min_event_schedule_delete(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev)); exception when others then v_err := sqlerrm; end;
    if v_err is null then raise exception 'T2 voluntario excluiu'; end if;
  end if;
  perform set_config('request.jwt.claim.sub', v_lid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_event_schedule_delete(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev));
  reset role;
  if (r->>'apagadas')::int < 2 then raise exception 'T3 apagou pouco: %', r; end if;
  select count(*) into n from app.ministry_event_staff where event_id = v_ev and ministry_id = v_min;
  if n <> 0 then raise exception 'T3 sobraram % linhas', n; end if;
  select count(*) into n from app.notifications where church_id = v_church and notification_type = 'min_escala_removida' and source_id = v_ev and created_at >= now();
  if n > 1 then raise exception 'T4 avisou quem estava em rascunho: %', n; end if;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1))));
  v_err := null;
  begin delete from app.ministry_event_staff where event_id = v_ev; exception when others then v_err := sqlerrm; end;
  if v_err is null then raise exception 'T5 trava nao voltou'; end if;
  if has_function_privilege('anon', 'app.v39_min_event_schedule_delete(uuid, jsonb)', 'execute') then raise exception 'T6 anon executa'; end if;
  -- T7 Kids: monta a escala dentro do teste (sala aberta + professor) e exclui
  select m.church_id cid, m.id mid, e.id eid, ua.auth_user_id uid, rm.id rid, x.person_id pid into k
    from app.ministries m
    join app.church_events e on e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now()
    join app.kids_event_rooms rm on rm.event_id = e.id and rm.status <> 'closed'
    join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type = 'leader'
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.ministry_memberships x on x.ministry_id = m.id and x.status = 'active'
    join app.user_accounts u2 on u2.person_id = x.person_id and u2.status = 'active'
    join app.church_user_access a2 on a2.user_account_id = u2.id and a2.church_id = m.church_id and a2.status = 'active'
   where m.kind = 'kids' order by e.starts_at limit 1;
  if k.mid is not null then
    perform set_config('request.jwt.claim.sub', k.uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', k.uid, 'role', 'authenticated')::text, true);
    perform app.v39_kids_event_room_staff_set(k.cid, jsonb_build_object('ministerioId', k.mid, 'salaId', k.rid, 'professores', jsonb_build_array(jsonb_build_object('pessoaId', k.pid))));
    set local role authenticated;
    r := app.v39_min_event_schedule_delete(k.cid, jsonb_build_object('ministerioId', k.mid, 'eventoId', k.eid));
    reset role;
    select count(*) into n from app.kids_event_room_staff s join app.kids_event_rooms rm on rm.id = s.event_room_id where rm.event_id = k.eid;
    if n <> 0 or (r->>'apagadas')::int < 1 then raise exception 'T7 Kids: sobraram %, retorno %', n, r; end if;
    v_err := null;
    begin delete from app.kids_event_rooms where id = k.rid; exception when others then v_err := sqlerrm; end;
    if v_err is null then raise exception 'T7 sala apagou'; end if;
    v_kids := 'T7 Kids ok';
  end if;
  raise exception 'TESTE ESCALA_EXCLUIR_1 CONCLUIDO (nada foi gravado): T1-T6 ok; %', v_kids;
end $t$;
