-- MIN_PERFIL_1: perfil proprio na escala, limite de cultos no gerador e paleta em Minhas escalas.

-- o proprio voluntario ve e altera o que e dele na escala (funcoes e restricoes); a pessoa vem sempre da conta logada
create or replace function app.v39_min_my_profile(p_church_id uuid, p_ministry_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare v_pes uuid; mm app.ministry_memberships; r app.ministry_schedule_rules;
begin
  perform private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_pes := private.v39_min_esc_me();
  select * into mm from app.ministry_memberships where church_id = p_church_id and ministry_id = p_ministry_id and person_id = v_pes and status in ('active','paused') limit 1;
  if mm.id is null then perform app.raise_domain_error('MIN_NOT_MEMBER', 'So quem esta na equipe tem perfil na escala'); end if;
  select * into r from app.ministry_schedule_rules where church_id = p_church_id and ministry_id = p_ministry_id and person_id = v_pes;
  return jsonb_build_object(
    'funcoes', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'nome', f.name,
                   'minha', exists (select 1 from app.ministry_member_functions mf where mf.membership_id = mm.id and mf.function_id = f.id and mf.status = 'approved'),
                   'travada', f.is_leadership or f.requires_approval or exists (select 1 from app.access_profiles ap where ap.ministry_function_id = f.id and ap.kind = 'function' and ap.is_active)) order by f.name)
                 from app.ministry_functions f where f.ministry_id = p_ministry_id and f.is_active), '[]'::jsonb),
    'principalId', mm.primary_function_id,
    'regra', jsonb_build_object('maxMes', r.max_month, 'dias', r.weekdays, 'periodos', r.periods, 'semanasSeguidas', coalesce(r.consecutive_weeks, true),
                                'nuncaCom', coalesce(to_jsonb(r.never_with), '[]'::jsonb), 'preferirCom', r.prefer_with),
    'colegas', coalesce((select jsonb_agg(jsonb_build_object('id', x.person_id, 'nome', private.v39_min_nome(x.person_id)) order by private.v39_min_nome(x.person_id))
                 from app.ministry_memberships x where x.ministry_id = p_ministry_id and x.church_id = p_church_id and x.status = 'active' and x.person_id <> v_pes), '[]'::jsonb));
end $function$;
revoke all on function app.v39_min_my_profile(uuid, uuid) from public, anon;
grant execute on function app.v39_min_my_profile(uuid, uuid) to authenticated;

create or replace function app.v39_min_my_profile_save(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare
  v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId','')::uuid; v_pes uuid; mm app.ministry_memberships; m app.ministries;
  v_funcs uuid[]; v_antes uuid[]; v_depois uuid[]; v_livres uuid[]; v_nunca uuid[]; v_pref uuid := nullif(p->>'preferirCom','')::uuid; v_princ uuid := nullif(p->>'principalId','')::uuid; f uuid;
begin
  perform private.v39_min_esc_need(p_church_id, v_min, 'volunteer');
  v_pes := private.v39_min_esc_me();
  select * into mm from app.ministry_memberships where church_id = p_church_id and ministry_id = v_min and person_id = v_pes and status in ('active','paused') limit 1 for update;
  if mm.id is null then perform app.raise_domain_error('MIN_NOT_MEMBER', 'So quem esta na equipe tem perfil na escala'); end if;
  select * into m from app.ministries where id = v_min;
  -- funcoes que a propria pessoa pode mudar: ativas, sem lideranca, sem aprovacao e sem perfil de acesso ligado
  select coalesce(array_agg(x.id), '{}') into v_livres from app.ministry_functions x where x.ministry_id = v_min and x.is_active and not x.is_leadership and not x.requires_approval
     and not exists (select 1 from app.access_profiles ap where ap.ministry_function_id = x.id and ap.kind = 'function' and ap.is_active);
  select coalesce(array_agg(function_id order by function_id), '{}') into v_antes from app.ministry_member_functions where membership_id = mm.id and status = 'approved';
  if jsonb_typeof(p->'funcoes') = 'array' then
    select coalesce(array_agg(distinct x::uuid), '{}') into v_funcs from jsonb_array_elements_text(p->'funcoes') x;
    foreach f in array v_funcs loop
      if f = any (v_livres) then
        insert into app.ministry_member_functions (membership_id, function_id, status, requested_at, approved_at, approved_by_user_account_id)
        values (mm.id, f, 'approved', now(), now(), v_me)
        on conflict (membership_id, function_id) do update set status = 'approved', approved_at = now(), approved_by_user_account_id = v_me,
               rejected_at = null, rejection_reason = null, revoked_at = null, revocation_reason = null
         where app.ministry_member_functions.status <> 'approved';
      elsif not (f = any (v_antes)) then
        perform app.raise_domain_error('MIN_FUNCTION_LOCKED', 'Essa funcao e definida pelo lider');
      end if;
    end loop;
    update app.ministry_member_functions set status = 'revoked', revoked_at = now(), revocation_reason = 'Retirada pela propria pessoa'
     where membership_id = mm.id and status = 'approved' and function_id = any (v_livres) and not (function_id = any (v_funcs));
  end if;
  select coalesce(array_agg(function_id order by function_id), '{}') into v_depois from app.ministry_member_functions where membership_id = mm.id and status = 'approved';
  if v_princ is not null and not (v_princ = any (v_depois)) then v_princ := null; end if;
  update app.ministry_memberships set primary_function_id = v_princ, updated_by_user_account_id = v_me where id = mm.id;

  select coalesce(array_agg(distinct x::uuid), '{}') into v_nunca from jsonb_array_elements_text(coalesce(p->'nuncaCom','[]'::jsonb)) x where x::uuid <> v_pes;
  if v_pref = v_pes then v_pref := null; end if;
  if v_pref = any (v_nunca) then perform app.raise_domain_error('MIN_RULE_CONFLICT', 'A mesma pessoa nao pode estar em "junto com" e "nunca junto com"'); end if;
  if exists (select 1 from unnest(v_nunca || v_pref) u(id) where u.id is not null and not exists (select 1 from app.ministry_memberships x where x.ministry_id = v_min and x.person_id = u.id)) then
    perform app.raise_domain_error('MIN_STAFF_NOT_MEMBER', 'A pessoa precisa estar na equipe do ministerio'); end if;
  insert into app.ministry_schedule_rules (church_id, ministry_id, person_id, max_month, weekdays, periods, consecutive_weeks, never_with, prefer_with, updated_by_user_account_id)
  values (p_church_id, v_min, v_pes, nullif(p->>'maxMes','')::int,
          case when jsonb_typeof(p->'dias') = 'array' then (select array_agg(x::int) from jsonb_array_elements_text(p->'dias') x) end,
          case when jsonb_typeof(p->'periodos') = 'array' then (select array_agg(x) from jsonb_array_elements_text(p->'periodos') x) end,
          coalesce((p->>'semanasSeguidas')::boolean, true), v_nunca, v_pref, v_me)
  on conflict (ministry_id, person_id) do update set max_month = excluded.max_month, weekdays = excluded.weekdays, periods = excluded.periods,
    consecutive_weeks = excluded.consecutive_weeks, never_with = excluded.never_with, prefer_with = excluded.prefer_with,
    updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id;   -- a observacao do lider nao muda

  if v_antes is distinct from v_depois then
    perform private.v39_kids_notify_leaders(p_church_id, v_min, 'min_perfil', 'Funções alteradas em ' || m.name,
              private.v39_min_nome(v_pes) || ' atualizou as próprias funções na escala.', 'ministries', v_min, jsonb_build_object('ministry_id', v_min, 'person_id', v_pes));
  end if;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_my_profile_save', 'ministries', v_min, v_pes, 'standard', null,
                                 jsonb_build_object('functions_before', to_jsonb(v_antes), 'functions_after', to_jsonb(v_depois)));
  return jsonb_build_object('ok', true);
end $function$;
revoke all on function app.v39_min_my_profile_save(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_my_profile_save(uuid, jsonb) to authenticated;

-- gerador: passa a aceitar a quantidade de cultos (chamada antiga, sem o parametro, segue igual)
drop function if exists app.v39_min_sched_generate(uuid, uuid, date, date);
CREATE OR REPLACE FUNCTION app.v39_min_sched_generate(p_church_id uuid, p_ministry_id uuid, p_de date, p_ate date, p_limite integer DEFAULT NULL::integer)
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
              and (starts_at at time zone v_tz)::date between p_de and p_ate and starts_at > now() order by starts_at limit coalesce(least(greatest(p_limite, 1), 10), 200) loop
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
revoke all on function app.v39_min_sched_generate(uuid, uuid, date, date, integer) from public, anon;
grant execute on function app.v39_min_sched_generate(uuid, uuid, date, date, integer) to authenticated;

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
                                          'local', e.location_text, 'funcao', s.staff_role,
                                          'paleta', (select d.palette_name from app.ministry_event_details d where d.event_id = e.id), 'cores', (select to_jsonb(d.palette_colors) from app.ministry_event_details d where d.event_id = e.id), 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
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

do $t$
declare
  v_church uuid; v_min uuid; v_ev uuid; v_lid_auth uuid; v_p1 uuid; v_p2 uuid; v_p1_auth uuid; f1 uuid; f2 uuid; r jsonb; v_s1 uuid; n int; v_ok boolean; v_err text; v_pode boolean;
begin
  -- ministerio (nao Kids) com lider com acesso, 2 voluntarios com acesso e um culto futuro
  select m.church_id, m.id, ua.auth_user_id into v_church, v_min, v_lid_auth
    from app.ministries m join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type = 'leader'
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = m.church_id and cua.status = 'active'
   where m.kind <> 'kids' and m.status = 'active'
     and (select count(*) from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
            join app.church_user_access c on c.user_account_id = u.id and c.church_id = m.church_id and c.status = 'active'
           where x.ministry_id = m.id and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator')) >= 2
     and exists (select 1 from app.church_events e where e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now()) limit 1;
  if v_min is null then raise exception 'sem ministerio para o teste'; end if;
  select x.person_id, u.auth_user_id into v_p1, v_p1_auth from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_church and c.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') limit 1;
  select x.person_id into v_p2 from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_church and c.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') and x.person_id <> v_p1 limit 1;
  select e.id into v_ev from app.church_events e where e.ministry_id = v_min and e.status in ('planned','open') and e.starts_at > now() order by e.starts_at desc limit 1;
  update app.ministry_event_staff set status = 'removed', removed_at = now() where event_id = v_ev and status = 'active';
  delete from app.ministry_schedule_rules where ministry_id = v_min and (person_id in (v_p1, v_p2));
  insert into app.ministry_functions (ministry_id, name, code, requires_approval) values (v_min, 'ZZ F1', 'zzf1', false) returning id into f1;
  insert into app.ministry_functions (ministry_id, name, code, requires_approval) values (v_min, 'ZZ F2', 'zzf2', false) returning id into f2;
  insert into app.ministry_member_functions (membership_id, function_id, status, approved_at, approved_by_user_account_id)
    select id, f1, 'approved', now(), (select id from app.user_accounts where auth_user_id = v_lid_auth) from app.ministry_memberships where ministry_id = v_min and person_id in (v_p1, v_p2) and status = 'active';
  insert into app.ministry_member_functions (membership_id, function_id, status, approved_at, approved_by_user_account_id)
    select id, f2, 'approved', now() + interval '1 second', (select id from app.user_accounts where auth_user_id = v_lid_auth) from app.ministry_memberships where ministry_id = v_min and person_id = v_p1 and status = 'active';

  perform set_config('request.jwt.claim.sub', v_lid_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid_auth, 'role', 'authenticated')::text, true);
  -- voluntario ve o proprio perfil
  update app.ministry_functions set is_leadership = true where id = f2;
  delete from app.ministry_member_functions where function_id = f2;
  insert into app.ministry_schedule_rules (church_id, ministry_id, person_id, note) values (v_church, v_min, v_p1, 'nota do lider');
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f1))));
  perform set_config('request.jwt.claim.sub', v_p1_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_p1_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_my_profile(v_church, v_min);
  if not exists (select 1 from jsonb_array_elements(r->'funcoes') x where x->>'id' = f1::text and (x->>'minha')::boolean) then raise exception 'T1 perfil sem a funcao'; end if;
  if not exists (select 1 from jsonb_array_elements(r->'funcoes') x where x->>'id' = f2::text and (x->>'travada')::boolean) then raise exception 'T1 funcao de lideranca destravada'; end if;
  -- T2 salva as proprias restricoes; pessoaId de outro e ignorado; a nota do lider fica
  perform app.v39_min_my_profile_save(v_church, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_p2, 'funcoes', jsonb_build_array(f1), 'principalId', f1, 'maxMes', 2,
     'dias', jsonb_build_array(0), 'periodos', jsonb_build_array('noite'), 'semanasSeguidas', false, 'nuncaCom', jsonb_build_array(v_p2)));
  reset role;
  if not exists (select 1 from app.ministry_schedule_rules where ministry_id = v_min and person_id = v_p1 and max_month = 2 and note = 'nota do lider' and v_p2 = any (never_with)) then raise exception 'T2 regra'; end if;
  if exists (select 1 from app.ministry_schedule_rules where ministry_id = v_min and person_id = v_p2) then raise exception 'T2 mexeu em outra pessoa'; end if;
  set local role authenticated;
  -- T3 nao se da funcao travada
  v_ok := false;
  begin perform app.v39_min_my_profile_save(v_church, jsonb_build_object('ministerioId', v_min, 'funcoes', jsonb_build_array(f1, f2)));
  exception when others then v_ok := sqlerrm = 'MIN_FUNCTION_LOCKED'; v_err := sqlerrm; end;
  if not v_ok then raise exception 'T3 ganhou funcao travada: %', v_err; end if;
  -- T4 retira a propria funcao
  perform app.v39_min_my_profile_save(v_church, jsonb_build_object('ministerioId', v_min, 'funcoes', '[]'::jsonb));
  if exists (select 1 from jsonb_array_elements(app.v39_min_my_profile(v_church, v_min)->'funcoes') x where (x->>'minha')::boolean and x->>'id' = f1::text) then raise exception 'T4 nao retirou'; end if;
  -- T5 minhas escalas traz a paleta
  if app.v39_min_my_schedule(v_church)::text not like '%"cores"%' then raise exception 'T5 sem paleta'; end if;
  -- T6 gerar continua exigindo a permissao de escala do ministerio (regra atual); fora da igreja, sempre recusa
  reset role;
  v_pode := private.v39_min_pode(v_church, v_min, 'ministries.schedules.manage');
  set local role authenticated;
  v_ok := false;
  begin perform app.v39_min_sched_generate(v_church, v_min, current_date, current_date + 100, 1); exception when others then v_ok := true; end;
  if v_ok = v_pode then raise exception 'T6 permissao: pode=% recusou=%', v_pode, v_ok; end if;
  v_ok := false;
  begin perform app.v39_min_sched_generate(gen_random_uuid(), v_min, current_date, current_date + 100, 1); exception when others then v_ok := true; end;
  if not v_ok then raise exception 'T6 outra igreja gerou'; end if;
  -- T7 lider gera so a quantidade pedida; chamada antiga segue valendo
  perform set_config('request.jwt.claim.sub', v_lid_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid_auth, 'role', 'authenticated')::text, true);
  if jsonb_array_length(app.v39_min_sched_generate(v_church, v_min, current_date, current_date + 100, 1)->'eventos') > 1 then raise exception 'T7 limite'; end if;
  perform app.v39_min_sched_generate(v_church, v_min, current_date, current_date + 30);
  reset role;
  raise exception 'TESTE MIN_PERFIL_1 CONCLUIDO (nada foi gravado): T1 a T7 ok; voluntario com permissao de escala=%', v_pode;
end $t$;
