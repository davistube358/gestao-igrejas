drop function if exists app.v39_min_event_spots(uuid, uuid, uuid);
drop function if exists app.v39_min_event_spots_set(uuid, jsonb);
alter table app.ministry_event_staff drop column if exists spot_id;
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
    select jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.name, 'localId', s.location_id, 'localNome', cl.name, 'orientacoes', s.guidance, 'status', s.status,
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
  if v_id is null then
    insert into app.ministry_spots (church_id, ministry_id, name, location_id, guidance, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, m.id, v_nome, v_loc, nullif(btrim(p->>'orientacoes'), ''), v_me, v_me) returning id into v_id;
  else
    update app.ministry_spots set name = v_nome, location_id = v_loc, guidance = nullif(btrim(p->>'orientacoes'), ''), status = v_st,
      inactivation_reason = case when v_st = 'inactive' then coalesce(left(v_mot, 300), inactivation_reason) end,
      updated_at = now(), updated_by_user_account_id = v_me where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;
alter table app.ministry_spots drop column if exists people_needed;
