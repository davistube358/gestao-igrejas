-- =====================================================================
-- LV_VISITA_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Roda o LV_VISITA_1_aplicar (mesmo bloco), testa com os usuários reais da igreja de Matão, roda o LV_VISITA_1_reverter
--   (mesmo bloco), confere que voltou como era e desfaz tudo.
--   T1 estrutura/grants/job; T2 registro antigo com data futura marcado; T3 distância e classificação;
--   T4 data do banco (a do navegador é ignorada), sem GPS marcado, participante sem a casa recusado; T5 uma visita por dia;
--   T6 combinar (data passada recusada, semanal, data marcada); T7 leitura com prevista/combinado/conferência e LV_PERM_1 mantido;
--   T8 v39_save_life_home não cria visita nem muda data; T9 coordenada da casa só pela Edge; T10 aviso ao líder e ao supervisor;
--   T11 motivo da data e do local obrigatórios, fora do local com distância e precisão; T12 relatório por acesso; T13 reverter.
-- Resultado esperado: ERROR: P0001: TESTE LV_VISITA_1 CONCLUIDO (nada foi gravado): T1 ... T13 reverter volta como era
-- =====================================================================
begin;
-- ---------- LV_VISITA_1_aplicar (mesmo bloco do arquivo de aplicar) ----------
do $a$
begin
  if to_regclass('private.lvvisita1_backup') is not null then
    raise exception 'LV_VISITA_1 ABORTADO: ja aplicado (private.lvvisita1_backup existe)';
  end if;
  if to_regclass('private.lvperm1_backup') is null then
    raise exception 'LV_VISITA_1 ABORTADO: aplique o LV_PERM_1 antes';
  end if;

  create table private.lvvisita1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvvisita1_backup from public, anon, authenticated;
  insert into private.lvvisita1_backup (fn, def) values
    ('app.v39_save_life_home', pg_get_functiondef('app.v39_save_life_home(uuid, jsonb)'::regprocedure)),
    ('private.v39_list_life_home__d5raw', pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure));

  /* ---------- 1. estrutura ---------- */
  alter table app.life_home_settings
    add column gps_radius_m integer not null default 300,
    add column gps_block_outside boolean not null default false,
    add column supervisor_alert_days_late smallint not null default 7,
    add constraint life_home_settings_gps_radius_check check (gps_radius_m between 50 and 5000),
    add constraint life_home_settings_supervisor_alert_check check (supervisor_alert_days_late between 1 and 60);
  comment on column app.life_home_settings.gps_radius_m is 'LV_VISITA_1: raio (m) entre o GPS e o endereco para "no local"; a precisao do GPS soma ate 100 m; endereco achado so pela rua usa o dobro';
  comment on column app.life_home_settings.gps_block_outside is 'LV_VISITA_1: true = visita fora do local nao e registrada (padrao: so marca, com motivo)';
  comment on column app.life_home_settings.supervisor_alert_days_late is 'LV_VISITA_1: dias de atraso para avisar tambem o supervisor do setor';

  alter table app.life_home_journeys
    add column agreed_next_date date,
    add column agreed_next_time time without time zone,
    add column agreed_note text,
    add column agreed_at timestamptz,
    add column agreed_by_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict;
  comment on column app.life_home_journeys.agreed_next_date is 'LV_VISITA_1: data do proximo encontro combinada com a familia (vale ate a proxima visita registrada)';

  alter table app.life_home_visits
    add column registered_on date,
    add column expected_from date,
    add column expected_until date,
    add column expected_source text,
    add column date_diff_days integer,
    add column date_diff_reason text,
    add column location_status text,
    add column location_distance_m integer,
    add column location_accuracy_m integer,
    add column location_radius_m integer,
    add column location_ref_source text,
    add column location_reason text,
    add column device_type text,
    add column gps_error text,
    add column verified_by_server boolean not null default false,
    add constraint life_home_visits_expected_source_check check (expected_source is null or expected_source in ('combinado', 'semanal', 'prazo')),
    add constraint life_home_visits_location_status_check check (location_status is null or location_status in
      ('no_local', 'fora_do_local', 'gps_impreciso', 'sem_gps', 'sem_referencia', 'nao_se_aplica')),
    add constraint life_home_visits_device_check check (device_type is null or device_type in ('celular', 'computador', 'desconhecido')),
    add constraint life_home_visits_date_reason_check check (not verified_by_server or coalesce(date_diff_days, 0) = 0
      or length(trim(coalesce(date_diff_reason, ''))) > 0),
    add constraint life_home_visits_location_reason_check check (not verified_by_server or location_status is distinct from 'fora_do_local'
      or length(trim(coalesce(location_reason, ''))) > 0);
  comment on column app.life_home_visits.registered_on is 'LV_VISITA_1: data (America/Sao_Paulo) em que o banco recebeu o registro';
  comment on column app.life_home_visits.verified_by_server is 'LV_VISITA_1: true = data e local conferidos pelo banco (v39_lv_registrar_visita); false = registro antigo';
  comment on column app.life_home_visits.location_distance_m is 'LV_VISITA_1: distancia (m) do GPS ao endereco; a coordenada do aparelho nao e guardada (minimizacao, LGPD)';

  create table app.life_home_visit_alerts (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id) on update restrict on delete restrict,
    journey_id uuid not null references app.life_home_journeys(id) on update restrict on delete restrict,
    week_number smallint not null check (week_number between 1 and 52),
    alert_level smallint not null check (alert_level in (1, 2)),
    expected_until date not null,
    notified_count integer not null default 0,
    created_at timestamptz not null default now(),
    resolved_at timestamptz,
    resolved_visit_id uuid references app.life_home_visits(id) on update restrict on delete restrict,
    constraint life_home_visit_alerts_unique unique (journey_id, week_number, alert_level)
  );
  comment on table app.life_home_visit_alerts is 'LV_VISITA_1: visita nao executada (passou a data prevista sem registro) e a quem foi avisado (1 = lider/co-lider, 2 = supervisor)';
  alter table app.life_home_visit_alerts enable row level security;
  revoke all on app.life_home_visit_alerts from public, anon, authenticated;
  create index life_home_visit_alerts_open_idx on app.life_home_visit_alerts (journey_id) where resolved_at is null;

  /* ---------- 2. funções de apoio ---------- */
  create or replace function private.v39_lv_hoje() returns date
  language sql stable set search_path to 'pg_catalog' as $f$ select (now() at time zone 'America/Sao_Paulo')::date $f$;

  create or replace function private.v39_lv_distancia_m(p_lat1 numeric, p_lng1 numeric, p_lat2 numeric, p_lng2 numeric) returns integer
  language sql immutable set search_path to 'pg_catalog' as $f$
    select case when p_lat1 is null or p_lng1 is null or p_lat2 is null or p_lng2 is null then null
      else round(2 * 6371000 * asin(least(1, sqrt(
             power(sin(radians((p_lat2 - p_lat1)::float8) / 2), 2)
           + cos(radians(p_lat1::float8)) * cos(radians(p_lat2::float8)) * power(sin(radians((p_lng2 - p_lng1)::float8) / 2), 2)))))::integer end
  $f$;

  /* Situação do local: dentro do raio (+ precisão até 100 m) = no_local; precisão pior que 500 m = gps_impreciso; senão fora_do_local. */
  create or replace function private.v39_lv_classificar_local(p_dist integer, p_acc integer, p_raio integer) returns text
  language sql immutable set search_path to 'pg_catalog' as $f$
    select case when p_dist is null then 'sem_referencia'
                when p_dist <= p_raio + least(greatest(coalesce(p_acc, 0), 0), 100) then 'no_local'
                when coalesce(p_acc, 0) > 500 then 'gps_impreciso'
                else 'fora_do_local' end
  $f$;

  /* Data prevista da próxima visita (null = sem casa em acompanhamento ou semanas completas).
     combinado (data marcada depois da última visita) > semanal (dia da semana combinado) > prazo (min..late dias após a última). */
  create or replace function private.v39_lv_prevista(p_journey_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_j app.life_home_journeys%rowtype; v_a app.life_home_assignments%rowtype; s record;
    v_n integer; v_ult_data date; v_ult_em timestamptz; v_base date; v_ini date; v_fim date; v_hora time; v_fonte text; v_d date;
  begin
    select * into v_j from app.life_home_journeys where id = p_journey_id;
    if v_j.id is null or v_j.status not in ('in_progress', 'paused') then return null; end if;
    select * into v_a from app.life_home_assignments where journey_id = v_j.id and ended_at is null
       and status in ('pending', 'active', 'paused') order by assigned_at desc limit 1;
    if v_a.id is null then return null; end if;
    select coalesce(max_weeks, 7) mw, coalesce(minimum_days_between_visits, 7) mind, coalesce(late_after_days, 7) late into s
      from (select 1) x left join app.life_home_settings st on st.church_id = v_j.church_id and st.is_active;
    select count(*) into v_n from app.life_home_visits where journey_id = v_j.id and status <> 'cancelled';
    if v_n >= coalesce(s.mw, 7) then return null; end if;
    select coalesce(v.registered_on, (coalesce(v.performed_at, v.created_at) at time zone 'America/Sao_Paulo')::date), v.created_at
      into v_ult_data, v_ult_em
      from app.life_home_visits v where v.journey_id = v_j.id and v.status <> 'cancelled' order by v.week_number desc, v.created_at desc limit 1;
    v_base := coalesce(v_ult_data, v_j.started_at, v_a.started_at, (v_a.assigned_at at time zone 'America/Sao_Paulo')::date);
    if v_j.agreed_next_date is not null and v_j.agreed_at > coalesce(v_ult_em, '-infinity'::timestamptz) then
      v_ini := v_j.agreed_next_date; v_fim := v_ini; v_hora := v_j.agreed_next_time; v_fonte := 'combinado';
    elsif v_j.preferred_weekday is not null then
      v_d := v_base + case when v_ult_data is null then 0 else 1 end;
      v_ini := v_d + ((v_j.preferred_weekday - extract(dow from v_d)::int + 7) % 7);
      v_fim := v_ini; v_hora := v_j.preferred_time_start; v_fonte := 'semanal';
    else
      v_ini := v_base + case when v_ult_data is null then 0 else coalesce(s.mind, 7) end;
      v_fim := v_base + coalesce(s.late, 7);
      if v_fim < v_ini then v_fim := v_ini; end if;
      v_fonte := 'prazo';
    end if;
    return jsonb_build_object('ini', v_ini, 'fim', v_fim, 'hora', to_char(v_hora, 'HH24:MI'), 'fonte', v_fonte,
                              'semana', v_n + 1, 'base', v_base, 'atrasada', private.v39_lv_hoje() > v_fim);
  end $f$;

  /* Quem registra visita e combina o encontro: o mesmo de v39_save_life_home (master/pastor, supervisor do setor,
     líder/co-líder do GC da pessoa ou da jornada, ou quem está com a casa). */
  create or replace function private.v39_lv_pode_registrar(p_church_id uuid, p_journey_id uuid) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
    select exists (
      select 1 from app.life_home_journeys j
       where j.id = p_journey_id and j.church_id = p_church_id and app.v39_has_church_access(p_church_id)
         and (private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
              or private.v39_lv_supervisor_can(p_church_id, j.person_id)
              or (j.source_growth_group_id is not null and private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader']))
              or exists (select 1 from app.growth_group_memberships m where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                           and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
              or exists (select 1 from app.life_home_assignments x where x.journey_id = j.id and x.ended_at is null
                           and x.status in ('pending', 'active', 'paused') and x.responsible_person_id = private.current_person_id())))
  $f$;

  create or replace function private.v39_lv_inconsistencias(v app.life_home_visits) returns text[]
  language sql stable set search_path to 'pg_catalog' as $f$
    select case when v.status = 'cancelled' then array[]::text[]
      when v.verified_by_server then array_remove(array[
             case when v.location_status in ('fora_do_local', 'gps_impreciso', 'sem_gps') then v.location_status end,
             case when coalesce(v.date_diff_days, 0) <> 0 then 'data_diferente' end], null)
      else array_remove(array['sem_conferencia',
             case when v.performed_at is not null and (v.performed_at at time zone 'America/Sao_Paulo')::date
                       <> (v.created_at at time zone 'America/Sao_Paulo')::date then 'data_fora_do_registro' end], null) end
  $f$;

  /* Mesma forma de visita da tela (lvVisitas) + os campos da conferência. */
  create or replace function private.v39_lv_visita_json(v app.life_home_visits) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select jsonb_build_object(
      'sem', v.week_number,
      'data', case when v.verified_by_server then coalesce((v.performed_at at time zone 'America/Sao_Paulo')::date, v.registered_on)::text
                   else coalesce((coalesce(v.performed_at, v.scheduled_for) at time zone 'America/Sao_Paulo')::date::text, '') end,
      'realizada', case when v.status = 'completed' then 'Sim' else 'Não' end,
      'estava', case v.result when 'Pessoa em casa' then 'Sim' when 'Pessoa não estava' then 'Não' else '' end,
      'obs', coalesce(v.notes, ''),
      'por', coalesce((select coalesce(vp.preferred_name, vp.full_name) from app.people vp
                        where vp.id = app.v39_lv_user_person(v.recorded_by_user_account_id)), ''),
      'em', v.created_at,
      'id', v.id,
      'conferida', v.verified_by_server,
      'registradaEm', coalesce(v.registered_on, (v.created_at at time zone 'America/Sao_Paulo')::date),
      'previstaIni', v.expected_from, 'previstaFim', v.expected_until, 'fontePrevista', v.expected_source,
      'difDias', v.date_diff_days, 'motivoData', v.date_diff_reason,
      'local', v.location_status, 'distancia', v.location_distance_m, 'precisao', v.location_accuracy_m,
      'raio', v.location_radius_m, 'refLocal', v.location_ref_source, 'motivoLocal', v.location_reason,
      'dispositivo', v.device_type, 'gpsErro', v.gps_error,
      'inconsistencias', to_jsonb(private.v39_lv_inconsistencias(v)))
  $f$;

  /* ---------- 3. registrar visita (data e local conferidos pelo banco) ---------- */
  create or replace function app.v39_lv_registrar_visita(p_church_id uuid, p_person_id uuid, p_dados jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor uuid := app.current_user_account_id();
    v_j app.life_home_journeys%rowtype; v_a app.life_home_assignments%rowtype; v_v app.life_home_visits%rowtype;
    v_hoje date := private.v39_lv_hoje(); v_prev jsonb; v_ini date; v_fim date; v_dif integer := 0;
    v_real boolean := coalesce(p_dados->>'realizada', 'Sim') = 'Sim';
    v_estava text := p_dados->>'estava';
    v_obs text := nullif(left(trim(coalesce(p_dados->>'obs', '')), 2000), '');
    v_mdata text := nullif(left(trim(coalesce(p_dados->>'motivoData', '')), 500), '');
    v_mlocal text := nullif(left(trim(coalesce(p_dados->>'motivoLocal', '')), 500), '');
    v_disp text := case when p_dados->>'dispositivo' in ('celular', 'computador') then p_dados->>'dispositivo' else 'desconhecido' end;
    v_gerro text := nullif(left(coalesce(p_dados->>'gpsErro', ''), 40), '');
    v_lat numeric; v_lng numeric; v_acc integer; v_rlat numeric; v_rlng numeric; v_rsrc text; v_raio integer; v_dist integer; v_local text; v_res text;
    v_cfg record; v_n integer; v_status text;
  begin
    if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_j from app.life_home_journeys where church_id = p_church_id and person_id = p_person_id
       and status in ('in_progress', 'paused') order by created_at desc limit 1 for update;
    if v_j.id is null then perform app.raise_domain_error('LV_SEM_ACOMPANHAMENTO', 'Esta casa nao esta em acompanhamento'); end if;
    if not private.v39_lv_pode_registrar(p_church_id, v_j.id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para registrar visitas desta casa');
    end if;
    select * into v_a from app.life_home_assignments where journey_id = v_j.id and ended_at is null
       and status in ('pending', 'active', 'paused') order by assigned_at desc limit 1;
    if v_a.id is null then perform app.raise_domain_error('LV_SEM_RESPONSAVEL', 'Libere a casa para um discipulo antes de registrar visitas'); end if;
    select coalesce(st.max_weeks, 7) mw, coalesce(st.gps_radius_m, 300) raio, coalesce(st.gps_block_outside, false) bloqueia into v_cfg
      from (select 1) x left join app.life_home_settings st on st.church_id = p_church_id and st.is_active;

    /* uma visita por dia: a data é a de hoje, conferida aqui */
    if exists (select 1 from app.life_home_visits v where v.journey_id = v_j.id and v.status <> 'cancelled'
                 and coalesce(v.registered_on, (v.created_at at time zone 'America/Sao_Paulo')::date) = v_hoje) then
      perform app.raise_domain_error('LV_VISITA_MESMO_DIA', 'Ja existe uma visita registrada hoje para esta casa. A proxima so pode ser registrada no dia em que acontecer.');
    end if;
    select count(*) into v_n from app.life_home_visits where journey_id = v_j.id and status <> 'cancelled';
    if v_n >= v_cfg.mw then perform app.raise_domain_error('LV_SEMANAS_COMPLETAS', 'Todas as visitas desta casa ja foram registradas. Encerre o acompanhamento.'); end if;

    /* data prevista x hoje */
    v_prev := private.v39_lv_prevista(v_j.id);
    v_ini := (v_prev->>'ini')::date; v_fim := (v_prev->>'fim')::date;
    v_dif := case when v_ini is null then 0 when v_hoje < v_ini then v_hoje - v_ini when v_hoje > v_fim then v_hoje - v_fim else 0 end;
    if v_dif <> 0 and v_mdata is null then
      perform app.raise_domain_error('LV_MOTIVO_DATA', 'Informe o motivo da diferenca entre a data prevista e a de hoje',
        jsonb_build_object('previstaIni', v_ini, 'previstaFim', v_fim, 'fonte', v_prev->>'fonte', 'hoje', v_hoje, 'difDias', v_dif));
    end if;
    if v_dif = 0 then v_mdata := null; end if;

    /* local: GPS do aparelho x endereço da pessoa (a coordenada do aparelho não é guardada) */
    if not v_real then
      v_local := 'nao_se_aplica'; v_gerro := null;
    else
      begin
        v_lat := nullif(p_dados#>>'{gps,lat}', '')::numeric; v_lng := nullif(p_dados#>>'{gps,lng}', '')::numeric;
        v_acc := round(nullif(p_dados#>>'{gps,precisao}', '')::numeric)::integer;
      exception when others then v_lat := null; v_lng := null; v_acc := null;
      end;
      if v_lat is null or v_lng is null or v_lat not between -90 and 90 or v_lng not between -180 and 180 then
        v_lat := null; v_lng := null; v_acc := null; v_local := 'sem_gps';
        v_gerro := coalesce(v_gerro, case when v_disp = 'computador' then 'computador' else 'indisponivel' end);
      else
        v_gerro := null; v_acc := least(greatest(coalesce(v_acc, 9999), 0), 99999);
        select pa.latitude, pa.longitude, pa.geocoding_source into v_rlat, v_rlng, v_rsrc from app.person_addresses pa
         where pa.person_id = p_person_id and pa.valid_until is null and pa.latitude is not null and pa.longitude is not null
         order by pa.is_primary desc, pa.created_at desc limit 1;
        v_raio := v_cfg.raio * case when v_rsrc = 'osm:rua' then 2 else 1 end;
        v_dist := private.v39_lv_distancia_m(v_lat, v_lng, v_rlat, v_rlng);
        v_local := private.v39_lv_classificar_local(v_dist, v_acc, v_raio);
        if v_local = 'sem_referencia' then v_raio := null; end if;
      end if;
    end if;
    if v_local = 'fora_do_local' and v_cfg.bloqueia then
      perform app.raise_domain_error('LV_FORA_DO_LOCAL', 'O registro da visita precisa ser feito na casa da pessoa',
        jsonb_build_object('distancia', v_dist, 'precisao', v_acc, 'raio', v_raio));
    end if;
    if v_local = 'fora_do_local' and v_mlocal is null then
      perform app.raise_domain_error('LV_MOTIVO_LOCAL', 'O celular esta longe do endereco da pessoa. Informe o motivo.',
        jsonb_build_object('distancia', v_dist, 'precisao', v_acc, 'raio', v_raio));
    end if;
    if v_local is distinct from 'fora_do_local' and v_local is distinct from 'gps_impreciso' and v_local is distinct from 'sem_gps' then v_mlocal := null; end if;

    v_status := case when v_real then 'completed' else 'missed' end;
    v_res := case when v_real then case v_estava when 'Não' then 'Pessoa não estava' else 'Pessoa em casa' end end;
    insert into app.life_home_visits (journey_id, assignment_id, week_number, scheduled_for, performed_at, status, result, notes,
             recorded_by_user_account_id, updated_by_user_account_id, registered_on, expected_from, expected_until, expected_source,
             date_diff_days, date_diff_reason, location_status, location_distance_m, location_accuracy_m, location_radius_m,
             location_ref_source, location_reason, device_type, gps_error, verified_by_server)
    values (v_j.id, v_a.id, v_n + 1,
            case when v_ini is not null then (v_ini + coalesce((v_prev->>'hora')::time, time '12:00')) at time zone 'America/Sao_Paulo' end,
            case when v_real then now() end, v_status, v_res, v_obs, v_actor, v_actor, v_hoje, v_ini, v_fim, v_prev->>'fonte',
            v_dif, v_mdata, v_local, v_dist, v_acc, v_raio, case when v_dist is not null then v_rsrc end, v_mlocal,
            v_disp, v_gerro, true)
    returning * into v_v;
    insert into app.life_home_visit_history (visit_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_v.id, 'created', null, v_status, v_actor, coalesce(v_mdata, v_mlocal),
            jsonb_build_object('week_number', v_v.week_number, 'lv_visita_1', true, 'local', v_local, 'distancia', v_dist,
                               'precisao', v_acc, 'difDias', v_dif, 'dispositivo', v_disp));
    update app.life_home_visit_alerts set resolved_at = now(), resolved_visit_id = v_v.id where journey_id = v_j.id and resolved_at is null;
    return jsonb_build_object('ok', true, 'visita', private.v39_lv_visita_json(v_v), 'lvPrevista', private.v39_lv_prevista(v_j.id));
  exception
    when unique_violation then perform app.raise_domain_error('LIFE_HOME_CONFLICT', 'Registro duplicado no Lar de Vida'); return null;
    when check_violation then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dados da visita invalidos: ' || sqlerrm); return null;
  end $f$;

  /* ---------- 4. combinar a visita (dia/horário com a família) ---------- */
  create or replace function app.v39_lv_combinar(p_church_id uuid, p_person_id uuid, p_dados jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor uuid := app.current_user_account_id(); v_j app.life_home_journeys%rowtype; v_hoje date := private.v39_lv_hoje();
    v_data date; v_hora time; v_dow smallint; v_hsem time; v_obs text := nullif(left(trim(coalesce(p_dados->>'obs', '')), 500), '');
  begin
    if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_j from app.life_home_journeys where church_id = p_church_id and person_id = p_person_id
       and status in ('in_progress', 'paused') order by created_at desc limit 1 for update;
    if v_j.id is null then perform app.raise_domain_error('LV_SEM_ACOMPANHAMENTO', 'Esta casa nao esta em acompanhamento'); end if;
    if not private.v39_lv_pode_registrar(p_church_id, v_j.id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para combinar visitas desta casa');
    end if;
    begin
      v_data := nullif(p_dados->>'data', '')::date; v_hora := nullif(p_dados->>'hora', '')::time;
      v_dow := nullif(p_dados->>'diaSemana', '')::smallint; v_hsem := nullif(p_dados->>'horaSemanal', '')::time;
    exception when others then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Data ou horario invalido');
    end;
    if v_data is not null and (v_data < v_hoje or v_data > v_hoje + 60) then
      perform app.raise_domain_error('LV_DATA_COMBINADA', 'A data combinada precisa ser de hoje ate 60 dias a frente');
    end if;
    if v_dow is not null and v_dow not between 0 and 6 then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dia da semana invalido'); end if;
    update app.life_home_journeys set
           agreed_next_date = v_data, agreed_next_time = case when v_data is not null then v_hora end, agreed_note = v_obs,
           agreed_at = clock_timestamp(), agreed_by_user_account_id = v_actor,
           preferred_weekday = v_dow, preferred_time_start = case when v_dow is not null then v_hsem end,
           preferred_time_end = case when v_dow is not null and preferred_time_end > v_hsem then preferred_time_end end,
           updated_by_user_account_id = v_actor
     where id = v_j.id;
    insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_j.id, 'corrected', v_j.status, v_j.status, v_actor, v_obs,
            jsonb_build_object('data', v_data, 'hora', v_hora, 'diaSemana', v_dow, 'horaSemanal', v_hsem, 'tipo', 'combinado', 'lv_visita_1', true));
    return jsonb_build_object('ok', true, 'lvPrevista', private.v39_lv_prevista(v_j.id),
      'lvCombinado', jsonb_build_object('data', v_data, 'hora', to_char(v_hora, 'HH24:MI'), 'diaSemana', v_dow,
                                        'horaSemanal', to_char(v_hsem, 'HH24:MI'), 'obs', v_obs, 'em', clock_timestamp()));
  end $f$;

  /* ---------- 5. endereço para a geocodificação (Edge "auth", OpenStreetMap) ---------- */
  create or replace function app.v39_lv_endereco_geo(p_church_id uuid, p_person_id uuid)
  returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_j uuid; v_e app.person_addresses%rowtype;
  begin
    if app.current_user_account_id() is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select id into v_j from app.life_home_journeys where church_id = p_church_id and person_id = p_person_id
       and status in ('in_progress', 'paused') order by created_at desc limit 1;
    if v_j is null or not private.v39_lv_pode_registrar(p_church_id, v_j) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_e from app.person_addresses where person_id = p_person_id and valid_until is null order by is_primary desc, created_at desc limit 1;
    if v_e.id is null then return jsonb_build_object('ok', true, 'semEndereco', true); end if;
    return jsonb_build_object('ok', true, 'enderecoId', v_e.id, 'rua', coalesce(v_e.street, ''), 'numero', coalesce(v_e.street_number, ''),
      'bairro', coalesce(v_e.district, ''), 'cidade', coalesce(v_e.city, ''), 'uf', coalesce(v_e.state_code, ''), 'cep', coalesce(v_e.postal_code, ''),
      'temCoordenada', v_e.latitude is not null and v_e.longitude is not null, 'fonte', v_e.geocoding_source,
      'tentar', v_e.latitude is null and (v_e.geocoding_source is null or v_e.geocoding_source not like 'osm:nao_encontrado%'
                                          or v_e.updated_at < now() - interval '7 days'));
  end $f$;

  /* Só a Edge (service_role) grava a coordenada: o navegador não informa a posição da casa. Só endereço vigente e sem coordenada. */
  create or replace function app.edge_lv_geo_salvar(p_address_id uuid, p_lat numeric, p_lng numeric, p_fonte text)
  returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_n integer;
  begin
    if p_fonte not in ('osm:endereco', 'osm:rua', 'osm:nao_encontrado') then return false; end if;
    if p_fonte <> 'osm:nao_encontrado' and (p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180) then return false; end if;
    update app.person_addresses set
           latitude = case when p_fonte = 'osm:nao_encontrado' then null else round(p_lat, 7) end,
           longitude = case when p_fonte = 'osm:nao_encontrado' then null else round(p_lng, 7) end,
           geocoding_source = p_fonte, updated_at = now()
     where id = p_address_id and valid_until is null and latitude is null;
    get diagnostics v_n = row_count;
    return v_n = 1;
  end $f$;

  /* ---------- 6. relatório ---------- */
  create or replace function app.v39_lv_relatorio(p_church_id uuid, p_de date default null, p_ate date default null)
  returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_de date := coalesce(p_de, private.v39_lv_hoje() - 30); v_ate date := coalesce(p_ate, private.v39_lv_hoje()); v_vis jsonb; v_nao jsonb;
  begin
    if app.current_user_account_id() is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    if v_ate < v_de then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Periodo invalido'); end if;
    select coalesce(jsonb_agg(private.v39_lv_visita_json(v) || jsonb_build_object(
             'personId', j.person_id, 'pessoa', coalesce(p.preferred_name, p.full_name, ''), 'gcId', j.source_growth_group_id,
             'responsavel', coalesce((select coalesce(rp.preferred_name, rp.full_name) from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
                                      where a.id = v.assignment_id), ''))
             order by coalesce(v.registered_on, (v.created_at at time zone 'America/Sao_Paulo')::date) desc, v.created_at desc), '[]'::jsonb)
      into v_vis
      from app.life_home_visits v join app.life_home_journeys j on j.id = v.journey_id join app.people p on p.id = j.person_id
     where j.church_id = p_church_id and v.status in ('completed', 'missed')
       and coalesce(v.registered_on, (v.created_at at time zone 'America/Sao_Paulo')::date) between v_de and v_ate
       and private.v39_lv_pode_ver(p_church_id, j.id);
    /* não executadas: avisos do período (ou ainda abertos) + casas atrasadas agora que o job ainda não avisou */
    select coalesce(jsonb_agg(x order by x->>'previstaFim'), '[]'::jsonb) into v_nao from (
      select jsonb_build_object('journeyId', j.id, 'personId', j.person_id, 'pessoa', coalesce(p.preferred_name, p.full_name, ''),
               'gcId', j.source_growth_group_id, 'semana', al.week_number, 'previstaFim', al.expected_until,
               'avisoLider', al.created_at, 'avisoSupervisor', (select a2.created_at from app.life_home_visit_alerts a2
                   where a2.journey_id = al.journey_id and a2.week_number = al.week_number and a2.alert_level = 2),
               'resolvidaEm', al.resolved_at,
               'feitaEm', (select coalesce(rv.registered_on, (rv.created_at at time zone 'America/Sao_Paulo')::date) from app.life_home_visits rv where rv.id = al.resolved_visit_id),
               'responsavel', coalesce((select coalesce(rp.preferred_name, rp.full_name) from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
                                         where a.journey_id = j.id order by (a.ended_at is null) desc, a.assigned_at desc limit 1), '')) x
        from app.life_home_visit_alerts al join app.life_home_journeys j on j.id = al.journey_id join app.people p on p.id = j.person_id
       where al.church_id = p_church_id and al.alert_level = 1 and (al.expected_until between v_de and v_ate or al.resolved_at is null)
         and private.v39_lv_pode_ver(p_church_id, j.id)
      union all
      select jsonb_build_object('journeyId', j.id, 'personId', j.person_id, 'pessoa', coalesce(p.preferred_name, p.full_name, ''),
               'gcId', j.source_growth_group_id, 'semana', (pv->>'semana')::int, 'previstaFim', pv->>'fim', 'avisoLider', null,
               'avisoSupervisor', null, 'resolvidaEm', null, 'feitaEm', null,
               'responsavel', coalesce((select coalesce(rp.preferred_name, rp.full_name) from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
                                         where a.journey_id = j.id and a.ended_at is null order by a.assigned_at desc limit 1), ''))
        from app.life_home_journeys j join app.people p on p.id = j.person_id
        cross join lateral (select private.v39_lv_prevista(j.id) pv) q
       where j.church_id = p_church_id and j.status in ('in_progress', 'paused') and (pv->>'atrasada')::boolean
         and not exists (select 1 from app.life_home_visit_alerts al where al.journey_id = j.id and al.week_number = (pv->>'semana')::int and al.alert_level = 1)
         and private.v39_lv_pode_ver(p_church_id, j.id)) z;
    return private.v39_lgpd_mascarar(jsonb_build_object('de', v_de, 'ate', v_ate, 'visitas', v_vis, 'naoExecutadas', v_nao,
      'resumo', jsonb_build_object(
        'visitas', jsonb_array_length(v_vis),
        'noLocal', (select count(*) from jsonb_array_elements(v_vis) e where e->>'local' = 'no_local'),
        'foraDoLocal', (select count(*) from jsonb_array_elements(v_vis) e where e->>'local' = 'fora_do_local'),
        'gpsImpreciso', (select count(*) from jsonb_array_elements(v_vis) e where e->>'local' = 'gps_impreciso'),
        'semGps', (select count(*) from jsonb_array_elements(v_vis) e where e->>'local' = 'sem_gps'),
        'semReferencia', (select count(*) from jsonb_array_elements(v_vis) e where e->>'local' = 'sem_referencia'),
        'dataDiferente', (select count(*) from jsonb_array_elements(v_vis) e where e->'inconsistencias' ? 'data_diferente'),
        'semConferencia', (select count(*) from jsonb_array_elements(v_vis) e where e->'inconsistencias' ? 'sem_conferencia'),
        'naoExecutadas', jsonb_array_length(v_nao))));   /* mesmo mascaramento LGPD da leitura do Lar de Vida */
  end $f$;

  /* ---------- 7. aviso de visita não executada (job) ---------- */
  create or replace function private.v39_lv_avisar() returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    r record; v_pv jsonb; v_fim date; v_sem int; v_hoje date := private.v39_lv_hoje(); v_gc uuid; v_id uuid; v_p uuid; v_n int;
    v_nome text; v_resp text; v_l1 int := 0; v_l2 int := 0; v_err int := 0; v_txt text;
  begin
    for r in
      select j.id, j.church_id, j.person_id, j.source_growth_group_id, coalesce(st.supervisor_alert_days_late, 7) dsup
        from app.life_home_journeys j left join app.life_home_settings st on st.church_id = j.church_id and st.is_active
       where j.status = 'in_progress'
    loop
      begin
        v_pv := private.v39_lv_prevista(r.id);
        continue when v_pv is null or not (v_pv->>'atrasada')::boolean;
        v_fim := (v_pv->>'fim')::date; v_sem := (v_pv->>'semana')::int;
        v_gc := coalesce(r.source_growth_group_id, (select m.growth_group_id from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                           where m.person_id = r.person_id and g.church_id = r.church_id and m.status = 'active' and m.ended_at is null
                           order by m.started_at desc nulls last limit 1));
        select coalesce(preferred_name, full_name) into v_nome from app.people where id = r.person_id;
        select coalesce(rp.preferred_name, rp.full_name) into v_resp from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
         where a.journey_id = r.id and a.ended_at is null order by a.assigned_at desc limit 1;
        v_txt := 'A visita ' || v_sem || ' do Lar de Vida a ' || coalesce(v_nome, 'uma casa') || ' (com ' || coalesce(v_resp, 'sem responsável')
                 || ') estava prevista até ' || to_char(v_fim, 'DD/MM') || ' e não foi registrada.';
        /* nível 1: líder e co-líder do GC */
        v_id := null;
        insert into app.life_home_visit_alerts (church_id, journey_id, week_number, alert_level, expected_until)
        values (r.church_id, r.id, v_sem, 1, v_fim) on conflict (journey_id, week_number, alert_level) do nothing returning id into v_id;
        if v_id is not null then
          v_n := 0;
          for v_p in select distinct m.person_id from app.growth_group_memberships m
                      where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')
          loop
            v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_atraso', 'Lar de Vida: visita não executada', v_txt,
                                            'life_home_journey', r.id, jsonb_build_object('semana', v_sem, 'previstaFim', v_fim, 'nivel', 1), 'high');
          end loop;
          update app.life_home_visit_alerts set notified_count = v_n where id = v_id;
          v_l1 := v_l1 + 1;
        end if;
        /* nível 2: supervisor do setor, depois de N dias de atraso */
        if v_hoje - v_fim >= r.dsup then
          v_id := null;
          insert into app.life_home_visit_alerts (church_id, journey_id, week_number, alert_level, expected_until)
          values (r.church_id, r.id, v_sem, 2, v_fim) on conflict (journey_id, week_number, alert_level) do nothing returning id into v_id;
          if v_id is not null then
            v_n := 0;
            for v_p in select distinct ss.person_id from app.growth_groups g
                         join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active'
                         join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
                        where g.id = v_gc
            loop
              v_n := v_n + private.v39_notify(r.church_id, v_p, 'lar_de_vida_atraso', 'Lar de Vida: visita atrasada há ' || (v_hoje - v_fim) || ' dias',
                                              v_txt || ' O líder do GC já foi avisado.', 'life_home_journey', r.id,
                                              jsonb_build_object('semana', v_sem, 'previstaFim', v_fim, 'nivel', 2), 'high');
            end loop;
            update app.life_home_visit_alerts set notified_count = v_n where id = v_id;
            v_l2 := v_l2 + 1;
          end if;
        end if;
      exception when others then v_err := v_err + 1; raise warning '[LV_VISITA_1] jornada %: %', r.id, sqlerrm;
      end;
    end loop;
    return jsonb_build_object('lideres', v_l1, 'supervisores', v_l2, 'erros', v_err);
  end $f$;

  /* ---------- 8. leitura do Lar de Vida (LV_PERM_1 mantido) + prevista, combinado e conferência das visitas ---------- */
  create or replace function private.v39_list_life_home__d5raw(p_church_id uuid)
  returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'personId', j.person_id,
        'lvStatus', case
            when j.status in ('waiting_assignment','assigned') then 'pendente'
            when j.status in ('in_progress','paused') then 'acompanhando'
            when j.status = 'cancelled' and j.close_reason = 'Deixou de aceitar visita' then ''
            else 'encerrado' end,
        'lvDiscipuloId', coalesce(app.v39_lv_person_user(a.responsible_person_id)::text, ''),
        'lvDiscipuloNome', coalesce(rp.preferred_name, rp.full_name, ''),
        'lvInicio', coalesce(j.started_at::text, a.started_at::text, ''),
        'lvLiberadoPor', coalesce((select coalesce(lp.preferred_name, lp.full_name) from app.people lp
                                    where lp.id = app.v39_lv_user_person(a.assigned_by_user_account_id)), ''),
        'lvResultado', case when j.status in ('completed','refused','cancelled','released') then coalesce(j.close_reason, '') else '' end,
        'lvObsFinal', coalesce(j.final_notes, ''),
        'lvEncerradoEm', coalesce((j.closed_at at time zone 'America/Sao_Paulo')::date::text, ''),
        'lvVisitas', coalesce((
          select jsonb_agg(private.v39_lv_visita_json(v) order by v.week_number)
          from app.life_home_visits v where v.journey_id = j.id and v.status in ('completed','missed')), '[]'::jsonb),
        'lvPrevista', private.v39_lv_prevista(j.id),
        'lvCombinado', case when j.agreed_at is not null or j.preferred_weekday is not null then jsonb_build_object(
            'data', j.agreed_next_date, 'hora', to_char(j.agreed_next_time, 'HH24:MI'), 'diaSemana', j.preferred_weekday,
            'horaSemanal', to_char(j.preferred_time_start, 'HH24:MI'), 'obs', j.agreed_note, 'em', j.agreed_at) end))
      from (select distinct on (person_id) * from app.life_home_journeys
             where church_id = p_church_id order by person_id, created_at desc) j
      left join lateral (select * from app.life_home_assignments x where x.journey_id = j.id
                          order by (x.ended_at is null) desc, x.assigned_at desc limit 1) a on true
      left join app.people rp on rp.id = a.responsible_person_id where private.v39_lv_pode_ver(p_church_id, j.id)), '[]'::jsonb); /* LV_PERM_1 */
  end $f$;

  /* ---------- 9. v39_save_life_home: liberar, trocar e encerrar como antes; visitas só pela RPC nova ---------- */
  create or replace function app.v39_save_life_home(p_church_id uuid, p_person jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor  uuid := app.current_user_account_id();
    v_pid    uuid := nullif(p_person->>'id','')::uuid;
    v_gc     uuid := nullif(p_person->>'gcId','')::uuid;
    v_st     text := coalesce(p_person->>'lvStatus','');
    v_aceita boolean := p_person->>'aceitaVisita' = 'Sim';
    v_admin  boolean; v_lider boolean; v_resp boolean := false;
    v_j app.life_home_journeys%rowtype; v_a app.life_home_assignments%rowtype; v_v app.life_home_visits%rowtype;
    v_resp_pid uuid; v_inicio date := nullif(p_person->>'lvInicio','')::date;
    v_vis jsonb; v_status text; v_old text; v_res text; v_fim text; v_ign integer := 0;
  begin
    if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
    if v_pid is null or not exists (select 1 from app.church_people where church_id = p_church_id and person_id = v_pid) then
      perform app.raise_domain_error('PERSON_NOT_IN_CHURCH','Pessoa nao vinculada a igreja');
    end if;
    v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor']) or private.v39_lv_supervisor_can(p_church_id, v_pid); /* JORNADA_1: supervisor so no setor */
    v_lider := v_gc is not null and private.has_active_gc_membership(v_gc, array['leader','co_leader']);

    select * into v_j from app.life_home_journeys
     where church_id = p_church_id and person_id = v_pid and status in ('waiting_assignment','assigned','in_progress','paused')
     order by created_at desc limit 1 for update;
    if v_j.id is not null then
      select * into v_a from app.life_home_assignments where journey_id = v_j.id and ended_at is null
         and status in ('pending','active','paused') order by assigned_at desc limit 1;
      v_resp := v_a.id is not null and v_a.responsible_person_id = app.v39_lv_user_person(v_actor);
    end if;

    /* 1. deixou de aceitar visita antes de começar: cancela a fila */
    if v_st = '' then
      if v_j.id is not null and v_j.status in ('waiting_assignment','assigned')
         and not exists (select 1 from app.life_home_visits where journey_id = v_j.id) then
        update app.life_home_journeys set status = 'cancelled', closed_at = now(), close_reason = 'Deixou de aceitar visita',
               updated_by_user_account_id = v_actor where id = v_j.id;
        insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
        values (v_j.id, 'cancelled', v_j.status, 'cancelled', v_actor, 'Deixou de aceitar visita', '{}');
      end if;
      return jsonb_build_object('ok', true, 'lvStatus', '');
    end if;

    /* 2. cria a jornada se ainda não existe */
    if v_j.id is null then
      if v_st = 'encerrado' and jsonb_array_length(coalesce(p_person->'lvVisitas','[]'::jsonb)) = 0 then
        return jsonb_build_object('ok', true, 'lvStatus', 'encerrado', 'ignorado', true);
      end if;
      if not v_aceita and v_st = 'pendente' then return jsonb_build_object('ok', true, 'lvStatus', ''); end if;
      insert into app.life_home_journeys (church_id, person_id, source_type, source_growth_group_id, accepts_home_visit, status,
                                          started_at, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_pid, 'direct', v_gc, true,
              case when v_st = 'pendente' then 'waiting_assignment' else 'in_progress' end,
              case when v_st = 'pendente' then null else coalesce(v_inicio, current_date) end, v_actor, v_actor)
      returning * into v_j;
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
      values (v_j.id, 'created', null, v_j.status, v_actor, 'Lar de Vida pelo app', '{}');
    end if;
    if v_st = 'pendente' then return jsonb_build_object('ok', true, 'lvStatus', 'pendente', 'journeyId', v_j.id); end if;

    /* 3. responsável (liberar / trocar discípulo) */
    v_resp_pid := app.v39_lv_user_person(nullif(p_person->>'lvDiscipuloId','')::uuid);
    if v_resp_pid is not null and (v_a.id is null or v_a.responsible_person_id <> v_resp_pid) then
      if not (v_admin or v_lider) then
        perform app.raise_domain_error('PERMISSION_DENIED','Somente supervisor, pastor ou o lider do GC libera o Lar de Vida');
      end if;
      if v_a.id is not null then
        update app.life_home_assignments set status = 'ended', ended_at = current_date, end_reason = 'Responsavel alterado',
               ended_by_user_account_id = v_actor where id = v_a.id;
      end if;
      insert into app.life_home_assignments (journey_id, responsible_person_id, status, started_at, assignment_reason, assigned_by_user_account_id)
      values (v_j.id, v_resp_pid, 'active', coalesce(v_inicio, current_date), 'Liberado pelo app', v_actor) returning * into v_a;
      v_old := v_j.status;
      update app.life_home_journeys set status = case when status in ('waiting_assignment','assigned','paused') then 'in_progress' else status end,
             started_at = coalesce(started_at, v_inicio, current_date), updated_by_user_account_id = v_actor
       where id = v_j.id returning * into v_j;
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
      values (v_j.id, 'assigned', v_old, v_j.status, v_actor, 'Liberado pelo app', jsonb_build_object('responsible_person_id', v_resp_pid, 'assignment_id', v_a.id));
      v_resp := v_resp_pid = app.v39_lv_user_person(v_actor);
    end if;

    if not (v_admin or v_lider or v_resp) then
      perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao para registrar visitas desta casa');
    end if;

    /* 4. visitas: LV_VISITA_1 - visita nova só por app.v39_lv_registrar_visita (data e local conferidos no banco).
          Aqui só a observação de visita já registrada, sem mudar data nem situação. Visita nova enviada por aqui é ignorada. */
    if v_a.id is not null then
      for v_vis in select * from jsonb_array_elements(coalesce(p_person->'lvVisitas','[]'::jsonb)) loop
        continue when nullif(v_vis->>'sem','') is null;
        v_status := case when v_vis->>'realizada' = 'Sim' then 'completed' else 'missed' end;
        select * into v_v from app.life_home_visits where journey_id = v_j.id and week_number = (v_vis->>'sem')::smallint
           and status <> 'cancelled' order by created_at desc limit 1;
        if v_v.id is null or v_v.status is distinct from v_status then
          v_ign := v_ign + 1;
        elsif v_v.notes is distinct from nullif(v_vis->>'obs','') then
          insert into app.life_home_visit_history (visit_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
          values (v_v.id, 'corrected', v_v.status, v_v.status, v_actor, 'Observacao atualizada pelo app', '{}');
          update app.life_home_visits set notes = nullif(v_vis->>'obs',''), updated_by_user_account_id = v_actor where id = v_v.id;
        end if;
      end loop;
    end if;

    /* 5. encerramento */
    if v_st = 'encerrado' then
      v_res := coalesce(nullif(p_person->>'lvResultado',''), 'Encerrado');
      v_fim := case v_res when 'Desistiu' then 'refused' when 'Mudou-se' then 'cancelled' else 'completed' end;
      v_old := v_j.status;
      update app.life_home_journeys set status = v_fim, closed_at = coalesce(closed_at, now()), close_reason = v_res,
             final_notes = nullif(p_person->>'lvObsFinal',''), updated_by_user_account_id = v_actor where id = v_j.id;
      if v_a.id is not null then
        update app.life_home_assignments set status = 'ended', ended_at = current_date, end_reason = 'Acompanhamento encerrado',
               ended_by_user_account_id = v_actor where id = v_a.id and ended_at is null;
      end if;
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
      values (v_j.id, v_fim, v_old, v_fim, v_actor, v_res, '{}');
      update app.life_home_visit_alerts set resolved_at = now() where journey_id = v_j.id and resolved_at is null;
    end if;
    return jsonb_build_object('ok', true, 'lvStatus', v_st, 'journeyId', v_j.id, 'visitasIgnoradas', v_ign);
  exception
    when unique_violation then perform app.raise_domain_error('LIFE_HOME_CONFLICT','Conflito no Lar de Vida (limite de casas ou registro duplicado)'); return null;
    when check_violation or invalid_text_representation or invalid_datetime_format then
      perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dados do Lar de Vida invalidos: ' || sqlerrm); return null;
  end $f$;

  /* ---------- 10. permissões e job ---------- */
  revoke all on function private.v39_lv_hoje(), private.v39_lv_distancia_m(numeric, numeric, numeric, numeric),
    private.v39_lv_classificar_local(integer, integer, integer), private.v39_lv_prevista(uuid), private.v39_lv_pode_registrar(uuid, uuid),
    private.v39_lv_inconsistencias(app.life_home_visits), private.v39_lv_visita_json(app.life_home_visits), private.v39_lv_avisar()
    from public, anon, authenticated;
  revoke all on function app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_lv_combinar(uuid, uuid, jsonb),
    app.v39_lv_endereco_geo(uuid, uuid), app.v39_lv_relatorio(uuid, date, date) from public, anon;
  grant execute on function app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_lv_combinar(uuid, uuid, jsonb),
    app.v39_lv_endereco_geo(uuid, uuid), app.v39_lv_relatorio(uuid, date, date) to authenticated;
  revoke all on function app.edge_lv_geo_salvar(uuid, numeric, numeric, text) from public, anon, authenticated;
  grant execute on function app.edge_lv_geo_salvar(uuid, numeric, numeric, text) to service_role;

  perform cron.schedule('v39-lv-avisos', '15 * * * *', 'select private.v39_lv_avisar()');
end
$a$;

-- ---------- testes ----------
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_resp text := 'c4a8bdfa-e88c-4391-978a-6cf232116859';   -- auth de quem está com a casa J1
  ua_resp uuid := 'bce36b2c-ccac-4da0-8a89-7948db030463';
  v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';  -- auth do líder do GC
  ua_lider uuid := '2ed784dc-a4d5-4afb-aed7-1fd598932a8c';
  ua_sup uuid := '79ccc1e1-656d-4b0f-acec-25dcd5620b27';    -- supervisor do setor
  v_part text := '724283c0-dce4-486a-a65b-bc088ed3f076';   -- participante do GC, sem casa
  j1 uuid := '149d6192-eb8e-4773-8e3a-398ddf879390'; p1 uuid := '8ba98b4f-61ff-42c3-8aec-a109ee779579';
  j3 uuid := '3ac448a4-b4f1-4ece-8377-3f61008c0960'; p3 uuid := 'ebed870e-aa2f-4712-bcd9-4834f8247f81';
  e3 uuid := 'fb761b1b-b0d6-480e-afa5-e31cb59404df';     -- endereço vigente da pessoa da J3
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_r text; v_x jsonb; v_res text := ''; v_n integer; v_v record;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create temp table t_lvv1_res (txt text) on commit drop;

  -- T1 estrutura, permissões e job
  if (select gps_radius_m from app.life_home_settings where church_id = v_ch) <> 300
     or (select gps_block_outside from app.life_home_settings where church_id = v_ch) then raise exception 'FALHOU T1 (configuracao padrao)'; end if;
  if has_function_privilege('anon', 'app.v39_lv_registrar_visita(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_registrar_visita(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_relatorio(uuid, date, date)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_lv_geo_salvar(uuid, numeric, numeric, text)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_lv_geo_salvar(uuid, numeric, numeric, text)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_lv_avisar()', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;
  if not exists (select 1 from cron.job where jobname = 'v39-lv-avisos') then raise exception 'FALHOU T1 (job)'; end if;
  v_res := v_res || 'T1 estrutura/grants/job; ';

  -- T2 registro antigo com data futura aparece como inconsistência; depois o teste cancela as visitas antigas da J1
  select private.v39_lv_inconsistencias(v)::text into v_r from app.life_home_visits v where v.journey_id = j1 and v.week_number = 3;
  if v_r not like '%sem_conferencia%' or v_r not like '%data_fora_do_registro%' then raise exception 'FALHOU T2 (legado): %', v_r; end if;
  update app.life_home_visits set status = 'cancelled', cancellation_reason = 'teste LV_VISITA_1' where journey_id = j1 and status <> 'cancelled';
  update app.life_home_journeys set started_at = v_hoje - 2 where id = j1;
  update app.life_home_journeys set started_at = v_hoje - 28 where id = j3;
  v_res := v_res || 'T2 legado com data futura marcado; ';

  -- T3 distância e classificação (raio 300 m + precisão até 100 m)
  v_n := private.v39_lv_distancia_m(-21.6033, -48.3658, -21.5853, -48.3658);
  if v_n not between 1950 and 2050 then raise exception 'FALHOU T3 (distancia %)', v_n; end if;
  if private.v39_lv_classificar_local(250, 20, 300) <> 'no_local' or private.v39_lv_classificar_local(380, 80, 300) <> 'no_local'
     or private.v39_lv_classificar_local(450, 80, 300) <> 'fora_do_local' or private.v39_lv_classificar_local(450, 900, 300) <> 'gps_impreciso'
     or private.v39_lv_classificar_local(null, 10, 300) <> 'sem_referencia' then raise exception 'FALHOU T3 (classificacao)'; end if;
  v_res := v_res || 'T3 distancia/classificacao; ';

  -- T4 computador: data do navegador ignorada (vai a de hoje do banco), sem GPS marcado; quem não tem a casa é recusado
  v_r := pg_temp.g_como(v_part, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, ''{"realizada":"Sim","estava":"Sim"}''::jsonb)::text', v_ch, p1));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU T4 (participante sem a casa): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           '{"realizada":"Sim","estava":"Sim","obs":"conversa boa","data":"2026-12-31","dispositivo":"computador","gpsErro":"computador"}'));
  if v_r like 'X:%' then raise exception 'FALHOU T4 (registro do responsavel): %', v_r; end if;
  select * into v_v from app.life_home_visits where journey_id = j1 and status <> 'cancelled';
  if v_v.week_number <> 1 or v_v.registered_on <> v_hoje or (v_v.performed_at at time zone 'America/Sao_Paulo')::date <> v_hoje
     or v_v.location_status <> 'sem_gps' or v_v.gps_error <> 'computador' or not v_v.verified_by_server or v_v.date_diff_days <> 0
     or v_v.expected_source <> 'prazo' or v_v.recorded_by_user_account_id <> ua_resp then
    raise exception 'FALHOU T4 (visita gravada): % % % % %', v_v.week_number, v_v.registered_on, v_v.location_status, v_v.date_diff_days, v_v.expected_source;
  end if;
  v_res := v_res || 'T4 data do banco (ignora a do navegador), sem GPS marcado, participante recusado; ';

  -- T5 segunda visita no mesmo dia é recusada
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, ''{"realizada":"Sim"}''::jsonb)::text', v_ch, p1));
  if v_r not like 'X:%LV_VISITA_MESMO_DIA%' then raise exception 'FALHOU T5: %', v_r; end if;
  v_res := v_res || 'T5 uma visita por dia; ';

  -- T6 combinar: data passada recusada; data futura vira a prevista; dia semanal; participante sem a casa recusado
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje - 1, 'hora', '19:30')));
  if v_r not like 'X:%LV_DATA_COMBINADA%' then raise exception 'FALHOU T6 (data passada): %', v_r; end if;
  v_r := pg_temp.g_como(v_part, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 2, 'hora', '19:30')));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU T6 (participante): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('diaSemana', extract(dow from v_hoje + 3)::int, 'horaSemanal', '20:00')));
  if v_r like 'X:%' or v_r::jsonb#>>'{lvPrevista,fonte}' <> 'semanal' or (v_r::jsonb#>>'{lvPrevista,ini}')::date <> v_hoje + 3
     or v_r::jsonb#>>'{lvPrevista,hora}' <> '20:00' then raise exception 'FALHOU T6 (semanal): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 2, 'hora', '19:30', 'diaSemana', extract(dow from v_hoje + 3)::int, 'horaSemanal', '20:00', 'obs', 'combinado com a familia')));
  if v_r like 'X:%' or v_r::jsonb#>>'{lvPrevista,fonte}' <> 'combinado' or (v_r::jsonb#>>'{lvPrevista,ini}')::date <> v_hoje + 2
     or v_r::jsonb#>>'{lvPrevista,hora}' <> '19:30' then raise exception 'FALHOU T6 (combinado): %', v_r; end if;
  if not exists (select 1 from app.life_home_journey_history where journey_id = j1 and action = 'corrected' and metadata->>'tipo' = 'combinado') then raise exception 'FALHOU T6 (historico)'; end if;
  v_res := v_res || 'T6 combinar (passado recusado, semanal, data marcada); ';

  -- T7 leitura: prevista, combinado e conferência na tela de quem tem a casa
  v_r := pg_temp.g_como(v_resp, format('select x::text from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x where x->>''personId'' = %L', v_ch, p1));
  if v_r like 'X:%' or v_r = 'OK' then raise exception 'FALHOU T7 (leitura): %', v_r; end if;
  v_x := v_r::jsonb;
  if v_x#>>'{lvPrevista,fonte}' <> 'combinado' or v_x#>>'{lvCombinado,obs}' <> 'combinado com a familia' or jsonb_array_length(v_x->'lvVisitas') <> 1
     or v_x#>>'{lvVisitas,0,local}' <> 'sem_gps' or v_x#>>'{lvVisitas,0,conferida}' <> 'true' or (v_x#>>'{lvVisitas,0,data}')::date <> v_hoje
     or v_x#>>'{lvVisitas,0,realizada}' <> 'Sim' or v_x#>>'{lvVisitas,0,estava}' <> 'Sim' then raise exception 'FALHOU T7: %', left(v_r, 400); end if;
  v_r := pg_temp.g_como(v_part, format('select count(*)::text from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x where x->>''personId'' = %L', v_ch, p1));
  if v_r <> '0' then raise exception 'FALHOU T7 (LV_PERM_1 mantido): %', v_r; end if;
  v_res := v_res || 'T7 leitura com prevista/combinado/conferencia e LV_PERM_1 mantido; ';

  -- T8 caminho antigo (v39_save_life_home): visita nova ignorada, data não muda, só a observação
  v_r := pg_temp.g_como(v_resp, format('select app.v39_save_life_home(%L::uuid, %L::jsonb)::text', v_ch, jsonb_build_object(
           'id', p1, 'gcId', v_gc, 'lvStatus', 'acompanhando', 'lvDiscipuloId', ua_resp, 'lvVisitas', jsonb_build_array(
             jsonb_build_object('sem', 1, 'data', '2026-12-31', 'realizada', 'Sim', 'estava', 'Sim', 'obs', 'obs corrigida'),
             jsonb_build_object('sem', 2, 'data', '2026-12-31', 'realizada', 'Sim', 'estava', 'Sim', 'obs', 'visita adiantada')))));
  if v_r like 'X:%' or (v_r::jsonb->>'visitasIgnoradas')::int <> 1 then raise exception 'FALHOU T8 (save antigo): %', v_r; end if;
  select * into v_v from app.life_home_visits where journey_id = j1 and status <> 'cancelled' and week_number = 1;
  if v_v.notes <> 'obs corrigida' or (v_v.performed_at at time zone 'America/Sao_Paulo')::date <> v_hoje
     or exists (select 1 from app.life_home_visits where journey_id = j1 and status <> 'cancelled' and week_number = 2) then
    raise exception 'FALHOU T8 (visita): % %', v_v.notes, v_v.performed_at;
  end if;
  v_res := v_res || 'T8 caminho antigo nao cria visita nem muda data; ';

  -- T9 geocodificação: só a Edge grava; uma vez só
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_endereco_geo(%L::uuid, %L::uuid)::text', v_ch, p3));
  if v_r like 'X:%' or v_r::jsonb->>'enderecoId' <> e3::text or (v_r::jsonb->>'tentar')::boolean is not true then raise exception 'FALHOU T9 (endereco): %', v_r; end if;
  v_r := pg_temp.g_como(v_part, format('select app.v39_lv_endereco_geo(%L::uuid, %L::uuid)::text', v_ch, p3));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU T9 (participante): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.edge_lv_geo_salvar(%L::uuid, -21.6033, -48.3658, ''osm:endereco'')::text', e3));
  if v_r not like 'X:%permission denied%' then raise exception 'FALHOU T9 (navegador gravando coordenada): %', v_r; end if;
  if not app.edge_lv_geo_salvar(e3, -21.6033, -48.3658, 'osm:endereco') then raise exception 'FALHOU T9 (Edge grava)'; end if;
  if app.edge_lv_geo_salvar(e3, -21.0, -48.0, 'osm:endereco') then raise exception 'FALHOU T9 (sobrescreveu)'; end if;
  v_res := v_res || 'T9 coordenada da casa so pela Edge, uma vez; ';

  -- T10 aviso de não executada: líder (nível 1) e supervisor (nível 2, 21 dias de atraso); sem repetir
  perform private.v39_lv_avisar();
  select count(*) into v_n from app.notifications where source_id = j3 and notification_type = 'lar_de_vida_atraso' and user_account_id = ua_lider;
  if v_n <> 1 then raise exception 'FALHOU T10 (lider: %)', v_n; end if;
  select count(*) into v_n from app.notifications where source_id = j3 and notification_type = 'lar_de_vida_atraso' and user_account_id = ua_sup;
  if v_n <> 1 then raise exception 'FALHOU T10 (supervisor: %)', v_n; end if;
  if exists (select 1 from app.life_home_visit_alerts where journey_id = j1) then raise exception 'FALHOU T10 (J1 em dia avisada)'; end if;
  perform private.v39_lv_avisar();
  select count(*) into v_n from app.notifications where source_id = j3 and notification_type = 'lar_de_vida_atraso';
  if v_n <> 2 then raise exception 'FALHOU T10 (repetiu: %)', v_n; end if;
  v_res := v_res || 'T10 aviso ao lider e ao supervisor, sem repetir; ';

  -- T11 visita atrasada pelo líder: sem motivo da data recusa; GPS a 2 km sem motivo recusa; com os motivos grava "fora do local"
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p3,
           '{"realizada":"Sim","estava":"Sim","dispositivo":"celular","gps":{"lat":-21.5853,"lng":-48.3658,"precisao":15}}'));
  if v_r not like 'X:%LV_MOTIVO_DATA%' then raise exception 'FALHOU T11 (sem motivo da data): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p3,
           '{"realizada":"Sim","estava":"Sim","motivoData":"familia viajou","dispositivo":"celular","gps":{"lat":-21.5853,"lng":-48.3658,"precisao":15}}'));
  if v_r not like 'X:%LV_MOTIVO_LOCAL%' then raise exception 'FALHOU T11 (sem motivo do local): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p3,
           '{"realizada":"Sim","estava":"Sim","motivoData":"familia viajou","motivoLocal":"encontro na praca perto da casa","dispositivo":"celular","gps":{"lat":-21.5853,"lng":-48.3658,"precisao":15}}'));
  if v_r like 'X:%' then raise exception 'FALHOU T11 (registro): %', v_r; end if;
  select * into v_v from app.life_home_visits where journey_id = j3 and status <> 'cancelled';
  if v_v.location_status <> 'fora_do_local' or v_v.location_distance_m not between 1950 and 2050 or v_v.location_accuracy_m <> 15
     or v_v.location_radius_m <> 300 or v_v.location_ref_source <> 'osm:endereco' or v_v.date_diff_days <> 21 or v_v.date_diff_reason <> 'familia viajou' then
    raise exception 'FALHOU T11 (visita): % % % %', v_v.location_status, v_v.location_distance_m, v_v.date_diff_days, v_v.location_radius_m;
  end if;
  if exists (select 1 from app.life_home_visit_alerts where journey_id = j3 and resolved_at is null) then raise exception 'FALHOU T11 (aviso nao resolvido)'; end if;
  v_res := v_res || 'T11 motivo da data e do local obrigatorios, fora do local gravado com distancia/precisao, aviso resolvido; ';

  -- T12 relatório: líder vê visitas, inconsistências e não executadas; participante não vê nada
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_relatorio(%L::uuid, %L::date, %L::date)::text', v_ch, v_hoje - 40, v_hoje));
  if v_r like 'X:%' then raise exception 'FALHOU T12 (relatorio): %', v_r; end if;
  v_x := v_r::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_x->'visitas') e where e->>'personId' = p3::text
                   and e->'inconsistencias' ? 'fora_do_local' and e->'inconsistencias' ? 'data_diferente')
     or not exists (select 1 from jsonb_array_elements(v_x->'visitas') e where e->>'personId' = p1::text and e->'inconsistencias' ? 'sem_gps')
     or not exists (select 1 from jsonb_array_elements(v_x->'naoExecutadas') e where e->>'personId' = p3::text and e->>'resolvidaEm' is not null
                      and e->>'avisoSupervisor' is not null)
     or (v_x#>>'{resumo,foraDoLocal}')::int < 1 then raise exception 'FALHOU T12 (conteudo): %', left(v_r, 600); end if;
  v_r := pg_temp.g_como(v_part, format('select (app.v39_lv_relatorio(%L::uuid, %L::date, %L::date)->''resumo'')::text', v_ch, v_hoje - 40, v_hoje));
  if v_r like 'X:%' or (v_r::jsonb->>'visitas')::int <> 0 or (v_r::jsonb->>'naoExecutadas')::int <> 0 then raise exception 'FALHOU T12 (participante): %', v_r; end if;
  v_res := v_res || 'T12 relatorio por acesso; ';

  insert into t_lvv1_res values (v_res);
end
$t$;

-- ---------- LV_VISITA_1_reverter (mesmo bloco do arquivo de reverter) ----------
do $r$
declare v_def text;
begin
  if to_regclass('private.lvvisita1_backup') is null then
    raise exception 'LV_VISITA_1 REVERTER ABORTADO: LV_VISITA_1 nao esta aplicado';
  end if;
  if exists (select 1 from cron.job where jobname = 'v39-lv-avisos') then perform cron.unschedule('v39-lv-avisos'); end if;

  select def into v_def from private.lvvisita1_backup where fn = 'app.v39_save_life_home';
  execute v_def;
  select def into v_def from private.lvvisita1_backup where fn = 'private.v39_list_life_home__d5raw';
  execute v_def;

  drop function app.v39_lv_registrar_visita(uuid, uuid, jsonb);
  drop function app.v39_lv_combinar(uuid, uuid, jsonb);
  drop function app.v39_lv_endereco_geo(uuid, uuid);
  drop function app.edge_lv_geo_salvar(uuid, numeric, numeric, text);
  drop function app.v39_lv_relatorio(uuid, date, date);
  drop function private.v39_lv_avisar();
  drop function private.v39_lv_visita_json(app.life_home_visits);
  drop function private.v39_lv_inconsistencias(app.life_home_visits);
  drop function private.v39_lv_pode_registrar(uuid, uuid);
  drop function private.v39_lv_prevista(uuid);
  drop function private.v39_lv_classificar_local(integer, integer, integer);
  drop function private.v39_lv_distancia_m(numeric, numeric, numeric, numeric);
  drop function private.v39_lv_hoje();

  alter table app.life_home_visit_alerts rename to life_home_visit_alerts_revertido;
  alter table private.lvvisita1_backup rename to lvvisita1_backup_revertido;
end
$r$;

do $z$
declare v_res text;
begin
  select txt into v_res from t_lvv1_res;
  if to_regprocedure('app.v39_lv_registrar_visita(uuid, uuid, jsonb)') is not null or to_regprocedure('private.v39_lv_prevista(uuid)') is not null
     or to_regclass('app.life_home_visit_alerts') is not null or to_regclass('app.life_home_visit_alerts_revertido') is null
     or exists (select 1 from cron.job where jobname = 'v39-lv-avisos') then raise exception 'FALHOU T13 (objetos)'; end if;
  if pg_get_functiondef('app.v39_save_life_home(uuid, jsonb)'::regprocedure) <> (select def from private.lvvisita1_backup_revertido where fn = 'app.v39_save_life_home')
     or pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure) <> (select def from private.lvvisita1_backup_revertido where fn = 'private.v39_list_life_home__d5raw')
  then raise exception 'FALHOU T13 (funcoes nao voltaram)'; end if;
  raise exception 'TESTE LV_VISITA_1 CONCLUIDO (nada foi gravado): % T13 reverter volta como era', v_res;
end
$z$;
rollback;
