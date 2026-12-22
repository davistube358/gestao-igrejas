-- ESC_AUTO_1 TESTE COM ROLLBACK: cole inteiro; termina em excecao e nada fica gravado.
-- ESC_AUTO_1: restricoes de escala por membro, quantidade necessaria por funcao/sala e gerador de escala (so proposta).
-- O gerador NAO escala ninguem nem envia aviso: a publicacao usa as RPCs que ja existem.
create table if not exists app.ministry_schedule_rules (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  person_id uuid not null references app.people(id),
  max_month integer check (max_month between 0 and 31),
  weekdays integer[] check (weekdays <@ array[0,1,2,3,4,5,6]),
  periods text[] check (periods <@ array['manha','tarde','noite']),
  consecutive_weeks boolean not null default true,
  never_with uuid[] not null default '{}',
  prefer_with uuid,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid,
  unique (ministry_id, person_id)
);
alter table app.ministry_schedule_rules enable row level security;
revoke all on app.ministry_schedule_rules from public, anon, authenticated;

alter table app.ministry_functions add column if not exists per_event integer not null default 0 check (per_event between 0 and 50);
alter table app.kids_rooms add column if not exists teachers_needed integer not null default 1 check (teachers_needed between 0 and 20);
alter table app.kids_rooms add column if not exists assistants_needed integer not null default 0 check (assistants_needed between 0 and 20);

create or replace function app.v39_min_sched_config(p_church_id uuid, p_ministry_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  perform private.v39_min_need(p_church_id, p_ministry_id, 'ministries.schedules.manage');
  return jsonb_build_object(
    'regras', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', r.person_id, 'maxMes', r.max_month, 'dias', r.weekdays, 'periodos', r.periods,
                 'semanasSeguidas', r.consecutive_weeks, 'nuncaCom', r.never_with, 'preferirCom', r.prefer_with, 'obs', r.note))
               from app.ministry_schedule_rules r where r.ministry_id = p_ministry_id and r.church_id = p_church_id), '[]'::jsonb),
    'funcoes', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'nome', f.name, 'porEvento', f.per_event, 'lideranca', f.is_leadership) order by f.name)
               from app.ministry_functions f where f.ministry_id = p_ministry_id and f.is_active), '[]'::jsonb),
    'salas', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'nome', k.name, 'professores', k.teachers_needed, 'auxiliares', k.assistants_needed) order by k.sort_order, k.name)
               from app.kids_rooms k where k.ministry_id = p_ministry_id and k.church_id = p_church_id and k.status = 'active'), '[]'::jsonb));
end $f$;

create or replace function app.v39_min_sched_rule_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_min uuid := nullif(p->>'ministerioId','')::uuid; v_pes uuid := nullif(p->>'pessoaId','')::uuid; v_nunca uuid[]; v_pref uuid := nullif(p->>'preferirCom','')::uuid;
begin
  perform private.v39_min_need(p_church_id, v_min, 'ministries.schedules.manage');
  if v_min is null or v_pes is null or not private.v39_min_esc_na_equipe(v_min, v_pes) then
    perform app.raise_domain_error('MIN_STAFF_NOT_MEMBER', 'A pessoa precisa estar na equipe ativa do ministerio'); end if;
  select coalesce(array_agg(distinct x::uuid), '{}') into v_nunca from jsonb_array_elements_text(coalesce(p->'nuncaCom','[]'::jsonb)) x where x::uuid <> v_pes;
  if v_pref = v_pes then v_pref := null; end if;
  if v_pref = any (v_nunca) then perform app.raise_domain_error('MIN_RULE_CONFLICT', 'A mesma pessoa nao pode estar em "junto com" e "nunca junto com"'); end if;
  insert into app.ministry_schedule_rules (church_id, ministry_id, person_id, max_month, weekdays, periods, consecutive_weeks, never_with, prefer_with, note, updated_by_user_account_id)
  values (p_church_id, v_min, v_pes, nullif(p->>'maxMes','')::int,
          case when jsonb_typeof(p->'dias') = 'array' then (select array_agg(x::int) from jsonb_array_elements_text(p->'dias') x) end,
          case when jsonb_typeof(p->'periodos') = 'array' then (select array_agg(x) from jsonb_array_elements_text(p->'periodos') x) end,
          coalesce((p->>'semanasSeguidas')::boolean, true), v_nunca, v_pref, nullif(btrim(p->>'obs'),''), app.current_user_account_id())
  on conflict (ministry_id, person_id) do update set max_month = excluded.max_month, weekdays = excluded.weekdays, periods = excluded.periods,
    consecutive_weeks = excluded.consecutive_weeks, never_with = excluded.never_with, prefer_with = excluded.prefer_with, note = excluded.note,
    updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_sched_rule_save', 'ministries', v_min, null, 'standard', null, jsonb_build_object('person_id', v_pes));
  return jsonb_build_object('ok', true);
end $f$;

create or replace function app.v39_min_sched_need_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_min uuid := nullif(p->>'ministerioId','')::uuid; it jsonb;
begin
  perform private.v39_min_need(p_church_id, v_min, 'ministries.schedules.manage');
  if v_min is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  for it in select * from jsonb_array_elements(coalesce(p->'funcoes','[]'::jsonb)) loop
    update app.ministry_functions set per_event = coalesce((it->>'porEvento')::int, 0), updated_at = now()
     where id = (it->>'id')::uuid and ministry_id = v_min;
  end loop;
  for it in select * from jsonb_array_elements(coalesce(p->'salas','[]'::jsonb)) loop
    update app.kids_rooms set teachers_needed = coalesce((it->>'professores')::int, 1), assistants_needed = coalesce((it->>'auxiliares')::int, 0), updated_at = now()
     where id = (it->>'id')::uuid and ministry_id = v_min and church_id = p_church_id;
  end loop;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_sched_need_save', 'ministries', v_min, null, 'standard', null, p);
  return jsonb_build_object('ok', true);
end $f$;

-- motivo pelo qual a pessoa NAO pode entrar no evento (null = pode). p_aloc = [{p,ev,d,m}] (escalados ja existentes + propostos)
create or replace function private.v39_sched_motivo(p_church uuid, p_min uuid, p_pes uuid, p_ev uuid, p_aloc jsonb)
returns text language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare e app.church_events; r app.ministry_schedule_rules; v_tz text := private.v39_min_tz(p_church); v_local timestamp; v_dia date; v_per text; v_n int; v_outro text;
begin
  select * into e from app.church_events where id = p_ev;
  v_local := e.starts_at at time zone v_tz; v_dia := v_local::date;
  v_per := case when extract(hour from v_local) < 12 then 'manha' when extract(hour from v_local) < 18 then 'tarde' else 'noite' end;
  if exists (select 1 from app.ministry_unavailable_days u where u.ministry_id = p_min and u.person_id = p_pes and u.status = 'active' and u.day = v_dia) then return 'marcou que não pode neste dia'; end if;
  if exists (select 1 from jsonb_to_recordset(p_aloc) a(p uuid, ev uuid, d date) where a.p = p_pes and a.ev = p_ev) then return 'já está neste culto'; end if;
  if exists (select 1 from jsonb_to_recordset(p_aloc) a(p uuid, ev uuid, d date) where a.p = p_pes and a.d = v_dia) then return 'já serve neste dia'; end if;
  if exists (select 1 from app.ministry_event_staff s join app.church_events o on o.id = s.event_id
              where s.person_id = p_pes and s.ministry_id <> p_min and s.status = 'active' and s.response_status <> 'declined' and o.status <> 'cancelled'
                and o.starts_at < coalesce(e.ends_at, e.starts_at + interval '2 hours') and coalesce(o.ends_at, o.starts_at + interval '2 hours') > e.starts_at)
     or exists (select 1 from app.kids_event_room_staff s join app.kids_event_rooms x on x.id = s.event_room_id join app.church_events o on o.id = x.event_id
              where s.person_id = p_pes and o.ministry_id <> p_min and s.status = 'active' and s.response_status <> 'declined' and o.status <> 'cancelled'
                and o.starts_at < coalesce(e.ends_at, e.starts_at + interval '2 hours') and coalesce(o.ends_at, o.starts_at + interval '2 hours') > e.starts_at)
     then return 'serve em outro ministério neste horário'; end if;
  select * into r from app.ministry_schedule_rules where ministry_id = p_min and person_id = p_pes;
  if r.id is not null then
    if r.weekdays is not null and not (extract(dow from v_local)::int = any (r.weekdays)) then return 'não serve neste dia da semana'; end if;
    if r.periods is not null and not (v_per = any (r.periods)) then return 'não serve neste horário'; end if;
    if r.max_month is not null then
      select count(distinct a.ev) into v_n from jsonb_to_recordset(p_aloc) a(p uuid, ev uuid, d date) where a.p = p_pes and date_trunc('month', a.d) = date_trunc('month', v_dia);
      if v_n >= r.max_month then return 'já no limite do mês'; end if;
    end if;
    if not r.consecutive_weeks and exists (select 1 from jsonb_to_recordset(p_aloc) a(p uuid, ev uuid, d date) where a.p = p_pes and abs(a.d - v_dia) <= 7) then return 'não serve em semanas seguidas'; end if;
  end if;
  select coalesce(nullif(btrim(pp.preferred_name),''), pp.full_name) into v_outro
    from jsonb_to_recordset(p_aloc) a(p uuid, ev uuid, d date) join app.people pp on pp.id = a.p
   where a.ev = p_ev and (a.p = any (coalesce(r.never_with, '{}'))
      or exists (select 1 from app.ministry_schedule_rules o where o.ministry_id = p_min and o.person_id = a.p and p_pes = any (o.never_with))) limit 1;
  if v_outro is not null then return 'nunca junto com ' || v_outro; end if;
  return null;
end $f$;

create or replace function app.v39_min_sched_generate(p_church_id uuid, p_ministry_id uuid, p_de date, p_ate date)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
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

  -- equipe que pode ser escalada: ativa e com acesso ao app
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

  -- ja escalados (contam no ano, no mes e nos conflitos); recusados nao contam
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
         -- quem recusou este culto nao volta a ser proposto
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

    -- para a troca manual: cada pessoa, o que pode fazer e por que nao pode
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
end $f$;

revoke all on function private.v39_sched_motivo(uuid, uuid, uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function app.v39_min_sched_config(uuid, uuid), app.v39_min_sched_rule_save(uuid, jsonb), app.v39_min_sched_need_save(uuid, jsonb), app.v39_min_sched_generate(uuid, uuid, date, date) from public, anon;
grant execute on function app.v39_min_sched_config(uuid, uuid), app.v39_min_sched_rule_save(uuid, jsonb), app.v39_min_sched_need_save(uuid, jsonb), app.v39_min_sched_generate(uuid, uuid, date, date) to authenticated;

do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; v_adm uuid; v_auth uuid; v_outro uuid; v_min uuid; v_fn uuid; p uuid[]; i int; r jsonb; v_n int; v_antes int; v_dom date := (date_trunc('week', current_date + 40)::date + 6); v_kids uuid; v_err text := ''; q jsonb;
begin
  select ua.id, ua.auth_user_id into v_adm, v_auth from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
   where ua.status = 'active' and ua.auth_user_id is not null
     and (select set_config('request.jwt.claims', json_build_object('sub', ua.auth_user_id, 'role','authenticated')::text, true) is not null)
     and (select set_config('request.jwt.claim.sub', ua.auth_user_id::text, true) is not null)
     and app.has_permission('ministries.manage', c) limit 1;
  if v_adm is null then raise exception 'sem administrador na Demo'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  select array_agg(x.person_id) into p from (select distinct ua.person_id from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
    where ua.status = 'active' and ua.person_id is not null limit 4) x;
  if array_length(p,1) < 4 then raise exception 'faltam 4 pessoas com acesso na Demo'; end if;

  insert into app.ministries (church_id, name, status, kind, created_by_user_account_id) values (c, 'TESTE ESC AUTO', 'active', 'general', v_adm) returning id into v_min;
  insert into app.ministry_functions (ministry_id, name, code, is_active, created_by_user_account_id) values (v_min, 'Recepção', 'teste_rec', true, v_adm) returning id into v_fn;
  for i in 1..4 loop
    with m as (insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, approved_at, approved_by_user_account_id, created_by_user_account_id)
      values (c, v_min, p[i], 'volunteer', 'active', now() - interval '1 year', v_adm, v_adm) returning id)
    insert into app.ministry_member_functions (membership_id, function_id, status, approved_at, approved_by_user_account_id) select id, v_fn, 'approved', now(), v_adm from m;
  end loop;
  for i in 0..3 loop
    insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, ministry_id, created_by_user_account_id)
    values (c, 'TESTE culto '||i, 'Voluntários', (v_dom + 7*i) + time '13:00', (v_dom + 7*i) + time '15:00', 'planned', v_min, v_adm);
  end loop;

  perform app.v39_min_sched_need_save(c, jsonb_build_object('ministerioId', v_min, 'funcoes', jsonb_build_array(jsonb_build_object('id', v_fn, 'porEvento', 2))));
  r := app.v39_min_sched_config(c, v_min);
  if (r->'funcoes'->0->>'porEvento')::int <> 2 then raise exception 'T1 quantidade nao gravou: %', r; end if;

  select count(*) into v_antes from app.ministry_event_staff;
  r := app.v39_min_sched_generate(c, v_min, v_dom, v_dom + 27);
  if jsonb_array_length(r->'eventos') <> 4 then raise exception 'T2 eventos: %', r; end if;
  select count(*) into v_n from jsonb_array_elements(r->'eventos') e, jsonb_array_elements(e->'vagas') v where v->>'pessoaId' is not null;
  if v_n <> 8 then raise exception 'T2 vagas preenchidas %: %', v_n, r->'eventos'->0; end if;
  select count(*) into v_n from jsonb_array_elements(r->'participacao') x where (x->>'propostas')::int <> 2;
  if v_n <> 0 then raise exception 'T3 distribuicao desigual: %', r->'participacao'; end if;
  select count(*) into v_n from (select e->>'eventoId', v->>'pessoaId' from jsonb_array_elements(r->'eventos') e, jsonb_array_elements(e->'vagas') v group by 1,2 having count(*) > 1) d;
  if v_n <> 0 then raise exception 'T3 pessoa repetida no culto'; end if;
  if (select count(*) from app.ministry_event_staff) <> v_antes then raise exception 'T4 gerador gravou escala'; end if;

  perform app.v39_min_sched_rule_save(c, jsonb_build_object('ministerioId', v_min, 'pessoaId', p[1], 'maxMes', 0));
  perform app.v39_min_sched_rule_save(c, jsonb_build_object('ministerioId', v_min, 'pessoaId', p[2], 'nuncaCom', jsonb_build_array(p[3]), 'semanasSeguidas', false));
  insert into app.ministry_unavailable_days (church_id, ministry_id, person_id, day, status, created_by_user_account_id) values (c, v_min, p[4], v_dom, 'active', v_adm);
  r := app.v39_min_sched_generate(c, v_min, v_dom, v_dom + 27);
  if exists (select 1 from jsonb_array_elements(r->'eventos') e, jsonb_array_elements(e->'vagas') v where v->>'pessoaId' = p[1]::text) then raise exception 'T5 limite 0 ignorado'; end if;
  if exists (select 1 from jsonb_array_elements(r->'eventos') e where e->'vagas' @> jsonb_build_array(jsonb_build_object('pessoaId', p[2])) and e->'vagas' @> jsonb_build_array(jsonb_build_object('pessoaId', p[3]))) then raise exception 'T6 nunca junto ignorado'; end if;
  if exists (select 1 from jsonb_array_elements(r->'eventos'->0->'vagas') v where v->>'pessoaId' = p[4]::text) then raise exception 'T7 indisponivel escalado'; end if;
  select count(*) into v_n from jsonb_array_elements(r->'eventos') with ordinality e(e, n), jsonb_array_elements(e.e->'vagas') v where v->>'pessoaId' = p[2]::text;
  if v_n > 2 then raise exception 'T8 semanas seguidas: %', v_n; end if;
  q := r->'eventos'->0->'pessoas';
  if not exists (select 1 from jsonb_array_elements(q) x where x->>'pessoaId' = p[1]::text and x->>'motivo' = 'já no limite do mês') then raise exception 'T9 motivo: %', q; end if;

  -- sem permissao: usuario sem acesso algum
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  begin perform app.v39_min_sched_generate(c, v_min, v_dom, v_dom + 27); v_err := 'passou'; exception when others then v_err := sqlerrm; end;
  if v_err = 'passou' then raise exception 'T10 sem permissao conseguiu gerar'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);

  select id into v_kids from app.ministries where church_id = c and kind = 'kids' and status = 'active' limit 1;
  if v_kids is not null then
    r := app.v39_min_sched_generate(c, v_kids, current_date, current_date + 60);
  end if;
  raise exception 'TESTE ESC_AUTO_1 CONCLUIDO (nada foi gravado): T1-T10 ok; kids=% eventos=%', (v_kids is not null), coalesce(jsonb_array_length(r->'eventos'), 0);
end $t$;
