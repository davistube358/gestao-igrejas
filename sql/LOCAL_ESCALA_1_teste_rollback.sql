-- LOCAL_ESCALA_1: cada pessoa escalada pode ter um local (posto) do ministerio. Coluna opcional, quantidade de pessoas por local e 2 RPCs novas.
alter table app.ministry_event_staff add column if not exists spot_id uuid references app.ministry_spots(id);
-- quantas pessoas cada local precisa
alter table app.ministry_spots add column if not exists people_needed int not null default 1 check (people_needed between 1 and 50);

CREATE OR REPLACE FUNCTION app.v39_min_locations(p_church_id uuid, p_ministry_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare m app.ministries; v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object('podeEditar', v_edit, 'pontos', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.name, 'localId', s.location_id, 'localNome', cl.name, 'orientacoes', s.guidance, 'pessoas', s.people_needed, 'status', s.status,
             'motivo', case when v_edit then s.inactivation_reason end) order by s.status, lower(s.name))
      from app.ministry_spots s left join app.church_locations cl on cl.id = s.location_id
     where s.ministry_id = m.id and (s.status = 'active' or v_edit)), '[]'::jsonb), 'locais', coalesce((
    select jsonb_agg(jsonb_build_object('id', l.id, 'nome', l.name, 'capacidade', l.capacity, 'obs', l.notes, 'status', l.status, 'orientacoes', n.guidance)
           order by l.status, lower(l.name))
      from app.church_locations l left join app.ministry_location_notes n on n.location_id = l.id and n.ministry_id = m.id
     where l.church_id = p_church_id and (l.status = 'active' or v_edit)), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_spot_save(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  m app.ministries; s app.ministry_spots; v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid;
  v_nome text := nullif(btrim(p->>'nome'), ''); v_loc uuid := nullif(p->>'localId', '')::uuid;
  v_st text := coalesce(nullif(p->>'status', ''), 'active'); v_mot text := nullif(btrim(p->>'motivo'), '');
  v_qtd int := nullif(p->>'pessoas', '')::int;   -- LOCAL_ESCALA_1
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  if v_st not in ('active', 'inactive') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Situacao invalida'); end if;
  if v_id is not null then
    select * into s from app.ministry_spots where id = v_id and ministry_id = m.id and church_id = p_church_id for update;
    if s.id is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
  end if;
  if v_st = 'inactive' and s.status = 'active' and v_mot is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if v_nome is null then perform app.raise_domain_error('LOCATION_NAME_REQUIRED', 'Informe o nome do local'); end if;
  if length(v_nome) > 80 then perform app.raise_domain_error('LOCATION_NAME_TOO_LONG', 'Nome do local com ate 80 caracteres'); end if;
  if v_loc is not null and not exists (select 1 from app.church_locations where id = v_loc and church_id = p_church_id) then
    perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local da igreja nao encontrado');
  end if;
  if v_st = 'active' and exists (select 1 from app.ministry_spots x where x.ministry_id = m.id and x.status = 'active'
       and lower(btrim(x.name)) = lower(v_nome) and x.id is distinct from v_id) then
    perform app.raise_domain_error('LOCATION_DUPLICATE', 'Ja existe local ativo com este nome');
  end if;
  if v_qtd is not null and (v_qtd < 1 or v_qtd > 50) then perform app.raise_domain_error('LOCATION_PEOPLE_INVALID', 'Quantidade de pessoas entre 1 e 50'); end if;
  if v_id is null then
    insert into app.ministry_spots (church_id, ministry_id, name, location_id, guidance, people_needed, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_loc, nullif(btrim(p->>'orientacoes'), ''), coalesce(v_qtd, 1), v_me, v_me) returning id into v_id;
  else
    update app.ministry_spots set name = v_nome, location_id = v_loc, guidance = nullif(btrim(p->>'orientacoes'), ''), people_needed = coalesce(v_qtd, people_needed), status = v_st,
      inactivation_reason = case when v_st = 'inactive' then coalesce(left(v_mot, 300), inactivation_reason) end,
      updated_at = now(), updated_by_user_account_id = v_me where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function app.v39_min_event_spots(p_church_id uuid, p_ministry_id uuid, p_event_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare m app.ministries; e app.church_events; v_lid boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  e := private.v39_min_esc_event_ok(p_church_id, m.id, p_event_id);
  v_lid := coalesce(private.v39_min_role(p_church_id, m.id) in ('admin','leader'), false);
  return jsonb_build_object(
    'locais', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.name, 'orientacoes', s.guidance, 'pessoas', s.people_needed) order by lower(s.name))
        from app.ministry_spots s where s.ministry_id = m.id and s.church_id = p_church_id and s.status = 'active'), '[]'::jsonb),
    'equipe', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'localId', x.spot_id))
        from app.ministry_event_staff x where x.event_id = e.id and x.ministry_id = m.id and x.status = 'active'
         and x.spot_id is not null and (v_lid or x.published_at is not null)), '[]'::jsonb),
    'historico', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('pessoaId', h.person_id, 'localId', h.spot_id, 'vezes', h.n, 'ultima', h.ult))
        from (select x.person_id, x.spot_id, count(*) n, max(ev.starts_at) ult from app.ministry_event_staff x
                join app.church_events ev on ev.id = x.event_id
               where x.ministry_id = m.id and x.church_id = p_church_id and x.status = 'active' and x.spot_id is not null and x.event_id <> e.id
                 and ev.status <> 'cancelled' and ev.starts_at > now() - interval '180 days'
               group by 1, 2) h), '[]'::jsonb) else '[]'::jsonb end);
end $f$;

create or replace function app.v39_min_event_spots_set(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_me uuid := app.current_user_account_id(); m app.ministries; e app.church_events; it jsonb; v_pes uuid; v_spot uuid; v_nome text;
  s app.ministry_event_staff; n int := 0;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId','')::uuid, 'leader');
  e := private.v39_min_esc_event_ok(p_church_id, m.id, nullif(p->>'eventoId','')::uuid);
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  for it in select * from jsonb_array_elements(coalesce(p->'locais', '[]'::jsonb)) loop
    v_pes := nullif(it->>'pessoaId','')::uuid; v_spot := nullif(it->>'localId','')::uuid; v_nome := null;
    select * into s from app.ministry_event_staff where event_id = e.id and ministry_id = m.id and church_id = p_church_id and person_id = v_pes and status = 'active';
    if s.id is null or s.spot_id is not distinct from v_spot then continue; end if;
    if v_spot is not null then
      select name into v_nome from app.ministry_spots where id = v_spot and ministry_id = m.id and church_id = p_church_id and status = 'active';
      if v_nome is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
    end if;
    update app.ministry_event_staff set spot_id = v_spot, updated_by_user_account_id = v_me where id = s.id;
    n := n + 1;
    -- so avisa quando um local ja combinado muda, em escala publicada
    if s.published_at is not null and s.spot_id is not null and v_spot is not null and e.starts_at > now() then
      perform private.v39_notify(p_church_id, s.person_id, 'min_escala_local', 'Seu local mudou em ' || m.name,
        private.v39_min_esc_label(e) || ': agora você fica em ' || v_nome || '.', 'ministry_event_staff', s.id,
        jsonb_build_object('event_id', e.id, 'ministry_id', m.id));
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'alterados', n);
end $f$;
revoke all on function app.v39_min_event_spots(uuid, uuid, uuid) from public, anon;
revoke all on function app.v39_min_event_spots_set(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_event_spots(uuid, uuid, uuid) to authenticated;
grant execute on function app.v39_min_event_spots_set(uuid, jsonb) to authenticated;

do $t$
declare v_church uuid; v_min uuid; v_ev uuid; v_lid uuid; v_p1 uuid; v_vol uuid; v_spot uuid; v_spot2 uuid; v_outro uuid; r jsonb; n int; v_err text;
begin
  select m.church_id, m.id, ua.auth_user_id, e.id into v_church, v_min, v_lid, v_ev
    from app.ministries m
    join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type = 'leader'
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = m.church_id and c.status = 'active'
    join app.church_events e on e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now()
   where m.kind <> 'kids' and m.status = 'active' limit 1;
  if v_min is null then raise exception 'sem ministerio para o teste'; end if;
  select x.person_id, u.auth_user_id into v_p1, v_vol from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access a on a.user_account_id = u.id and a.church_id = v_church and a.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') limit 1;
  delete from app.ministry_schedule_rules where ministry_id = v_min and person_id = v_p1;
  perform set_config('request.jwt.claim.sub', v_lid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid, 'role', 'authenticated')::text, true);
  v_spot := (app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste local A', 'pessoas', 3))->>'id')::uuid;
  v_spot2 := (app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste local B'))->>'id')::uuid;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1))));
  perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'id', v_spot, 'nome', 'Teste local A'));
  if (select people_needed from app.ministry_spots where id = v_spot) <> 3 then raise exception 'T7 perdeu a quantidade'; end if;
  if (select people_needed from app.ministry_spots where id = v_spot2) <> 1 then raise exception 'T7 padrao diferente de 1'; end if;
  v_err := null;
  begin perform app.v39_min_spot_save(v_church, jsonb_build_object('ministerioId', v_min, 'nome', 'Teste local C', 'pessoas', 0)); exception when others then v_err := sqlerrm; end;
  if v_err is null then raise exception 'T8 aceitou zero'; end if;
  if not exists (select 1 from jsonb_array_elements(app.v39_min_locations(v_church, v_min)->'pontos') x where (x->>'id')::uuid = v_spot and (x->>'pessoas')::int = 3) then raise exception 'T9 lista sem a quantidade'; end if;
  set local role authenticated;
  r := app.v39_min_event_spots_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'locais', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'localId', v_spot))));
  r := app.v39_min_event_spots(v_church, v_min, v_ev);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r->'equipe') x where (x->>'localId')::uuid = v_spot) then raise exception 'T1 local nao gravou: %', r->'equipe'; end if;
  perform set_config('request.jwt.claim.sub', v_vol::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_vol, 'role', 'authenticated')::text, true);
  r := app.v39_min_event_spots(v_church, v_min, v_ev);
  if not coalesce(private.v39_min_role(v_church, v_min) in ('admin','leader'), false) then
    if jsonb_array_length(r->'equipe') <> 0 then raise exception 'T2 voluntario viu rascunho'; end if;
    v_err := null;
    begin perform app.v39_min_event_spots_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'locais', '[]'::jsonb)); exception when others then v_err := sqlerrm; end;
    if v_err is null then raise exception 'T3 voluntario gravou'; end if;
  end if;
  perform set_config('request.jwt.claim.sub', v_lid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid, 'role', 'authenticated')::text, true);
  select s.id into v_outro from app.ministry_spots s where s.ministry_id <> v_min limit 1;
  if v_outro is not null then
    v_err := null;
    begin perform app.v39_min_event_spots_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'locais', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'localId', v_outro)))); exception when others then v_err := sqlerrm; end;
    if v_err is null then raise exception 'T4 aceitou local de outro ministerio'; end if;
  end if;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', true, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1))));
  perform app.v39_min_event_spots_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'locais', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'localId', v_spot2))));
  select count(*) into n from app.notifications where church_id = v_church and notification_type = 'min_escala_local' and created_at >= now();
  if n <> 1 then raise exception 'T5 esperava 1 aviso de local, veio %', n; end if;
  if has_function_privilege('anon', 'app.v39_min_event_spots(uuid, uuid, uuid)', 'execute') or has_function_privilege('anon', 'app.v39_min_event_spots_set(uuid, jsonb)', 'execute') then raise exception 'T6 anon executa'; end if;
  raise exception 'TESTE LOCAL_ESCALA_1 CONCLUIDO (nada foi gravado): T1-T9 ok';
end $t$;
