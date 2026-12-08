-- =====================================================================
-- CAL_1B · TESTE COM ROLLBACK
-- GERADO por sql/gerar_cal1b.py a partir do CAL_1B_aplicar.sql, do CAL_1B_reverter.sql e do CAL_1B_casos.sql.tpl. Não editar à mão.
-- Usa a Igreja Demonstração 2Gather (usuários reais da demo). NÃO GRAVA NADA: o raise final desfaz tudo.
-- Última execução: 07/12/2026 pelo conector, T0 a T13 ok (terminou em TESTE CAL_1B CONCLUIDO).
-- Usuários: master; pastor (demo.ricardo); líder da Música (demo.rafael, nível discípulo); líder do Kids (demo.daniela);
--           discípula (demo.camila); líder de GC (demo.marcos).
-- Casos: T0 permissões padrão · T1 Locais · T2 culto com local · T3 choque e encostar · T4 eventos do mesmo culto não se chocam
--        T5 igreja toda = pendente; choque com o culto · T6 título escondido de quem não vê · T7 quem vê no calendário
--        T8 aprovar, recusar com motivo, voltar para pendente · T9 sala do Kids reserva o local · T10 inativar local
--        T11 sem término = até o fim do dia · T12 mover e cancelar o culto · T13 reverter (corpos voltam ao md5 original)
-- =====================================================================
do $t$
declare
  v_ch      uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master  uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_pastor  uuid := '2ec3e943-d1b3-4c36-8da9-fdfd8a3507e9';
  v_rafael  uuid := '1c3ac94c-0c8d-4aa7-94cc-646702fab7b9';
  v_daniela uuid := '25d6a1a8-5859-46eb-9ed9-ed772dd28b3e';
  v_camila  uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';
  v_marcos  uuid := '7874f74a-4f32-4068-bce0-885c2020ee20';
  v_min_mus  uuid := '8fdaf904-da80-42a4-851c-4f0d6407e182';
  v_min_kids uuid := '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  v_d date := (now() at time zone 'America/Sao_Paulo')::date + 10;
  v_templo uuid; v_sala2 uuid; v_salak uuid; v_cant uuid; v_culto uuid; v_mus uuid; v_kidsev uuid; v_conf uuid;
  v_ens uuid; v_int uuid; v_plan uuid; v_kroom uuid; v_pais uuid;
  r jsonb; v_res text := ''; v_md5 text; v_md5b text;
begin
  select string_agg(md5(prosrc), ',' order by oid) into v_md5 from pg_proc
   where oid in ('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure, 'app.v39_min_event_save(uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);

  execute $h$ create or replace function pg_temp.q(p_auth uuid, p_sql text, p_papel boolean default true) returns jsonb language plpgsql as $x$
  declare r jsonb; v_det text; begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true);
    if p_papel then set local role authenticated; end if;
    execute p_sql into r;
    reset role; return coalesce(r, 'null'::jsonb);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; reset role;
    return jsonb_build_object('erro', sqlerrm || coalesce(' ' || nullif(v_det, ''), ''));
  end $x$ $h$;
  execute $h$ create or replace function pg_temp.ok(p_cond boolean, p_msg text) returns void language plpgsql as $x$ begin
    if not coalesce(p_cond, false) then raise exception 'FALHOU: %', p_msg; end if; end $x$ $h$;

  -- APLICAR (corpo idêntico ao arquivo)
  execute $APLICAR$do $cal1b$
declare
  d text; a text[]; b text[]; i int; k int; v_lv text[];
begin
  if to_regclass('app.church_locations') is not null then raise exception 'CAL_1B ja foi aplicado (app.church_locations existe)'; end if;

  -- 1. Locais -------------------------------------------------------------------------------------------
  create table app.church_locations (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id) on update restrict on delete restrict,
    name text not null,
    capacity integer,
    notes text,
    status text not null default 'active',
    inactivated_at timestamptz,
    inactivation_reason text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    created_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
    updated_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
    constraint church_locations_name_chk check (length(btrim(name)) between 1 and 80),
    constraint church_locations_capacity_chk check (capacity is null or capacity > 0),
    constraint church_locations_notes_chk check (notes is null or length(notes) <= 500),
    constraint church_locations_status_chk check (status in ('active', 'inactive')),
    constraint church_locations_inactive_reason check (status = 'active' or (inactivated_at is not null and inactivation_reason is not null))
  );
  create unique index church_locations_nome_ativo on app.church_locations (church_id, lower(btrim(name))) where status = 'active';
  alter table app.church_locations enable row level security;   -- sem policy: leitura e escrita só pelas funções
  revoke all on app.church_locations from public, anon, authenticated;
  create trigger church_locations_set_updated_at before update on app.church_locations for each row execute function app.set_updated_at();

  -- 2. Eventos: local, quem vê e aprovação ---------------------------------------------------------------
  alter table app.church_events
    add column location_id uuid references app.church_locations(id) on update restrict on delete restrict,
    add column visibility text not null default 'ministry',
    add column approval_status text,
    add column approval_decided_at timestamptz,
    add column approval_decided_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
    add column approval_reason text;
  alter table app.church_events
    add constraint church_events_visibility_chk check (visibility in ('ministry', 'leadership', 'church')),
    add constraint church_events_approval_chk check (approval_status is null or approval_status in ('pending', 'approved', 'rejected')),
    add constraint church_events_approval_ministry check (approval_status is null or (ministry_id is not null and visibility = 'church')),
    add constraint church_events_rejection_reason check (approval_status is distinct from 'rejected' or approval_reason is not null);
  create index church_events_location_idx on app.church_events (location_id, starts_at) where location_id is not null;
  create index church_events_approval_idx on app.church_events (church_id, starts_at) where approval_status = 'pending';
  comment on column app.church_events.visibility is 'CAL_1B: quem vê o evento de ministério (ministry = equipe; leadership = liderança; church = igreja toda, com aprovação). Não vale para culto/evento da igreja.';

  -- 3. Sala do Kids ligada a um local --------------------------------------------------------------------
  alter table app.kids_rooms add column location_id uuid references app.church_locations(id) on update restrict on delete restrict;

  -- 4. Funções internas ----------------------------------------------------------------------------------
  execute $f$
create function private.v39_cal_tz(p_church_id uuid) returns text
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
  select coalesce(nullif((select timezone from app.churches where id = p_church_id), ''), 'America/Sao_Paulo')
$b$ $f$;

  execute $f$
create function private.v39_cal_fim(p_ini timestamptz, p_fim timestamptz, p_tz text) returns timestamptz
language sql stable set search_path to 'pg_catalog' as $b$
  -- CAL_1B: sem término, a reserva vai até o fim do dia (no fuso da igreja); término igual ao início vale 1 minuto
  select greatest(coalesce(p_fim, (((p_ini at time zone p_tz)::date + 1)::timestamp at time zone p_tz)), p_ini + interval '1 minute')
$b$ $f$;

  execute $f$
create function private.v39_cal_reservas(p_church_id uuid, p_local uuid, p_ini timestamptz, p_fim timestamptz, p_raiz uuid)
returns table (origem text, event_id uuid, nome text, ministry_id uuid, inicio timestamptz, fim timestamptz, sala text)
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
  -- CAL_1B: o que já ocupa o local no período (encostar não conta). p_raiz = culto do evento que está sendo salvo:
  -- o culto e os eventos de ministério que o acompanham não se chocam entre si.
  with z as (select private.v39_cal_tz(p_church_id) tz)
  select 'evento'::text, e.id, e.name, e.ministry_id, e.starts_at, private.v39_cal_fim(e.starts_at, e.ends_at, z.tz), null::text
    from app.church_events e, z
   where e.church_id = p_church_id and e.location_id = p_local and e.status <> 'cancelled' and e.approval_status is distinct from 'rejected'
     and coalesce(e.parent_event_id, e.id) is distinct from p_raiz
     and e.starts_at < p_fim and private.v39_cal_fim(e.starts_at, e.ends_at, z.tz) > p_ini
  union all
  select 'kids'::text, e.id, e.name, e.ministry_id, e.starts_at, private.v39_cal_fim(e.starts_at, e.ends_at, z.tz), ker.name
    from app.kids_event_rooms ker
    join app.kids_rooms kr on kr.id = ker.room_id
    join app.church_events e on e.id = ker.event_id, z
   where kr.church_id = p_church_id and kr.location_id = p_local and ker.status = 'open' and e.status <> 'cancelled'
     and coalesce(e.parent_event_id, e.id) is distinct from p_raiz
     and e.starts_at < p_fim and private.v39_cal_fim(e.starts_at, e.ends_at, z.tz) > p_ini
$b$ $f$;

  execute $f$
create function private.v39_cal_lideranca(p_church_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
  -- CAL_1B: "Liderança da igreja" = função worship.events.leadership_view (Módulos e níveis), quem aprova, ou líder de ministério ativo
  select coalesce(app.v39_has_church_access(p_church_id), false)
     and (private.v39_pode(p_church_id, 'worship.events.leadership_view')
          or private.v39_pode(p_church_id, 'worship.events.approve')
          or exists (select 1 from app.ministries m where m.church_id = p_church_id and m.status = 'active'
                       and private.v39_min_role(p_church_id, m.id) in ('leader', 'admin')))
$b$ $f$;

  execute $f$
create function private.v39_cal_pode_ver(p_church_id uuid, p_event_id uuid) returns boolean
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare e app.church_events;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;
  select * into e from app.church_events where id = p_event_id and church_id = p_church_id;
  if e.id is null then return false; end if;
  if e.ministry_id is null then return true; end if;   -- culto/evento da igreja
  if private.v39_min_pode(p_church_id, e.ministry_id, 'ministries.view') then return true; end if;   -- equipe, pastor e master
  if e.visibility = 'church' and e.approval_status = 'approved' then return true; end if;
  if e.visibility = 'church' and e.approval_status = 'pending' and private.v39_pode(p_church_id, 'worship.events.approve') then return true; end if;
  if e.visibility = 'leadership' and private.v39_cal_lideranca(p_church_id) then return true; end if;
  return false;
end $b$ $f$;

  execute $f$
create function private.v39_cal_msg_choque(p_church_id uuid, p_local text, p_event_id uuid, p_origem text, p_sala text, p_ini timestamptz, p_fim timestamptz)
returns text language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_tz text := private.v39_cal_tz(p_church_id); e app.church_events; v_cal text; v_tit text;
begin
  select * into e from app.church_events where id = p_event_id;
  v_cal := case when e.ministry_id is null then 'Igreja' else coalesce((select name from app.ministries where id = e.ministry_id), 'Ministério') end;
  v_tit := case when private.v39_cal_pode_ver(p_church_id, p_event_id) then e.name else 'um evento reservado' end;
  return 'O local "' || coalesce(p_local, 'escolhido') || '" já está reservado em ' || to_char(p_ini at time zone v_tz, 'DD/MM') ||
         ' das ' || to_char(p_ini at time zone v_tz, 'HH24:MI') || ' às ' || to_char(p_fim at time zone v_tz, 'HH24:MI') ||
         ' (' || v_cal || case when p_origem = 'kids' then ' · sala ' || coalesce(p_sala, 'do Kids') else '' end || ': ' || v_tit ||
         '). Escolha outro horário ou outro local.';
end $b$ $f$;

  -- 5. Guarda dos eventos: local válido, aprovação e choque de local ------------------------------------
  execute $f$
create function private.v39_cal_evento_guard() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare
  v_me uuid := app.current_user_account_id(); v_decidindo boolean := coalesce(current_setting('app.v39_cal_decidindo', true), '') = '1';
  v_tz text; v_ini timestamptz; v_fim timestamptz; r record; v_lnome text;
begin
  -- local: da mesma igreja e ativo quando escolhido agora
  if new.location_id is not null and (tg_op = 'INSERT' or new.location_id is distinct from old.location_id) then
    if not exists (select 1 from app.church_locations l where l.id = new.location_id and l.church_id = new.church_id and l.status = 'active') then
      perform app.raise_domain_error('LOCATION_INVALID', 'Local nao encontrado ou inativo');
    end if;
  end if;
  -- aprovação: só a app.v39_cal_decidir grava a decisão; os outros salvares não mexem nesses campos
  if not v_decidindo then
    if tg_op = 'INSERT' then
      new.approval_status := null; new.approval_decided_at := null; new.approval_decided_by_user_account_id := null; new.approval_reason := null;
    else
      new.approval_status := old.approval_status; new.approval_decided_at := old.approval_decided_at;
      new.approval_decided_by_user_account_id := old.approval_decided_by_user_account_id; new.approval_reason := old.approval_reason;
    end if;
  end if;
  if new.ministry_id is null or new.visibility <> 'church' then
    new.approval_status := null; new.approval_decided_at := null; new.approval_decided_by_user_account_id := null; new.approval_reason := null;
  elsif not v_decidindo and (tg_op = 'INSERT' or old.visibility <> 'church' or old.approval_status is null
        or (old.approval_status <> 'pending' and (new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at
                                                   or new.location_id is distinct from old.location_id))) then
    if v_me is not null and private.v39_pode(new.church_id, 'worship.events.approve') then
      new.approval_status := 'approved'; new.approval_decided_at := now(); new.approval_decided_by_user_account_id := v_me; new.approval_reason := null;
    else
      new.approval_status := 'pending'; new.approval_decided_at := null; new.approval_decided_by_user_account_id := null; new.approval_reason := null;
    end if;
  end if;
  -- choque de local (cancelado e recusado não reservam)
  if new.location_id is null or new.status = 'cancelled' or new.approval_status = 'rejected' then return new; end if;
  if tg_op = 'UPDATE' and new.location_id is not distinct from old.location_id and new.starts_at = old.starts_at
     and new.ends_at is not distinct from old.ends_at and old.status <> 'cancelled' and old.approval_status is distinct from 'rejected' then
    return new;
  end if;
  v_tz := private.v39_cal_tz(new.church_id);
  v_ini := new.starts_at; v_fim := private.v39_cal_fim(new.starts_at, new.ends_at, v_tz);
  perform pg_advisory_xact_lock(hashtextextended('v39_cal_local:' || new.location_id::text, 0));
  select * into r from private.v39_cal_reservas(new.church_id, new.location_id, v_ini, v_fim, coalesce(new.parent_event_id, new.id)) x
   where x.event_id is distinct from new.id order by x.inicio limit 1;
  if found then
    select name into v_lnome from app.church_locations where id = new.location_id;
    perform app.raise_domain_error('LOCATION_CONFLICT', private.v39_cal_msg_choque(new.church_id, v_lnome, r.event_id, r.origem, r.sala, r.inicio, r.fim));
  end if;
  return new;
end $b$ $f$;
  -- nome com "z": roda depois dos outros BEFORE (inclusive a trava de 24h, que pode mexer no status)
  create trigger trg_v39_zcal_guard before insert or update on app.church_events for each row execute function private.v39_cal_evento_guard();

  -- 6. Funções para o app --------------------------------------------------------------------------------
  execute $f$
create function app.v39_locais(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_gere boolean;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  v_gere := private.v39_pode(p_church_id, 'worship.locations.manage');
  return jsonb_build_object('podeGerir', v_gere, 'locais', coalesce((
    select jsonb_agg(jsonb_build_object('id', l.id, 'nome', l.name, 'capacidade', l.capacity, 'obs', l.notes, 'status', l.status,
             'motivo', case when v_gere then l.inactivation_reason end,
             'reservasFuturas', (select count(*) from app.church_events e where e.location_id = l.id and e.status <> 'cancelled'
                                  and e.approval_status is distinct from 'rejected' and coalesce(e.ends_at, e.starts_at) >= now()),
             'salasKids', (select count(*) from app.kids_rooms kr where kr.location_id = l.id and kr.status = 'active'))
           order by l.status, lower(l.name))
      from app.church_locations l where l.church_id = p_church_id and (l.status = 'active' or v_gere)), '[]'::jsonb));
end $b$ $f$;

  execute $f$
create function app.v39_local_salvar(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare
  v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid; v_nome text := nullif(btrim(p->>'nome'), '');
  v_cap integer := nullif(btrim(coalesce(p->>'capacidade', '')), '')::integer; v_obs text := nullif(btrim(coalesce(p->>'obs', '')), ''); l app.church_locations;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if not private.v39_pode(p_church_id, 'worship.locations.manage') then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para cadastrar locais'); end if;
  if v_nome is null then perform app.raise_domain_error('LOCATION_NAME_REQUIRED', 'Informe o nome do local'); end if;
  if length(v_nome) > 80 then perform app.raise_domain_error('LOCATION_NAME_TOO_LONG', 'Nome do local com ate 80 caracteres'); end if;
  if v_cap is not null and v_cap <= 0 then perform app.raise_domain_error('LOCATION_CAPACITY_INVALID', 'Capacidade deve ser maior que zero'); end if;
  if v_obs is not null and length(v_obs) > 500 then perform app.raise_domain_error('LOCATION_NOTES_TOO_LONG', 'Observacao com ate 500 caracteres'); end if;
  if v_id is not null then
    select * into l from app.church_locations where id = v_id and church_id = p_church_id for update;
    if l.id is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
  end if;
  if exists (select 1 from app.church_locations x where x.church_id = p_church_id and x.status = 'active' and lower(btrim(x.name)) = lower(v_nome) and x.id is distinct from v_id)
     and (v_id is null or l.status = 'active') then
    perform app.raise_domain_error('LOCATION_DUPLICATE', 'Ja existe local ativo com este nome');
  end if;
  if v_id is null then
    insert into app.church_locations (church_id, name, capacity, notes, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, v_nome, v_cap, v_obs, v_me, v_me) returning * into l;
  else
    update app.church_locations set name = v_nome, capacity = v_cap, notes = v_obs, updated_by_user_account_id = v_me where id = v_id returning * into l;
  end if;
  perform private.v39_audit_log(p_church_id, 'data_change', case when v_id is null then 'location_created' else 'location_updated' end, 'app', 'church_locations', l.id::text,
                                null, 'standard', 'success', null, jsonb_build_object('name', l.name, 'capacity', l.capacity));
  return jsonb_build_object('ok', true, 'id', l.id);
end $b$ $f$;

  execute $f$
create function app.v39_local_situacao(p_church_id uuid, p_id uuid, p_status text, p_motivo text default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_me uuid := app.current_user_account_id(); l app.church_locations; v_n int; v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if not private.v39_pode(p_church_id, 'worship.locations.manage') then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para cadastrar locais'); end if;
  if p_status not in ('active', 'inactive') then perform app.raise_domain_error('LOCATION_STATUS_INVALID', 'Situacao invalida'); end if;
  select * into l from app.church_locations where id = p_id and church_id = p_church_id for update;
  if l.id is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
  if p_status = l.status then return jsonb_build_object('ok', true, 'id', l.id, 'status', l.status); end if;
  if p_status = 'inactive' then
    if v_motivo is null or length(v_motivo) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo com pelo menos 3 caracteres'); end if;
    select count(*) into v_n from app.church_events e where e.location_id = l.id and e.status <> 'cancelled'
       and e.approval_status is distinct from 'rejected' and coalesce(e.ends_at, e.starts_at) >= now();
    if v_n > 0 then perform app.raise_domain_error('LOCATION_HAS_RESERVATIONS', 'O local tem ' || v_n || ' reserva(s) futura(s): troque o local desses eventos antes de inativar'); end if;
    select count(*) into v_n from app.kids_rooms kr where kr.location_id = l.id and kr.status = 'active';
    if v_n > 0 then perform app.raise_domain_error('LOCATION_IN_KIDS_ROOMS', 'O local esta ligado a ' || v_n || ' sala(s) do Kids: troque o local da sala antes de inativar'); end if;
    update app.church_locations set status = 'inactive', inactivated_at = now(), inactivation_reason = left(v_motivo, 500), updated_by_user_account_id = v_me where id = l.id;
  else
    if exists (select 1 from app.church_locations x where x.church_id = p_church_id and x.status = 'active' and lower(btrim(x.name)) = lower(btrim(l.name)) and x.id <> l.id) then
      perform app.raise_domain_error('LOCATION_DUPLICATE', 'Ja existe local ativo com este nome');
    end if;
    update app.church_locations set status = 'active', inactivated_at = null, inactivation_reason = null, updated_by_user_account_id = v_me where id = l.id;
  end if;
  perform private.v39_audit_log(p_church_id, 'status_change', case when p_status = 'inactive' then 'location_inactivated' else 'location_reactivated' end,
                                'app', 'church_locations', l.id::text, null, 'standard', 'success', v_motivo, jsonb_build_object('previous_status', l.status, 'status', p_status));
  return jsonb_build_object('ok', true, 'id', l.id, 'status', p_status);
end $b$ $f$;

  execute $f$
create function app.v39_local_livre(p_church_id uuid, p_local_id uuid, p_data date, p_ini text default null, p_fim text default null,
                                    p_evento_id uuid default null, p_culto_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_tz text := private.v39_cal_tz(p_church_id); v_i timestamptz; v_f timestamptz; v_raiz uuid; l app.church_locations;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  select * into l from app.church_locations where id = p_local_id and church_id = p_church_id;
  if l.id is null then perform app.raise_domain_error('LOCATION_NOT_FOUND', 'Local nao encontrado'); end if;
  if p_data is null then perform app.raise_domain_error('EVENT_START_REQUIRED', 'Informe a data'); end if;
  v_i := (p_data + coalesce(nullif(btrim(coalesce(p_ini, '')), '')::time, time '00:00')) at time zone v_tz;
  v_f := case when nullif(btrim(coalesce(p_fim, '')), '') is not null then (p_data + p_fim::time) at time zone v_tz end;
  if v_f is not null and v_f < v_i then perform app.raise_domain_error('EVENT_DATES_INVALID', 'Fim antes do inicio'); end if;
  v_f := private.v39_cal_fim(v_i, v_f, v_tz);
  v_raiz := coalesce(p_culto_id, (select coalesce(e.parent_event_id, e.id) from app.church_events e where e.id = p_evento_id and e.church_id = p_church_id), gen_random_uuid());
  return jsonb_build_object('local', l.name, 'ativo', l.status = 'active', 'conflitos', coalesce((
    select jsonb_agg(jsonb_build_object('origem', x.origem, 'sala', x.sala, 'inicio', x.inicio, 'fim', x.fim,
             'calendario', case when x.ministry_id is null then 'Igreja' else (select name from app.ministries where id = x.ministry_id) end,
             'titulo', case when private.v39_cal_pode_ver(p_church_id, x.event_id) then x.nome else 'um evento reservado' end) order by x.inicio)
      from private.v39_cal_reservas(p_church_id, p_local_id, v_i, v_f, v_raiz) x where x.event_id is distinct from p_evento_id), '[]'::jsonb))
    || jsonb_build_object('livre', not exists (select 1 from private.v39_cal_reservas(p_church_id, p_local_id, v_i, v_f, v_raiz) x where x.event_id is distinct from p_evento_id));
end $b$ $f$;

  execute $f$
create function app.v39_kids_sala_local(p_church_id uuid, p_sala_id uuid, p_local_id uuid) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_me uuid := app.current_user_account_id(); r app.kids_rooms;
begin
  select * into r from app.kids_rooms where id = p_sala_id and church_id = p_church_id;
  if r.id is null then perform app.raise_domain_error('KIDS_ROOM_NOT_FOUND', 'Sala nao encontrada'); end if;
  perform private.v39_kids_need(p_church_id, r.ministry_id, 'ministries.schedules.manage');   -- mesma regra do salvar sala (app.v39_kids_room_save)
  if p_local_id is not null and not exists (select 1 from app.church_locations l where l.id = p_local_id and l.church_id = p_church_id and l.status = 'active') then
    perform app.raise_domain_error('LOCATION_INVALID', 'Local nao encontrado ou inativo');
  end if;
  update app.kids_rooms set location_id = p_local_id, updated_by_user_account_id = v_me where id = r.id;
  perform private.v39_audit_log(p_church_id, 'data_change', 'kids_room_location_set', 'app', 'kids_rooms', r.id::text, null, 'standard', 'success', null,
                                jsonb_build_object('previous_location_id', r.location_id, 'location_id', p_local_id));
  return jsonb_build_object('ok', true, 'id', r.id, 'localId', p_local_id);
end $b$ $f$;

  execute $f$
create function app.v39_cal_aprovacoes(p_church_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_tz text := private.v39_cal_tz(p_church_id);
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not private.v39_pode(p_church_id, 'worship.events.approve') then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para aprovar eventos'); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'nome', e.name, 'ministerioId', e.ministry_id, 'ministerio', m.name,
             'inicio', e.starts_at, 'fim', e.ends_at, 'data', (e.starts_at at time zone v_tz)::date, 'localId', e.location_id, 'localNome', l.name,
             'local', e.location_text, 'obs', e.notes, 'pedidoPor', p.full_name, 'pedidoEm', e.updated_at) order by e.starts_at)
      from app.church_events e join app.ministries m on m.id = e.ministry_id
      left join app.church_locations l on l.id = e.location_id
      left join app.user_accounts ua on ua.id = e.updated_by_user_account_id left join app.people p on p.id = ua.person_id
     where e.church_id = p_church_id and e.approval_status = 'pending' and e.status <> 'cancelled' and coalesce(e.ends_at, e.starts_at) >= now() - interval '1 day'), '[]'::jsonb);
end $b$ $f$;

  execute $f$
create function app.v39_cal_decidir(p_church_id uuid, p_evento_id uuid, p_decisao text, p_motivo text default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_me uuid := app.current_user_account_id(); e app.church_events; v_motivo text := nullif(btrim(coalesce(p_motivo, '')), ''); v_st text;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if not private.v39_pode(p_church_id, 'worship.events.approve') then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para aprovar eventos'); end if;
  if p_decisao not in ('aprovar', 'recusar') then perform app.raise_domain_error('DECISION_INVALID', 'Decisao invalida'); end if;
  if p_decisao = 'recusar' and (v_motivo is null or length(v_motivo) < 3) then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo da recusa com pelo menos 3 caracteres'); end if;
  select * into e from app.church_events where id = p_evento_id and church_id = p_church_id for update;
  if e.id is null then perform app.raise_domain_error('EVENT_NOT_FOUND', 'Evento nao encontrado'); end if;
  if e.approval_status is distinct from 'pending' or e.status = 'cancelled' then perform app.raise_domain_error('EVENT_NOT_PENDING', 'Este evento nao esta aguardando aprovacao'); end if;
  v_st := case when p_decisao = 'aprovar' then 'approved' else 'rejected' end;
  perform set_config('app.v39_cal_decidindo', '1', true);
  update app.church_events set approval_status = v_st, approval_decided_at = now(), approval_decided_by_user_account_id = v_me,
         approval_reason = case when v_st = 'rejected' then left(v_motivo, 500) else v_motivo end
   where id = e.id;
  perform set_config('app.v39_cal_decidindo', '', true);
  perform private.v39_audit_log(p_church_id, 'status_change', case when v_st = 'approved' then 'event_approved' else 'event_rejected' end, 'app', 'church_events', e.id::text,
                                null, 'standard', 'success', v_motivo, jsonb_build_object('ministry_id', e.ministry_id, 'previous_status', e.approval_status, 'status', v_st));
  return jsonb_build_object('ok', true, 'id', e.id, 'aprovacao', v_st);
end $b$ $f$;

  execute $f$
create function app.v39_cal_eventos_ministerios(p_church_id uuid, p_de date default null, p_ate date default null) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $b$
declare v_tz text := private.v39_cal_tz(p_church_id); v_de date; v_ate date;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  v_de := coalesce(p_de, (now() at time zone v_tz)::date - 31); v_ate := coalesce(p_ate, v_de + 92);
  if v_ate < v_de or v_ate - v_de > 200 then perform app.raise_domain_error('RANGE_INVALID', 'Periodo de ate 200 dias'); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'ministerioId', e.ministry_id, 'ministerio', m.name, 'nome', e.name, 'tipo', e.event_type,
             'inicio', e.starts_at, 'fim', e.ends_at, 'data', (e.starts_at at time zone v_tz)::date, 'local', e.location_text,
             'localId', e.location_id, 'localNome', l.name, 'status', e.status, 'visibilidade', e.visibility, 'aprovacao', e.approval_status,
             'cultoId', e.parent_event_id, 'daEquipe', private.v39_min_pode(p_church_id, e.ministry_id, 'ministries.view')) order by e.starts_at)
      from app.church_events e join app.ministries m on m.id = e.ministry_id left join app.church_locations l on l.id = e.location_id
     where e.church_id = p_church_id and e.ministry_id is not null
       and (e.starts_at at time zone v_tz)::date between v_de and v_ate
       and private.v39_cal_pode_ver(p_church_id, e.id)), '[]'::jsonb);
end $b$ $f$;

  revoke all on function private.v39_cal_tz(uuid), private.v39_cal_fim(timestamptz, timestamptz, text),
                         private.v39_cal_reservas(uuid, uuid, timestamptz, timestamptz, uuid), private.v39_cal_lideranca(uuid),
                         private.v39_cal_pode_ver(uuid, uuid), private.v39_cal_msg_choque(uuid, text, uuid, text, text, timestamptz, timestamptz),
                         private.v39_cal_evento_guard() from public, anon, authenticated;
  revoke all on function app.v39_locais(uuid), app.v39_local_salvar(uuid, jsonb), app.v39_local_situacao(uuid, uuid, text, text),
                         app.v39_local_livre(uuid, uuid, date, text, text, uuid, uuid), app.v39_kids_sala_local(uuid, uuid, uuid),
                         app.v39_cal_aprovacoes(uuid), app.v39_cal_decidir(uuid, uuid, text, text), app.v39_cal_eventos_ministerios(uuid, date, date) from public, anon;
  grant execute on function app.v39_locais(uuid), app.v39_local_salvar(uuid, jsonb), app.v39_local_situacao(uuid, uuid, text, text),
                            app.v39_local_livre(uuid, uuid, date, text, text, uuid, uuid), app.v39_kids_sala_local(uuid, uuid, uuid),
                            app.v39_cal_aprovacoes(uuid), app.v39_cal_decidir(uuid, uuid, text, text), app.v39_cal_eventos_ministerios(uuid, date, date) to authenticated;

  -- 7. Trechos nas funções existentes (cada âncora tem de aparecer uma vez só) -----------------------
  -- 7a. app.v39_save_church_event: location_id / localId (sem a chave no payload, o local de hoje fica)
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
  for i in 1 .. array_length(a, 1) loop
    k := (length(d) - length(replace(d, a[i], ''))) / length(a[i]);
    if k <> 1 then raise exception 'CAL_1B: ancora % de v39_save_church_event encontrada % vez(es)', i, k; end if;
    d := replace(d, a[i], b[i]);
  end loop;
  execute d;

  -- 7b. app.v39_min_event_save: localId e visibilidade (o evento que acompanha um culto só troca o local)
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
  for i in 1 .. array_length(a, 1) loop
    k := (length(d) - length(replace(d, a[i], ''))) / length(a[i]);
    if k <> 1 then raise exception 'CAL_1B: ancora % de v39_min_event_save encontrada % vez(es)', i, k; end if;
    d := replace(d, a[i], b[i]);
  end loop;
  execute d;

  -- 7c. app.v39_min_events: devolve o local do cadastro, quem vê e a aprovação
  d := pg_get_functiondef('app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  a := array[$q$'local', e.location_text, 'obs', e.notes,$q$];
  b := array[$q$'local', e.location_text, 'localId', e.location_id, 'localNome', (select l.name from app.church_locations l where l.id = e.location_id),
             'visibilidade', e.visibility, 'aprovacao', e.approval_status, 'motivoAprovacao', e.approval_reason, 'obs', e.notes,$q$];
  for i in 1 .. array_length(a, 1) loop
    k := (length(d) - length(replace(d, a[i], ''))) / length(a[i]);
    if k <> 1 then raise exception 'CAL_1B: ancora % de v39_min_events encontrada % vez(es)', i, k; end if;
    d := replace(d, a[i], b[i]);
  end loop;
  execute d;

  -- 8. Permissões em Módulos e níveis (Cultos e eventos) -------------------------------------------------
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity, is_active, leader_can_delegate) values
    ('worship.events.approve', 'Aprovar eventos para a igreja toda', 'Aprova ou recusa o evento de ministério marcado para a igreja toda', 'worship', 'approve', 'standard', true, false),
    ('worship.locations.manage', 'Cadastrar locais', 'Cadastra, edita, inativa e reativa os locais da igreja (salas e espaços dos eventos)', 'worship', 'manage', 'standard', true, false),
    ('worship.events.leadership_view', 'Ver eventos da liderança', 'Vê no calendário os eventos de ministério marcados para a liderança da igreja', 'worship', 'view', 'standard', true, false);
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select 'cultos', p.id, null, 150 + 10 * row_number() over (order by p.code), false
    from app.permissions p where p.code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view');
  select array_agg(distinct level_code) into v_lv from app.level_permission_defaults where church_id is null;
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, p.id,
         case p.code when 'worship.events.leadership_view' then l.code in ('pastor', 'secretary', 'supervisor', 'leader')
                     else l.code in ('pastor', 'secretary') end,
         'CAL_1B: decisão do Diogo (07/12/2026): aprovar e cadastrar locais = Secretaria, pastor e master'
    from unnest(v_lv) l(code)
    cross join app.permissions p where p.code in ('worship.events.approve', 'worship.locations.manage', 'worship.events.leadership_view');

  raise notice 'CAL_1B aplicado';
end $cal1b$;$APLICAR$;

  -- ===================== casos do CAL_1B =====================
  -- T0 permissões padrão
  perform pg_temp.ok((pg_temp.q(v_pastor, format('select to_jsonb(private.v39_pode(%L, ''worship.events.approve''))', v_ch), false))::boolean, 'T0 pastor aprova');
  perform pg_temp.ok((pg_temp.q(v_pastor, format('select to_jsonb(private.v39_pode(%L, ''worship.locations.manage''))', v_ch), false))::boolean, 'T0 pastor cadastra locais');
  perform pg_temp.ok(not (pg_temp.q(v_rafael, format('select to_jsonb(private.v39_pode(%L, ''worship.events.approve''))', v_ch), false))::boolean, 'T0 discípulo líder da Música não aprova');
  perform pg_temp.ok((pg_temp.q(v_marcos, format('select to_jsonb(private.v39_pode(%L, ''worship.events.leadership_view''))', v_ch), false))::boolean, 'T0 líder de GC vê liderança');
  perform pg_temp.ok(not (pg_temp.q(v_camila, format('select to_jsonb(private.v39_pode(%L, ''worship.events.leadership_view''))', v_ch), false))::boolean, 'T0 discípula não vê liderança');
  v_res := v_res || 'T0 ';

  -- T1 Locais: quem não tem a função não cadastra; nome repetido é recusado; todos veem os ativos
  r := pg_temp.q(v_rafael, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Templo"}'));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T1 rafael não cadastra local: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Templo","capacidade":"300"}')); v_templo := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Sala 2"}')); v_sala2 := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Sala Kids"}')); v_salak := (r->>'id')::uuid;
  perform pg_temp.ok(v_templo is not null and v_sala2 is not null and v_salak is not null, 'T1 pastor cadastra 3 locais');
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":" templo "}'));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_DUPLICATE%', 'T1 nome repetido: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_locais(%L)', v_ch));
  perform pg_temp.ok(jsonb_array_length(r->'locais') = 3 and not (r->>'podeGerir')::boolean, 'T1 camila vê 3 locais e não gere: ' || r::text);
  v_res := v_res || 'T1 ';

  -- T2 culto no Templo (D 19h-21h): local gravado e eventos dos ministérios criados junto
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '19:00', 'fim', '21:00', 'localId', v_templo)));
  v_culto := (r->>'id')::uuid;
  perform pg_temp.ok(v_culto is not null and (r->>'location_id')::uuid = v_templo and r->>'location_text' = 'Templo', 'T2 culto com local: ' || r::text);
  select id into v_mus from app.church_events where parent_event_id = v_culto and ministry_id = v_min_mus;
  select id into v_kidsev from app.church_events where parent_event_id = v_culto and ministry_id = v_min_kids;
  perform pg_temp.ok(v_mus is not null and v_kidsev is not null, 'T2 eventos da Música e do Kids criados com o culto');
  v_res := v_res || 'T2 ';

  -- T3 choque no Templo: 20h-22h bloqueia (mensagem com o culto); 21h-22h encosta e passa
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência X', 'tipo', 'Evento', 'data', v_d, 'inicio', '20:00', 'fim', '22:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Culto CAL1B%' and r->>'erro' like '%19:00%21:00%', 'T3 choque: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência Y', 'tipo', 'Evento', 'data', v_d, 'inicio', '21:00', 'fim', '22:00', 'localId', v_templo)));
  v_conf := (r->>'id')::uuid;
  perform pg_temp.ok(v_conf is not null, 'T3 encostar (21h) passa: ' || r::text);
  v_res := v_res || 'T3 ';

  -- T4 mesmo culto não se choca: a Música que acompanha o culto usa o Templo
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_mus, 'localId', v_templo)));
  perform pg_temp.ok(r->>'ok' = 'true' and (select location_id from app.church_events where id = v_mus) = v_templo, 'T4 Música do culto no Templo: ' || r::text);
  v_res := v_res || 'T4 ';

  -- T5 evento próprio da Música para a igreja toda: pendente; no Templo às 18h-19h30 choca com o culto
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Ensaio aberto',
         'data', v_d, 'inicio', '17:00', 'fim', '18:30', 'localId', v_sala2, 'visibilidade', 'church')));
  v_ens := (r->>'id')::uuid;
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'pending' and (select visibility from app.church_events where id = v_ens) = 'church'
                     and (select location_text from app.church_events where id = v_ens) = 'Sala 2', 'T5 ensaio pendente: ' || r::text);
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Ensaio 2',
         'data', v_d, 'inicio', '18:00', 'fim', '19:30', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Culto CAL1B%', 'T5 choque com o culto: ' || r::text);
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'X', 'data', v_d, 'visibilidade', 'todos')));
  perform pg_temp.ok(r->>'erro' like '%VISIBILITY_INVALID%', 'T5 quem vê inválido: ' || r::text);
  v_res := v_res || 'T5 ';

  -- T6 privacidade: evento só da Música (10h-11h, Sala 2); a líder do Kids não vê o título no choque
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Reunião interna',
         'data', v_d, 'inicio', '10:00', 'fim', '11:00', 'localId', v_sala2)));
  v_int := (r->>'id')::uuid;
  perform pg_temp.ok((select visibility from app.church_events where id = v_int) = 'ministry' and (select approval_status from app.church_events where id = v_int) is null, 'T6 padrão = só o ministério');
  r := pg_temp.q(v_daniela, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_kids, 'nome', 'Treino Kids',
         'data', v_d, 'inicio', '10:30', 'fim', '11:30', 'localId', v_sala2)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%um evento reservado%' and r->>'erro' like '%Música%' and r->>'erro' not like '%Reunião interna%', 'T6 título escondido: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_local_livre(%L, %L, %L, ''10:00'', ''11:00'')', v_ch, v_sala2, v_d));
  perform pg_temp.ok(not (r->>'livre')::boolean and r->'conflitos'->0->>'titulo' = 'um evento reservado', 'T6 local_livre da camila: ' || r::text);
  v_res := v_res || 'T6 ';

  -- T7 quem vê no calendário: liderança e igreja toda
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Planejamento',
         'data', v_d, 'inicio', '08:00', 'fim', '09:00', 'visibilidade', 'leadership')));
  v_plan := (r->>'id')::uuid;
  r := pg_temp.q(v_marcos, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Planejamento%' and r::text not like '%Reunião interna%' and r::text not like '%Ensaio aberto%', 'T7 líder de GC: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text not like '%Planejamento%' and r::text not like '%Reunião interna%' and r::text not like '%Ensaio aberto%', 'T7 discípula: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Planejamento%' and r::text like '%Reunião interna%' and r::text like '%Ensaio aberto%', 'T7 pastor vê tudo');
  v_res := v_res || 'T7 ';

  -- T8 aprovação
  r := pg_temp.q(v_camila, format('select app.v39_cal_aprovacoes(%L)', v_ch));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T8 camila não lista aprovações');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_aprovacoes(%L)', v_ch));
  perform pg_temp.ok(r::text like '%Ensaio aberto%' and r::text like '%Sala 2%', 'T8 pastor lista: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''recusar'', '''')', v_ch, v_ens));
  perform pg_temp.ok(r->>'erro' like '%REASON_REQUIRED%', 'T8 recusar sem motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''aprovar'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'aprovacao' = 'approved', 'T8 aprovado: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_cal_eventos_ministerios(%L, %L, %L)', v_ch, v_d, v_d));
  perform pg_temp.ok(r::text like '%Ensaio aberto%', 'T8 aprovado aparece para a igreja toda');
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_ens, 'nome', 'Ensaio aberto', 'data', v_d,
         'inicio', '17:00', 'fim', '18:30', 'localId', v_sala2, 'obs', 'tragam instrumentos')));
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'approved', 'T8 mudar só a observação mantém aprovado');
  r := pg_temp.q(v_rafael, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('id', v_ens, 'nome', 'Ensaio aberto', 'data', v_d,
         'inicio', '16:00', 'fim', '18:30', 'localId', v_sala2)));
  perform pg_temp.ok((select approval_status from app.church_events where id = v_ens) = 'pending', 'T8 mudar o horário volta para pendente');
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''recusar'', ''Sala ocupada pela limpeza'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'aprovacao' = 'rejected' and (select approval_reason from app.church_events where id = v_ens) = 'Sala ocupada pela limpeza', 'T8 recusado com motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_local_livre(%L, %L, %L, ''16:00'', ''18:30'')', v_ch, v_sala2, v_d));
  perform pg_temp.ok((r->>'livre')::boolean, 'T8 recusado libera o local: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_cal_decidir(%L, %L, ''aprovar'')', v_ch, v_ens));
  perform pg_temp.ok(r->>'erro' like '%EVENT_NOT_PENDING%', 'T8 decidir de novo');
  r := pg_temp.q(v_master, format('select app.v39_min_event_save(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min_mus, 'nome', 'Louvor na praça',
         'data', v_d + 1, 'inicio', '15:00', 'fim', '16:00', 'visibilidade', 'church')));
  perform pg_temp.ok((select approval_status from app.church_events where id = (r->>'id')::uuid) = 'approved', 'T8 master marca igreja toda: aprovado direto');
  r := pg_temp.q(v_rafael, format('select app.v39_min_events(%L, %L, %L, %L)', v_ch, v_min_mus, v_d, v_d));
  perform pg_temp.ok(r::text like '%"localNome": "Sala 2"%' and r::text like '%"aprovacao": "rejected"%' and r::text like '%Sala ocupada pela limpeza%', 'T8 v39_min_events traz local e aprovação: ' || left(r::text, 300));
  v_res := v_res || 'T8 ';

  -- T9 sala do Kids reserva o local no horário do culto
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age) values (v_ch, v_min_kids, 'Sala CAL1B', 'anos', 3, 5) returning id into v_kroom;
  r := pg_temp.q(v_rafael, format('select app.v39_kids_sala_local(%L, %L, %L)', v_ch, v_kroom, v_salak));
  perform pg_temp.ok(r->>'erro' like '%PERMISSION_DENIED%', 'T9 líder da Música não mexe na sala do Kids: ' || r::text);
  r := pg_temp.q(v_daniela, format('select app.v39_kids_sala_local(%L, %L, %L)', v_ch, v_kroom, v_salak));
  perform pg_temp.ok(r->>'ok' = 'true', 'T9 líder do Kids liga a sala ao local: ' || r::text);
  insert into app.kids_event_rooms (church_id, event_id, room_id, name, age_unit, min_age, max_age) values (v_ch, v_kidsev, v_kroom, 'Sala CAL1B', 'anos', 3, 5);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Reunião de pais', 'tipo', 'Evento', 'data', v_d, 'inicio', '19:30', 'fim', '20:30', 'localId', v_salak)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%sala Sala CAL1B%', 'T9 sala do Kids reserva: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Reunião de pais', 'tipo', 'Evento', 'data', v_d, 'inicio', '08:00', 'fim', '09:00', 'localId', v_salak)));
  v_pais := (r->>'id')::uuid;
  perform pg_temp.ok(v_pais is not null, 'T9 de manhã a Sala Kids está livre: ' || r::text);
  v_res := v_res || 'T9 ';

  -- T10 inativar local: com reserva futura ou sala do Kids não pode; sem motivo não pode; inativo não é escolhido
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', ''reforma'')', v_ch, v_salak));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_HAS_RESERVATIONS%', 'T10 com reserva futura: ' || r::text);
  r := pg_temp.q(v_pastor, format('select app.v39_local_salvar(%L, %L::jsonb)', v_ch, '{"nome":"Cantina"}')); v_cant := (r->>'id')::uuid;
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', '''')', v_ch, v_cant));
  perform pg_temp.ok(r->>'erro' like '%REASON_REQUIRED%', 'T10 sem motivo');
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''inactive'', ''Em reforma'')', v_ch, v_cant));
  perform pg_temp.ok(r->>'status' = 'inactive', 'T10 inativado: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Café', 'tipo', 'Evento', 'data', v_d, 'inicio', '07:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_INVALID%', 'T10 local inativo recusado: ' || r::text);
  r := pg_temp.q(v_camila, format('select app.v39_locais(%L)', v_ch));
  perform pg_temp.ok(r::text not like '%Cantina%', 'T10 inativo some para quem não gere');
  r := pg_temp.q(v_pastor, format('select app.v39_local_situacao(%L, %L, ''active'')', v_ch, v_cant));
  perform pg_temp.ok(r->>'status' = 'active', 'T10 reativado');
  v_res := v_res || 'T10 ';

  -- T11 sem término reserva até o fim do dia
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Vigília', 'tipo', 'Evento', 'data', v_d + 2, 'inicio', '14:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'id' is not null, 'T11 sem término gravado');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Noite', 'tipo', 'Evento', 'data', v_d + 2, 'inicio', '22:00', 'fim', '23:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%', 'T11 22h choca com quem não tem término: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Manhã seguinte', 'tipo', 'Evento', 'data', v_d + 3, 'inicio', '00:00', 'fim', '01:00', 'localId', v_cant)));
  perform pg_temp.ok(r->>'id' is not null, 'T11 dia seguinte livre: ' || r::text);
  v_res := v_res || 'T11 ';

  -- T12 mover o culto: os eventos do culto vão junto sem se chocar; 20h choca com a Conferência Y (21h-22h)
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'localId', v_templo)));
  perform pg_temp.ok(r->>'id' is not null and (select starts_at from app.church_events where id = v_mus) = (select starts_at from app.church_events where id = v_culto), 'T12 culto e Música movidos juntos: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '20:00', 'fim', '22:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'erro' like '%LOCATION_CONFLICT%' and r->>'erro' like '%Conferência Y%', 'T12 mover para 20h choca: ' || r::text);
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'obs', 'sem a chave do local')));
  perform pg_temp.ok((select location_id from app.church_events where id = v_culto) = v_templo, 'T12 salvar sem a chave do local mantém o local');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, %L, %L::jsonb))', v_ch, v_culto,
         jsonb_build_object('titulo', 'Culto CAL1B', 'tipo', 'Culto', 'data', v_d, 'inicio', '18:30', 'fim', '20:30', 'deleted', true, 'motivo', 'teste')));
  perform pg_temp.ok((select status from app.church_events where id = v_mus) = 'cancelled', 'T12 culto cancelado cancela a Música');
  r := pg_temp.q(v_pastor, format('select to_jsonb(app.v39_save_church_event(%L, null, %L::jsonb))', v_ch,
         jsonb_build_object('titulo', 'Conferência Z', 'tipo', 'Evento', 'data', v_d, 'inicio', '19:00', 'fim', '20:00', 'localId', v_templo)));
  perform pg_temp.ok(r->>'id' is not null, 'T12 culto cancelado libera o Templo: ' || r::text);
  v_res := v_res || 'T12 ';

  -- T13 REVERTER: limpa os dados do teste e reverte; os corpos voltam ao md5 de antes
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  -- sala do Kids e eventos não se apagam (regras do banco): só desliga local, quem vê e aprovação; o raise final desfaz tudo
  update app.kids_rooms set location_id = null where location_id is not null;
  update app.church_events set location_id = null, visibility = 'ministry' where location_id is not null or visibility <> 'ministry' or approval_status is not null;
  perform pg_temp.ok(not exists (select 1 from app.church_events where approval_status is not null), 'T13 aprovação desligada');
  delete from app.church_locations where church_id = v_ch;
  execute $REVERTER$do $cal1bR$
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
end $cal1bR$;$REVERTER$;
  select string_agg(md5(prosrc), ',' order by oid) into v_md5b from pg_proc
   where oid in ('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure, 'app.v39_min_event_save(uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  perform pg_temp.ok(v_md5b = v_md5, 'T13 corpos voltaram ao original');
  perform pg_temp.ok(to_regclass('app.church_locations') is null and not exists (select 1 from app.permissions where code like 'worship.events.approve%'), 'T13 tabela e permissões saíram');
  perform pg_temp.ok(not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'church_events' and column_name in ('location_id', 'visibility')), 'T13 colunas saíram');
  v_res := v_res || 'T13';

  raise exception 'TESTE CAL_1B CONCLUIDO (nada foi gravado): % · md5 do script enviado %', v_res, md5(current_query());
end $t$;
