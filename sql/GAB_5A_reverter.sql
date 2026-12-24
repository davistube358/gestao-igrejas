-- Reverte a GAB_5A: volta a exigir o nível Pastor para o Master criar agenda (definição da GAB_1).
create or replace function app.v39_gab_agenda_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_id uuid := nullif(p->>'id', '')::uuid; v_tit text := btrim(coalesce(p->>'titulo', ''));
  v_h jsonb := p->'horarios'; v_dur integer; e jsonb; g app.pastoral_agendas;
begin
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem a funcao de atender'); end if;
  if v_id is not null then
    select * into g from app.pastoral_agendas where id = v_id and church_id = p_church_id for update;
    if g.id is null or not private.v39_gab_owner(p_church_id, v_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o dono altera a agenda'); end if;
  else
    -- Master passa em toda permissão: para ter agenda precisa também do nível Pastor
    if exists (select 1 from app.church_user_access c join app.user_profile_assignments u on u.church_user_access_id = c.id
                 join app.access_profiles ap on ap.id = u.profile_id
                where c.church_id = p_church_id and c.user_account_id = app.current_user_account_id() and c.status = 'active' and ap.code = 'master'
                  and (u.valid_until is null or u.valid_until > now()))
       and not exists (select 1 from app.church_user_access c join app.user_profile_assignments u on u.church_user_access_id = c.id
                 join app.access_profiles ap on ap.id = u.profile_id
                where c.church_id = p_church_id and c.user_account_id = app.current_user_account_id() and c.status = 'active' and ap.code = 'pastor'
                  and (u.valid_until is null or u.valid_until > now())) then
      perform app.raise_domain_error('GAB_PASTOR_REQUIRED', 'Para ter agenda pastoral e preciso ter o nivel Pastor'); end if;
  end if;
  if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED', 'Informe o titulo da agenda'); end if;
  begin
    v_dur := coalesce(nullif(p->>'duracao', '')::int, g.slot_minutes, 30);
    v_h := coalesce(v_h, g.weekly, '[]'::jsonb);
    if v_dur not between 10 and 240 or jsonb_typeof(v_h) <> 'array' or jsonb_array_length(v_h) > 28 then raise exception 'x'; end if;
    for e in select value from jsonb_array_elements(v_h) loop
      if e->>'dow' is null or e->>'ini' is null or e->>'fim' is null or (e->>'dow')::int not between 0 and 6
         or (e->>'ini')::time >= (e->>'fim')::time then raise exception 'x'; end if;
    end loop;
  exception when others then
    perform app.raise_domain_error('AGENDA_HOURS_INVALID', 'Confira os horarios: inicio antes do fim, dias de 0 a 6');
  end;
  begin
    if v_id is null then
      insert into app.pastoral_agendas (church_id, person_id, title, location, slot_minutes, weekly, active, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_me, left(v_tit, 120), nullif(left(btrim(coalesce(p->>'local', '')), 160), ''), v_dur, v_h,
              coalesce((p->>'ativa')::boolean, true), app.current_user_account_id(), app.current_user_account_id())
      returning id into v_id;
    else
      update app.pastoral_agendas set title = left(v_tit, 120),
             location = case when p ? 'local' then nullif(left(btrim(coalesce(p->>'local', '')), 160), '') else location end,
             slot_minutes = v_dur, weekly = v_h, active = coalesce((p->>'ativa')::boolean, active),
             removed = removed and not coalesce((p->>'ativa')::boolean, active),
             updated_at = now(), updated_by_user_account_id = app.current_user_account_id()
       where id = v_id;
    end if;
  exception when unique_violation then
    perform app.raise_domain_error('GAB_AGENDA_DUPLICATE', 'Voce ja tem uma agenda ativa');
  end;
  perform private.v39_gab_log(p_church_id, 'agenda', v_id, 'saved', jsonb_build_object('duracao', v_dur, 'horarios', v_h));
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;
