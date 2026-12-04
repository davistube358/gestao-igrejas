-- =====================================================================
-- LV_VISITA_2 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Roda o LV_VISITA_2_aplicar (mesmo bloco), testa com os usuários reais da igreja de Matão, roda o LV_VISITA_2_reverter
--   (mesmo bloco), confere que voltou como era e desfaz tudo.
-- Resultado esperado: ERROR: P0001: TESTE LV_VISITA_2 CONCLUIDO (nada foi gravado): T1 ... T9 reverter volta como era
-- =====================================================================
begin;
-- ---------- LV_VISITA_2_aplicar (mesmo bloco do arquivo de aplicar) ----------
do $a$
begin
  if to_regclass('private.lvvisita2_backup') is not null then
    raise exception 'LV_VISITA_2 ABORTADO: ja aplicado (private.lvvisita2_backup existe)';
  end if;
  if to_regclass('private.lvvisita1_backup') is null or to_regprocedure('app.v39_lv_registrar_visita(uuid, uuid, jsonb)') is null then
    raise exception 'LV_VISITA_2 ABORTADO: aplique o LV_VISITA_1 antes';
  end if;

  create table private.lvvisita2_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvvisita2_backup from public, anon, authenticated;
  insert into private.lvvisita2_backup (fn, def) values
    ('private.v39_lv_prevista(uuid)', pg_get_functiondef('private.v39_lv_prevista(uuid)'::regprocedure)),
    ('private.v39_lv_inconsistencias(app.life_home_visits)', pg_get_functiondef('private.v39_lv_inconsistencias(app.life_home_visits)'::regprocedure)),
    ('private.v39_lv_visita_json(app.life_home_visits)', pg_get_functiondef('private.v39_lv_visita_json(app.life_home_visits)'::regprocedure)),
    ('app.v39_lv_registrar_visita(uuid, uuid, jsonb)', pg_get_functiondef('app.v39_lv_registrar_visita(uuid, uuid, jsonb)'::regprocedure)),
    ('app.v39_lv_combinar(uuid, uuid, jsonb)', pg_get_functiondef('app.v39_lv_combinar(uuid, uuid, jsonb)'::regprocedure)),
    ('app.v39_lv_relatorio(uuid, date, date)', pg_get_functiondef('app.v39_lv_relatorio(uuid, date, date)'::regprocedure));

  /* ---------- 1. estrutura ---------- */
  alter table app.life_home_settings
    add column agreed_max_days smallint not null default 7,
    add column time_tolerance_minutes smallint not null default 120,
    add constraint life_home_settings_agreed_max_days_check check (agreed_max_days between 1 and 30),
    add constraint life_home_settings_time_tolerance_check check (time_tolerance_minutes between 15 and 720);
  comment on column app.life_home_settings.agreed_max_days is 'LV_VISITA_2: a data combinada com a familia vai ate N dias depois da ultima visita (na 1a, do inicio); prazo vencido: ate amanha';
  comment on column app.life_home_settings.time_tolerance_minutes is 'LV_VISITA_2: diferenca (min) entre o horario do registro e o previsto acima da qual a visita fica marcada "horario diferente" (so marca)';

  alter table app.life_home_visits
    add column expected_time time without time zone,
    add column time_diff_minutes integer,
    add column time_tolerance_minutes smallint,
    add column agreed_note text,
    add column agreed_at timestamptz;
  comment on column app.life_home_visits.expected_time is 'LV_VISITA_2: horario previsto (combinado ou semanal) no momento do registro';
  comment on column app.life_home_visits.time_diff_minutes is 'LV_VISITA_2: minutos entre o registro e o horario previsto (positivo = depois)';
  comment on column app.life_home_visits.agreed_note is 'LV_VISITA_2: observacao do combinado que valia para esta visita (historico do combinado)';

  /* ---------- 2. funções ---------- */
  create or replace function private.v39_lv_prevista(p_journey_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_j app.life_home_journeys%rowtype; v_a app.life_home_assignments%rowtype; s record;
    v_n integer; v_ult_data date; v_ult_em timestamptz; v_base date; v_ini date; v_fim date; v_hora time; v_fonte text; v_d date; v_lim date;
  begin
    select * into v_j from app.life_home_journeys where id = p_journey_id;
    if v_j.id is null or v_j.status not in ('in_progress', 'paused') then return null; end if;
    select * into v_a from app.life_home_assignments where journey_id = v_j.id and ended_at is null
       and status in ('pending', 'active', 'paused') order by assigned_at desc limit 1;
    if v_a.id is null then return null; end if;
    select coalesce(max_weeks, 7) mw, coalesce(minimum_days_between_visits, 7) mind, coalesce(late_after_days, 7) late, coalesce(agreed_max_days, 7) amax into s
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
    /* LV_VISITA_2: data combinada até N dias depois da última visita (na 1ª, do início); se esse prazo já passou, até amanhã */
    v_lim := v_base + coalesce(s.amax, 7);
    if v_lim < private.v39_lv_hoje() then v_lim := private.v39_lv_hoje() + 1; end if;
    return jsonb_build_object('ini', v_ini, 'fim', v_fim, 'hora', to_char(v_hora, 'HH24:MI'), 'fonte', v_fonte,
                              'semana', v_n + 1, 'base', v_base, 'atrasada', private.v39_lv_hoje() > v_fim, 'combinarAte', v_lim);
  end $f$;

  /* Quem registra visita e combina o encontro: o mesmo de v39_save_life_home (master/pastor, supervisor do setor,
     líder/co-líder do GC da pessoa ou da jornada, ou quem está com a casa). */

  create or replace function private.v39_lv_inconsistencias(v app.life_home_visits) returns text[]
  language sql stable set search_path to 'pg_catalog' as $f$
    select case when v.status = 'cancelled' then array[]::text[]
      when v.verified_by_server then array_remove(array[
             case when v.location_status in ('fora_do_local', 'gps_impreciso', 'sem_gps') then v.location_status end,
             case when coalesce(v.date_diff_days, 0) <> 0 then 'data_diferente' end,
             case when coalesce(v.date_diff_days, 0) = 0 and v.time_diff_minutes is not null
                       and abs(v.time_diff_minutes) > coalesce(v.time_tolerance_minutes, 120) then 'horario_diferente' end], null)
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
      'horaPrevista', to_char(v.expected_time, 'HH24:MI'),
      'horaRegistro', to_char(coalesce(v.performed_at, v.created_at) at time zone 'America/Sao_Paulo', 'HH24:MI'),
      'difMinutos', v.time_diff_minutes, 'toleranciaMin', v.time_tolerance_minutes,
      'combinadoObs', v.agreed_note, 'combinadoEm', v.agreed_at,
      'inconsistencias', to_jsonb(private.v39_lv_inconsistencias(v)))
  $f$;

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
    v_cfg record; v_n integer; v_status text; v_hprev time; v_dmin integer; v_tol integer; v_comb boolean;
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
    select coalesce(st.max_weeks, 7) mw, coalesce(st.gps_radius_m, 300) raio, coalesce(st.gps_block_outside, false) bloqueia,
           coalesce(st.time_tolerance_minutes, 120) tol into v_cfg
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
    /* LV_VISITA_2: horário do registro x horário previsto (combinado ou semanal); só marca */
    v_comb := v_prev->>'fonte' = 'combinado';
    v_hprev := nullif(v_prev->>'hora', '')::time;
    if v_real and v_hprev is not null then
      v_dmin := round(extract(epoch from ((now() at time zone 'America/Sao_Paulo')::time - v_hprev)) / 60)::integer;
      v_tol := v_cfg.tol;
    end if;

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
             location_ref_source, location_reason, device_type, gps_error, verified_by_server,
             expected_time, time_diff_minutes, time_tolerance_minutes, agreed_note, agreed_at)
    values (v_j.id, v_a.id, v_n + 1,
            case when v_ini is not null then (v_ini + coalesce((v_prev->>'hora')::time, time '12:00')) at time zone 'America/Sao_Paulo' end,
            case when v_real then now() end, v_status, v_res, v_obs, v_actor, v_actor, v_hoje, v_ini, v_fim, v_prev->>'fonte',
            v_dif, v_mdata, v_local, v_dist, v_acc, v_raio, case when v_dist is not null then v_rsrc end, v_mlocal,
            v_disp, v_gerro, true,
            v_hprev, v_dmin, v_tol, case when v_comb then v_j.agreed_note end, case when v_comb then v_j.agreed_at end)
    returning * into v_v;
    insert into app.life_home_visit_history (visit_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_v.id, 'created', null, v_status, v_actor, coalesce(v_mdata, v_mlocal),
            jsonb_build_object('week_number', v_v.week_number, 'lv_visita_1', true, 'local', v_local, 'distancia', v_dist,
                               'precisao', v_acc, 'difDias', v_dif, 'dispositivo', v_disp,
                               'horaPrevista', v_hprev, 'difMinutos', v_dmin,
                               'combinado', case when v_comb then jsonb_build_object('data', v_j.agreed_next_date, 'hora', v_j.agreed_next_time,
                                                                                  'obs', v_j.agreed_note, 'em', v_j.agreed_at) end));
    update app.life_home_visit_alerts set resolved_at = now(), resolved_visit_id = v_v.id where journey_id = v_j.id and resolved_at is null;
    /* LV_VISITA_2: o combinado desta visita ficou guardado nela; a casa fica livre para combinar a próxima (o padrão semanal continua) */
    update app.life_home_journeys set agreed_next_date = null, agreed_next_time = null, agreed_note = null, agreed_at = null,
           agreed_by_user_account_id = null, updated_by_user_account_id = v_actor
     where id = v_j.id and (agreed_next_date is not null or agreed_next_time is not null or agreed_note is not null or agreed_at is not null);
    select * into v_j from app.life_home_journeys where id = v_j.id;
    return jsonb_build_object('ok', true, 'visita', private.v39_lv_visita_json(v_v), 'lvPrevista', private.v39_lv_prevista(v_j.id),
      'lvCombinado', case when v_j.preferred_weekday is not null then jsonb_build_object('data', null, 'hora', null,
                       'diaSemana', v_j.preferred_weekday, 'horaSemanal', to_char(v_j.preferred_time_start, 'HH24:MI'), 'obs', null, 'em', null) end);
  exception
    when unique_violation then perform app.raise_domain_error('LIFE_HOME_CONFLICT', 'Registro duplicado no Lar de Vida'); return null;
    when check_violation then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dados da visita invalidos: ' || sqlerrm); return null;
  end $f$;

  create or replace function app.v39_lv_combinar(p_church_id uuid, p_person_id uuid, p_dados jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor uuid := app.current_user_account_id(); v_j app.life_home_journeys%rowtype; v_hoje date := private.v39_lv_hoje();
    v_data date; v_hora time; v_dow smallint; v_hsem time; v_max date; v_sem boolean := p_dados ? 'diaSemana'; v_obs text := nullif(left(trim(coalesce(p_dados->>'obs', '')), 500), '');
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
    v_max := coalesce((private.v39_lv_prevista(v_j.id)->>'combinarAte')::date, v_hoje + 7);   /* LV_VISITA_2 */
    if v_data is not null and (v_data < v_hoje or v_data > v_max) then
      perform app.raise_domain_error('LV_DATA_COMBINADA', 'A data combinada precisa ser de hoje ate ' || to_char(v_max, 'DD/MM'),
        jsonb_build_object('hoje', v_hoje, 'ate', v_max));
    end if;
    if v_dow is not null and v_dow not between 0 and 6 then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dia da semana invalido'); end if;
    update app.life_home_journeys set
           agreed_next_date = v_data, agreed_next_time = case when v_data is not null then v_hora end, agreed_note = v_obs,
           agreed_at = clock_timestamp(), agreed_by_user_account_id = v_actor,
           preferred_weekday = case when v_sem then v_dow else preferred_weekday end,
           preferred_time_start = case when v_sem then case when v_dow is not null then v_hsem end else preferred_time_start end,
           preferred_time_end = case when v_sem then case when v_dow is not null and preferred_time_end > v_hsem then preferred_time_end end
                                     else preferred_time_end end,
           updated_by_user_account_id = v_actor
     where id = v_j.id
     returning * into v_j;
    insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_j.id, 'corrected', v_j.status, v_j.status, v_actor, v_obs,
            jsonb_build_object('data', v_data, 'hora', v_hora, 'diaSemana', v_dow, 'horaSemanal', v_hsem, 'tipo', 'combinado', 'lv_visita_1', true));
    return jsonb_build_object('ok', true, 'lvPrevista', private.v39_lv_prevista(v_j.id),
      'lvCombinado', jsonb_build_object('data', v_j.agreed_next_date, 'hora', to_char(v_j.agreed_next_time, 'HH24:MI'), 'diaSemana', v_j.preferred_weekday,
                                        'horaSemanal', to_char(v_j.preferred_time_start, 'HH24:MI'), 'obs', v_j.agreed_note, 'em', v_j.agreed_at));
  end $f$;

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
        'horarioDiferente', (select count(*) from jsonb_array_elements(v_vis) e where e->'inconsistencias' ? 'horario_diferente'),
        'semConferencia', (select count(*) from jsonb_array_elements(v_vis) e where e->'inconsistencias' ? 'sem_conferencia'),
        'naoExecutadas', jsonb_array_length(v_nao))));   /* mesmo mascaramento LGPD da leitura do Lar de Vida */
  end $f$;

  revoke all on function private.v39_lv_prevista(uuid), private.v39_lv_inconsistencias(app.life_home_visits),
    private.v39_lv_visita_json(app.life_home_visits) from public, anon, authenticated;
  revoke all on function app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_lv_combinar(uuid, uuid, jsonb),
    app.v39_lv_relatorio(uuid, date, date) from public, anon;
  grant execute on function app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_lv_combinar(uuid, uuid, jsonb),
    app.v39_lv_relatorio(uuid, date, date) to authenticated;
end
$a$;

-- ---------- testes ----------
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_resp text := 'c4a8bdfa-e88c-4391-978a-6cf232116859';   -- auth de quem está com a casa J1
  v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';  -- auth do líder do GC
  j1 uuid := '149d6192-eb8e-4773-8e3a-398ddf879390'; p1 uuid := '8ba98b4f-61ff-42c3-8aec-a109ee779579';
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_amanha_dow smallint := extract(dow from (now() at time zone 'America/Sao_Paulo')::date + 1)::smallint;
  v_hcomb text := to_char((now() at time zone 'America/Sao_Paulo') - interval '3 hours', 'HH24:MI');
  v_r text; v_x jsonb; v_res text := ''; v_v app.life_home_visits%rowtype; v_j app.life_home_journeys%rowtype;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 200); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create temp table t_lvv2_res (txt text) on commit drop;

  -- preparo: J1 sem visitas, começou há 3 dias, sem combinado, padrão semanal = amanhã 20:00
  update app.life_home_visits set status = 'cancelled', cancellation_reason = 'teste LV_VISITA_2' where journey_id = j1 and status <> 'cancelled';
  update app.life_home_journeys set started_at = v_hoje - 3, agreed_next_date = null, agreed_next_time = null, agreed_note = null, agreed_at = null,
         preferred_weekday = v_amanha_dow, preferred_time_start = time '20:00', preferred_time_end = null where id = j1;

  -- T1 estrutura e grants
  if (select agreed_max_days from app.life_home_settings where church_id = v_ch) <> 7
     or (select time_tolerance_minutes from app.life_home_settings where church_id = v_ch) <> 120 then raise exception 'FALHOU T1 (padroes)'; end if;
  if has_function_privilege('anon', 'app.v39_lv_combinar(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_combinar(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_registrar_visita(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_relatorio(uuid, date, date)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_lv_prevista(uuid)', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;
  v_res := v_res || 'T1 estrutura/grants; ';

  -- T2 1ª visita: combinar até 7 dias depois do início
  v_x := private.v39_lv_prevista(j1);
  if (v_x->>'combinarAte')::date <> v_hoje + 4 or v_x->>'fonte' <> 'semanal' then raise exception 'FALHOU T2: %', v_x; end if;
  v_res := v_res || 'T2 limite = inicio + 7; ';

  -- T3 combinar: depois do limite recusa; dentro aceita sem mexer no padrão semanal; editar o combinado antes da visita
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 5, 'hora', '19:00', 'obs', 'longe demais')));
  if v_r not like 'X:%' then raise exception 'FALHOU T3 (aceitou depois do limite): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 4, 'hora', '19:00', 'obs', 'primeiro combinado')));
  if v_r like 'X:%' or (v_r::jsonb#>>'{lvCombinado,diaSemana}')::int <> v_amanha_dow or v_r::jsonb#>>'{lvCombinado,horaSemanal}' <> '20:00'
     or v_r::jsonb#>>'{lvPrevista,fonte}' <> 'combinado' then raise exception 'FALHOU T3 (combinar dentro): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje, 'hora', v_hcomb, 'obs', 'editado', 'diaSemana', v_amanha_dow, 'horaSemanal', '20:00')));
  if v_r like 'X:%' or (v_r::jsonb#>>'{lvPrevista,ini}')::date <> v_hoje or v_r::jsonb#>>'{lvCombinado,obs}' <> 'editado'
     or v_r::jsonb#>>'{lvCombinado,horaSemanal}' <> '20:00' then raise exception 'FALHOU T3 (editar): %', v_r; end if;
  v_res := v_res || 'T3 combinar com limite e edicao antes da visita; ';

  -- T4 registrar (computador): o combinado vai para a visita, horário 3 h diferente só marca
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           '{"realizada":"Sim","estava":"Sim","dispositivo":"computador","obs":"visita boa"}'));
  if v_r like 'X:%' then raise exception 'FALHOU T4 (registrar): %', v_r; end if;
  select * into v_v from app.life_home_visits where journey_id = j1 and status <> 'cancelled' order by created_at desc limit 1;
  if v_v.expected_source <> 'combinado' or to_char(v_v.expected_time, 'HH24:MI') <> v_hcomb or abs(v_v.time_diff_minutes) <= 120
     or v_v.time_tolerance_minutes <> 120 or v_v.agreed_note <> 'editado' or v_v.agreed_at is null
     or not (private.v39_lv_inconsistencias(v_v) @> array['horario_diferente']) then
    raise exception 'FALHOU T4 (visita): fonte % hora % dif % tol % obs %', v_v.expected_source, v_v.expected_time, v_v.time_diff_minutes,
      v_v.time_tolerance_minutes, v_v.agreed_note;
  end if;
  if not exists (select 1 from app.life_home_visit_history where visit_id = v_v.id and metadata#>>'{combinado,obs}' = 'editado') then
    raise exception 'FALHOU T4 (historico da visita)';
  end if;
  v_res := v_res || 'T4 combinado guardado na visita, horario diferente marcado; ';

  -- T5 depois da visita: casa livre para combinar a próxima, padrão semanal mantido, limite = hoje + 7
  select * into v_j from app.life_home_journeys where id = j1;
  if v_j.agreed_next_date is not null or v_j.agreed_note is not null or v_j.agreed_at is not null
     or v_j.preferred_weekday <> v_amanha_dow or v_j.preferred_time_start <> time '20:00' then raise exception 'FALHOU T5 (casa)'; end if;
  if v_r::jsonb#>>'{lvCombinado,data}' is not null or v_r::jsonb#>>'{lvCombinado,horaSemanal}' <> '20:00' then raise exception 'FALHOU T5 (retorno): %', v_r; end if;
  v_x := private.v39_lv_prevista(j1);
  if v_x->>'fonte' <> 'semanal' or (v_x->>'ini')::date <> v_hoje + 1 or (v_x->>'combinarAte')::date <> v_hoje + 7 then raise exception 'FALHOU T5 (prevista): %', v_x; end if;
  v_res := v_res || 'T5 combinado limpo e semanal mantido; ';

  -- T6 próximo combinado: até 7 dias depois da visita
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 8, 'hora', '19:00')));
  if v_r not like 'X:%' then raise exception 'FALHOU T6 (aceitou 8 dias): %', v_r; end if;
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_combinar(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('data', v_hoje + 7, 'hora', '19:00', 'obs', 'proxima')));
  if v_r like 'X:%' or (v_r::jsonb#>>'{lvPrevista,ini}')::date <> v_hoje + 7 then raise exception 'FALHOU T6 (7 dias): %', v_r; end if;
  v_res := v_res || 'T6 proximo combinado ate 7 dias; ';

  -- T7 líder: ao abrir a casa vê o combinado, o horário e as diferenças; relatório conta horário diferente
  v_r := pg_temp.g_como(v_lider, format('select x::text from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x where x->>''personId'' = %L', v_ch, p1));
  if v_r like 'X:%' or v_r = 'OK' then raise exception 'FALHOU T7 (leitura do lider): %', v_r; end if;
  v_x := v_r::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_x->'lvVisitas') e where e->>'combinadoObs' = 'editado' and e->>'horaPrevista' = v_hcomb
                   and e->>'horaRegistro' is not null and e->'inconsistencias' ? 'horario_diferente') then
    raise exception 'FALHOU T7 (casa): %', left(v_r, 600);
  end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_relatorio(%L::uuid, %L::date, %L::date)::text', v_ch, v_hoje - 40, v_hoje));
  if v_r like 'X:%' or (v_r::jsonb#>>'{resumo,horarioDiferente}')::int < 1 then raise exception 'FALHOU T7 (relatorio): %', left(v_r, 400); end if;
  v_res := v_res || 'T7 lider ve combinado/horario/diferencas e relatorio conta; ';

  -- T8 tolerância configurável: com 300 min a mesma visita não fica marcada
  update app.life_home_visits set time_tolerance_minutes = 300 where id = v_v.id;
  select * into v_v from app.life_home_visits where id = v_v.id;
  if abs(v_v.time_diff_minutes) <= 300 and private.v39_lv_inconsistencias(v_v) @> array['horario_diferente'] then raise exception 'FALHOU T8'; end if;
  v_res := v_res || 'T8 tolerancia por igreja; ';

  insert into t_lvv2_res values (v_res);
end
$t$;

-- ---------- LV_VISITA_2_reverter (mesmo bloco do arquivo de reverter) ----------
do $r$
declare r record;
begin
  if to_regclass('private.lvvisita2_backup') is null then
    raise exception 'LV_VISITA_2 REVERTER ABORTADO: LV_VISITA_2 nao esta aplicado';
  end if;
  for r in select fn, def from private.lvvisita2_backup loop
    execute r.def;
  end loop;
  alter table private.lvvisita2_backup rename to lvvisita2_backup_revertido;
end
$r$;

do $z$
declare v_res text;
begin
  select txt into v_res from t_lvv2_res;
  if exists (select 1 from private.lvvisita2_backup_revertido b where pg_get_functiondef(b.fn::regprocedure) <> b.def) then
    raise exception 'FALHOU T9 (funcoes nao voltaram)';
  end if;
  raise exception 'TESTE LV_VISITA_2 CONCLUIDO (nada foi gravado): % T9 reverter volta como era', v_res;
end
$z$;
rollback;
