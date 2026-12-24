-- Reverte o MIN_PERFIL_1.
drop function if exists app.v39_min_my_profile(uuid, uuid);
drop function if exists app.v39_min_my_profile_save(uuid, jsonb);
drop function if exists app.v39_min_sched_generate(uuid, uuid, date, date, integer);
CREATE OR REPLACE FUNCTION app.v39_min_sched_generate(p_church_id uuid, p_ministry_id uuid, p_de date, p_ate date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  m app.ministries; e app.church_events; v_tz text; v_dia date; v_ini date; v_aloc jsonb; v_vagas jsonb; v_out jsonb := '[]'::jsonb; v_ev jsonb; v_pessoas jsonb;
  w record; v_pes uuid; v_nome text; v_ano jsonb; v_prop jsonb := '{}'::jsonb; v_tem_prof boolean; v_tem_aux boolean;
begin
  perform private.v39_min_need(p_church_id, p_ministry_id, 'ministries.schedules.manage');
  select * into m from app.ministries where id = p_ministry_id and church_id = p_church_id;
  if m.id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 100 then perform app.raise_domain_error('MIN_SCHED_PERIOD', 'Escolha um periodo de ate 3 meses'); end if;
  v_tz := private.v39_min_tz(p_church_id);
  v_ini := least(date_trunc('year', p_de)::date, date_trunc('month', p_de)::date - 14);

  create temp table _eq on commit drop as
  select mm.person_id as pes, mm.id as membro, coalesce(nullif(btrim(p.preferred_name),''), p.full_name) as nome,
         greatest(1, least(12, (extract(year from age(p_de, greatest(coalesce(mm.approved_at, mm.created_at)::date, date_trunc('year', p_de)::date))) * 12
                              + extract(month from age(p_de, greatest(coalesce(mm.approved_at, mm.created_at)::date, date_trunc('year', p_de)::date))))::int)) as meses
    from app.ministry_memberships mm join app.people p on p.id = mm.person_id
   where mm.ministry_id = p_ministry_id and mm.church_id = p_church_id and mm.status = 'active'
     and exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = mm.person_id and ua.status = 'active' and cua.church_id = p_church_id and cua.status = 'active');
  create temp table _fn on commit drop as
  select q.pes, f.id as fid, lower(f.name) as nome from _eq q
    join app.ministry_member_functions mf on mf.membership_id = q.membro and mf.status = 'approved'
    join app.ministry_functions f on f.id = mf.function_id and f.is_active and f.ministry_id = p_ministry_id;
  v_tem_prof := exists (select 1 from app.ministry_functions where ministry_id = p_ministry_id and is_active and lower(name) like 'prof%');
  v_tem_aux := exists (select 1 from app.ministry_functions where ministry_id = p_ministry_id and is_active and lower(name) like 'aux%');

  select coalesce(jsonb_agg(jsonb_build_object('p', t.p, 'ev', t.ev, 'd', (o.starts_at at time zone v_tz)::date)), '[]'::jsonb) into v_aloc
    from (select s.person_id p, s.event_id ev from app.ministry_event_staff s where s.ministry_id = p_ministry_id and s.status = 'active' and s.response_status <> 'declined'
          union select s.person_id, x.event_id from app.kids_event_room_staff s join app.kids_event_rooms x on x.id = s.event_room_id
                 join app.church_events ce on ce.id = x.event_id
                 where ce.ministry_id = p_ministry_id and s.church_id = p_church_id and s.status = 'active' and s.response_status <> 'declined') t
    join app.church_events o on o.id = t.ev and o.status <> 'cancelled' and o.church_id = p_church_id
   where (o.starts_at at time zone v_tz)::date between v_ini and p_ate + 14;

  for e in select * from app.church_events where ministry_id = p_ministry_id and church_id = p_church_id and status not in ('completed','cancelled')
              and (starts_at at time zone v_tz)::date between p_de and p_ate and starts_at > now() order by starts_at loop
    v_dia := (e.starts_at at time zone v_tz)::date;
    if m.kind = 'kids' then
      perform private.v39_kids_event_rooms_ensure(p_church_id, p_ministry_id, e);
      select coalesce(jsonb_agg(v.j), '[]'::jsonb) into v_vagas from (
        select jsonb_build_object('salaId', r.id, 'sala', r.name, 'papel', t.papel) j
          from app.kids_event_rooms r left join app.kids_rooms k on k.id = r.room_id
          cross join lateral (values ('professor', coalesce(k.teachers_needed, 1)), ('auxiliar', coalesce(k.assistants_needed, 0))) t(papel, qtd)
          cross join lateral generate_series(1, greatest(0, t.qtd - (select count(*) from app.kids_event_room_staff s
                 where s.event_room_id = r.id and s.status = 'active' and s.response_status <> 'declined' and s.staff_role = t.papel)::int)) g
         where r.event_id = e.id and r.church_id = p_church_id and r.status = 'open'
         order by (t.papel = 'auxiliar'), r.sort_order, r.name) v;
    else
      select coalesce(jsonb_agg(v.j), '[]'::jsonb) into v_vagas from (
        select jsonb_build_object('funcaoId', f.id, 'papel', f.name) j
          from app.ministry_functions f
          cross join lateral generate_series(1, greatest(0, f.per_event - (select count(*) from app.ministry_event_staff s
                 where s.event_id = e.id and s.function_id = f.id and s.status = 'active' and s.response_status <> 'declined')::int)) g
         where f.ministry_id = p_ministry_id and f.is_active and not f.is_leadership and f.per_event > 0
         order by (select count(*) from _fn x where x.fid = f.id), f.name) v;
    end if;

    v_ev := '[]'::jsonb;
    for w in select * from jsonb_to_recordset(v_vagas) a("salaId" uuid, sala text, "funcaoId" uuid, papel text) loop
      v_pes := null; v_nome := null;
      select q.pes, q.nome into v_pes, v_nome from _eq q
       where (case when m.kind <> 'kids' then exists (select 1 from _fn x where x.pes = q.pes and x.fid = w."funcaoId")
                   when w.papel = 'professor' then not v_tem_prof or exists (select 1 from _fn x where x.pes = q.pes and x.nome like 'prof%')
                   else not v_tem_aux or exists (select 1 from _fn x where x.pes = q.pes and x.nome like 'aux%') end)
         and not exists (select 1 from app.ministry_event_staff s where s.event_id = e.id and s.person_id = q.pes and s.status = 'active' and s.response_status = 'declined')
         and not exists (select 1 from app.kids_event_room_staff s join app.kids_event_rooms x on x.id = s.event_room_id where x.event_id = e.id and s.person_id = q.pes and s.status = 'active' and s.response_status = 'declined')
         and private.v39_sched_motivo(p_church_id, p_ministry_id, q.pes, e.id, v_aloc) is null
       order by
         (exists (select 1 from app.ministry_schedule_rules r join jsonb_to_recordset(v_aloc) a(p uuid, ev uuid) on a.ev = e.id
                   where r.ministry_id = p_ministry_id and ((r.person_id = q.pes and r.prefer_with = a.p) or (r.person_id = a.p and r.prefer_with = q.pes)))) desc,
         (select count(*) from jsonb_to_recordset(v_aloc) a(p uuid, d date) where a.p = q.pes and date_trunc('month', a.d) = date_trunc('month', v_dia)),
         (select count(*) from jsonb_to_recordset(v_aloc) a(p uuid, d date) where a.p = q.pes and date_trunc('year', a.d) = date_trunc('year', v_dia))::numeric / q.meses,
         (select max(a.d) from jsonb_to_recordset(v_aloc) a(p uuid, d date) where a.p = q.pes and a.d <= v_dia) nulls first,
         q.nome, q.pes
       limit 1;
      if v_pes is not null then
        v_aloc := v_aloc || jsonb_build_object('p', v_pes, 'ev', e.id, 'd', v_dia);
        v_prop := jsonb_set(v_prop, array[v_pes::text], to_jsonb(coalesce((v_prop->>v_pes::text)::int, 0) + 1));
      end if;
      v_ev := v_ev || jsonb_build_object('salaId', w."salaId", 'sala', w.sala, 'funcaoId', w."funcaoId", 'papel', w.papel, 'pessoaId', v_pes, 'nome', v_nome);
    end loop;

    select coalesce(jsonb_agg(jsonb_build_object('pessoaId', q.pes, 'nome', q.nome,
             'funcoes', (select coalesce(jsonb_agg(x.fid), '[]'::jsonb) from _fn x where x.pes = q.pes),
             'professor', not v_tem_prof or exists (select 1 from _fn x where x.pes = q.pes and x.nome like 'prof%'),
             'auxiliar', not v_tem_aux or exists (select 1 from _fn x where x.pes = q.pes and x.nome like 'aux%'),
             'motivo', private.v39_sched_motivo(p_church_id, p_ministry_id, q.pes, e.id,
                         (select coalesce(jsonb_agg(a), '[]'::jsonb) from jsonb_array_elements(v_aloc) a where not (a->>'ev' = e.id::text and a->>'p' = q.pes::text)))) order by q.nome), '[]'::jsonb)
      into v_pessoas from _eq q;

    v_out := v_out || jsonb_build_object('eventoId', e.id, 'nome', e.name, 'inicio', e.starts_at, 'vagas', v_ev, 'pessoas', v_pessoas,
      'fixos', case when m.kind = 'kids' then
          (select coalesce(jsonb_agg(jsonb_build_object('salaId', r.id, 'sala', r.name, 'pessoaId', s.person_id, 'papel', s.staff_role, 'resposta', s.response_status, 'nome', coalesce(nullif(btrim(p.preferred_name),''), p.full_name))), '[]'::jsonb)
             from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id join app.people p on p.id = s.person_id where r.event_id = e.id and s.status = 'active')
        else
          (select coalesce(jsonb_agg(jsonb_build_object('pessoaId', s.person_id, 'funcaoId', s.function_id, 'papel', s.staff_role, 'resposta', s.response_status, 'nome', coalesce(nullif(btrim(p.preferred_name),''), p.full_name))), '[]'::jsonb)
             from app.ministry_event_staff s join app.people p on p.id = s.person_id where s.event_id = e.id and s.status = 'active')
        end);
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('pessoaId', q.pes, 'nome', q.nome, 'meses', q.meses, 'propostas', coalesce((v_prop->>q.pes::text)::int, 0),
           'ano', (select count(*) from jsonb_to_recordset(v_aloc) a(p uuid, d date) where a.p = q.pes and date_trunc('year', a.d) = date_trunc('year', p_de))) order by q.nome), '[]'::jsonb)
    into v_ano from _eq q;
  drop table _eq; drop table _fn;
  return jsonb_build_object('tipo', m.kind, 'eventos', v_out, 'participacao', v_ano);
end $function$;
revoke all on function app.v39_min_sched_generate(uuid, uuid, date, date) from public, anon;
grant execute on function app.v39_min_sched_generate(uuid, uuid, date, date) to authenticated;

CREATE OR REPLACE FUNCTION app.v39_min_my_schedule(p_church_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_me uuid := app.current_user_account_id(); v_pes uuid;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  return jsonb_build_object(
    'escalas', coalesce((
      select jsonb_agg(jsonb_build_object('staffId', s.id, 'ministerioId', m.id, 'ministerio', m.name, 'eventoId', e.id, 'evento', e.name, 'inicio', e.starts_at, 'fim', e.ends_at,
                                          'local', e.location_text, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
                                          'transferencia', (select jsonb_build_object('id', t.id, 'status', t.status, 'para', private.v39_min_nome(t.to_person_id))
                                                              from app.ministry_staff_transfers t where t.staff_id = s.id and t.status in ('pending_target','pending_leader'))) order by e.starts_at)
        from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where s.church_id = p_church_id and s.person_id = v_pes and s.status = 'active' and s.published_at is not null and e.status not in ('cancelled')
         and e.starts_at > now() - interval '12 hours' and e.starts_at < now() + interval '60 days'), '[]'::jsonb),
    'paraMim', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'motivo', t.reason, 'ministerio', m.name, 'ministerioId', m.id,
                                          'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.to_person_id = v_pes and t.status = 'pending_target' and e.status not in ('completed','cancelled') and e.starts_at > now()), '[]'::jsonb),
    'autorizar', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'para', private.v39_min_nome(t.to_person_id), 'motivo', t.reason,
                                          'ministerio', m.name, 'ministerioId', m.id, 'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.status = 'pending_leader' and e.status not in ('completed','cancelled') and e.starts_at > now()
         and private.v39_min_role(p_church_id, m.id) in ('admin','leader')), '[]'::jsonb));
end $function$;
