-- =====================================================================
-- LV_DECISAO_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Roda o LV_DECISAO_1_aplicar (mesmo bloco), testa com os usuários reais da igreja de teste, roda o reverter
--   (mesmo bloco), confere que voltou como era e desfaz tudo.
-- Resultado esperado: ERROR: P0001: TESTE LV_DECISAO_1 CONCLUIDO (nada foi gravado): T1 ... T9 reverter volta como era
-- =====================================================================
begin;
-- ---------- LV_DECISAO_1_aplicar (mesmo bloco do arquivo de aplicar) ----------
do $a$
begin
  if to_regclass('private.lvdecisao1_backup') is not null then
    raise exception 'LV_DECISAO_1 ABORTADO: ja aplicado (private.lvdecisao1_backup existe)';
  end if;
  if to_regclass('private.lvvisita2_backup') is null then
    raise exception 'LV_DECISAO_1 ABORTADO: aplique o LV_VISITA_2 antes';
  end if;

  create table private.lvdecisao1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvdecisao1_backup from public, anon, authenticated;
  insert into private.lvdecisao1_backup (fn, def) values
    ('private.v39_lv_prevista(uuid)', pg_get_functiondef('private.v39_lv_prevista(uuid)'::regprocedure)),
    ('app.v39_lv_registrar_visita(uuid, uuid, jsonb)', pg_get_functiondef('app.v39_lv_registrar_visita(uuid, uuid, jsonb)'::regprocedure)),
    ('private.v39_lv_avisar()', pg_get_functiondef('private.v39_lv_avisar()'::regprocedure)),
    ('private.v39_list_life_home__d5raw(uuid)', pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure)),
    ('app.v39_save_life_home(uuid, jsonb)', pg_get_functiondef('app.v39_save_life_home(uuid, jsonb)'::regprocedure));

  /* ---------- 1. estrutura ---------- */
  alter table app.life_home_journeys
    add column concluded_at timestamptz,
    add column concluded_by_user_account_id uuid references app.user_accounts(id),
    add column conclusion_suggestion text,
    add column conclusion_note text,
    add column decision_notified_at timestamptz,
    add column decided_at timestamptz,
    add column decided_by_user_account_id uuid references app.user_accounts(id),
    add column decision_stage text,
    add constraint life_home_journeys_conclusion_suggestion_check
      check (conclusion_suggestion is null or conclusion_suggestion in ('Ficou', 'Não ficou', 'Mudou-se', 'Desistiu'));
  comment on column app.life_home_journeys.concluded_at is 'LV_DECISAO_1: visitas concluidas (discipulo, ou o job no fim do periodo); a casa aguarda a decisao do lider';
  comment on column app.life_home_journeys.conclusion_suggestion is 'LV_DECISAO_1: sugestao do discipulo ao concluir (o lider decide)';
  comment on column app.life_home_journeys.decision_stage is 'LV_DECISAO_1: etapa da jornada escolhida pelo lider quando a pessoa ficou';

  /* ---------- 2. funções ---------- */

  /* resumo da conclusao para a tela */
  create or replace function private.v39_lv_conclusao_json(p_journey_id uuid) returns jsonb
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select case when j.concluded_at is not null then jsonb_build_object(
      'em', j.concluded_at, 'data', (j.concluded_at at time zone 'America/Sao_Paulo')::date,
      'por', (select coalesce(pp.preferred_name, pp.full_name) from app.people pp where pp.id = app.v39_lv_user_person(j.concluded_by_user_account_id)),
      'automatico', j.concluded_by_user_account_id is null, 'sugestao', j.conclusion_suggestion, 'obs', j.conclusion_note,
      'avisadoEm', j.decision_notified_at,
      'pendente', j.status in ('in_progress', 'paused'),
      'decididoEm', j.decided_at,
      'decididoPor', (select coalesce(pp.preferred_name, pp.full_name) from app.people pp where pp.id = app.v39_lv_user_person(j.decided_by_user_account_id))) end
      from app.life_home_journeys j where j.id = p_journey_id
  $f$;

  /* avisa o lider e o co-lider do GC (sem lider no GC: o supervisor do setor) que e hora de decidir o proximo passo */
  create or replace function private.v39_lv_avisar_decisao(p_journey_id uuid) returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_j app.life_home_journeys%rowtype; v_gc uuid; v_nome text; v_resp text; v_txt text; v_p uuid; v_n integer := 0; v_sug text;
  begin
    select * into v_j from app.life_home_journeys where id = p_journey_id;
    if v_j.id is null or v_j.concluded_at is null or v_j.status not in ('in_progress', 'paused') then return 0; end if;
    v_gc := coalesce(v_j.source_growth_group_id, (select m.growth_group_id from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                       where m.person_id = v_j.person_id and g.church_id = v_j.church_id and m.status = 'active' and m.ended_at is null
                       order by m.started_at desc nulls last limit 1));
    select coalesce(preferred_name, full_name) into v_nome from app.people where id = v_j.person_id;
    select coalesce(rp.preferred_name, rp.full_name) into v_resp from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
     where a.journey_id = v_j.id order by (a.ended_at is null) desc, a.assigned_at desc limit 1;
    v_sug := case v_j.conclusion_suggestion when 'Ficou' then 'ficar no GC/igreja' when 'Não ficou' then 'não ficou'
               when 'Mudou-se' then 'mudou-se' when 'Desistiu' then 'pediu para não receber mais visitas' end;
    v_txt := 'As visitas do Lar de Vida a ' || coalesce(v_nome, 'uma casa') || ' (com ' || coalesce(v_resp, 'sem responsável') || ') terminaram'
             || case when v_j.concluded_by_user_account_id is null and v_j.conclusion_note is not null then ' (' || v_j.conclusion_note || ')' else '' end || '.'
             || case when v_sug is not null then ' Sugestão do discípulo: ' || v_sug || '.' else '' end
             || ' Abra o Lar de Vida do GC e decida o próximo passo da jornada.';
    for v_p in select distinct m.person_id from app.growth_group_memberships m
                where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')
    loop
      v_n := v_n + private.v39_notify(v_j.church_id, v_p, 'lar_de_vida_decisao', 'Lar de Vida concluído: decida o próximo passo', v_txt,
                                      'life_home_journey', v_j.id, jsonb_build_object('sugestao', v_j.conclusion_suggestion), 'high');
    end loop;
    if v_n = 0 then
      for v_p in select distinct ss.person_id from app.growth_groups g
                   join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active'
                   join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
                  where g.id = v_gc
      loop
        v_n := v_n + private.v39_notify(v_j.church_id, v_p, 'lar_de_vida_decisao', 'Lar de Vida concluído: decida o próximo passo',
                                        v_txt || ' O GC não tem líder ativo no app.', 'life_home_journey', v_j.id,
                                        jsonb_build_object('sugestao', v_j.conclusion_suggestion), 'high');
      end loop;
    end if;
    update app.life_home_journeys set decision_notified_at = clock_timestamp() where id = v_j.id;
    return v_n;
  end $f$;

  /* conclui as visitas (discipulo, ou o job no fim do periodo com p_actor nulo) e avisa quem decide */
  create or replace function private.v39_lv_concluir_int(p_journey_id uuid, p_actor uuid, p_sugestao text, p_obs text) returns boolean
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_j app.life_home_journeys%rowtype;
  begin
    update app.life_home_journeys set concluded_at = clock_timestamp(), concluded_by_user_account_id = p_actor,
           conclusion_suggestion = p_sugestao, conclusion_note = p_obs,
           updated_by_user_account_id = coalesce(p_actor, updated_by_user_account_id)
     where id = p_journey_id and concluded_at is null and status in ('in_progress', 'paused')
    returning * into v_j;
    if v_j.id is null then return false; end if;
    insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_j.id, 'corrected', v_j.status, v_j.status, p_actor, coalesce(p_obs, p_sugestao, 'Visitas concluidas'),
            jsonb_build_object('tipo', 'concluido', 'sugestao', p_sugestao, 'automatico', p_actor is null, 'lv_decisao_1', true));
    update app.life_home_visit_alerts set resolved_at = now() where journey_id = v_j.id and resolved_at is null;
    perform private.v39_lv_avisar_decisao(v_j.id);
    return true;
  end $f$;

  create or replace function private.v39_lv_prevista(p_journey_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_j app.life_home_journeys%rowtype; v_a app.life_home_assignments%rowtype; s record;
    v_n integer; v_ult_data date; v_ult_em timestamptz; v_base date; v_ini date; v_fim date; v_hora time; v_fonte text; v_d date; v_lim date;
  begin
    select * into v_j from app.life_home_journeys where id = p_journey_id;
    if v_j.id is null or v_j.status not in ('in_progress', 'paused') then return null; end if;
    if v_j.concluded_at is not null then return null; end if;   /* LV_DECISAO_1: visitas concluidas, aguardando a decisao do lider */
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
    if v_j.concluded_at is not null then   /* LV_DECISAO_1 */
      perform app.raise_domain_error('LV_CONCLUIDO', 'As visitas desta casa ja foram concluidas. Agora o lider do GC decide o proximo passo.');
    end if;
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

  create or replace function private.v39_lv_avisar() returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    r record; v_pv jsonb; v_fim date; v_sem int; v_hoje date := private.v39_lv_hoje(); v_gc uuid; v_id uuid; v_p uuid; v_n int;
    v_nome text; v_resp text; v_l1 int := 0; v_l2 int := 0; v_err int := 0; v_txt text; v_dec int := 0;
  begin
    for r in
      select j.id, j.church_id, j.person_id, j.source_growth_group_id, coalesce(st.supervisor_alert_days_late, 7) dsup,
             j.concluded_at, j.decision_notified_at, j.started_at, coalesce(st.max_weeks, 7) mw,
             (select count(*) from app.life_home_visits v where v.journey_id = j.id and v.status <> 'cancelled') nvis
        from app.life_home_journeys j left join app.life_home_settings st on st.church_id = j.church_id and st.is_active
       where j.status = 'in_progress'
    loop
      begin
        /* LV_DECISAO_1: terminou o periodo (todas as visitas ou o prazo de N semanas) -> conclui e avisa o lider para decidir */
        if r.concluded_at is null and (r.nvis >= r.mw or (r.started_at is not null and v_hoje > r.started_at + r.mw * 7)) then
          perform private.v39_lv_concluir_int(r.id, null, null,
            case when r.nvis >= r.mw then 'Todas as visitas registradas' else 'Prazo do Lar de Vida terminou (' || r.nvis || ' de ' || r.mw || ' visitas)' end);
          v_dec := v_dec + 1; continue;
        end if;
        if r.concluded_at is not null then
          if r.decision_notified_at is null then perform private.v39_lv_avisar_decisao(r.id); v_dec := v_dec + 1; end if;
          continue;
        end if;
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
    return jsonb_build_object('lideres', v_l1, 'supervisores', v_l2, 'decisoes', v_dec, 'erros', v_err);
  end $f$;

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
        'lvConclusao', private.v39_lv_conclusao_json(j.id),   /* LV_DECISAO_1 */
        'lvEtapaDecidida', coalesce(j.decision_stage, ''),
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

    /* 5. encerramento. LV_DECISAO_1: quem decide e o lider do GC (ou supervisor/pastor); o discipulo (inclusive app antigo) so conclui as visitas */
    if v_st = 'encerrado' and not (v_admin or v_lider) then
      perform private.v39_lv_concluir_int(v_j.id, v_actor,
        case when p_person->>'lvResultado' in ('Ficou', 'Não ficou', 'Mudou-se', 'Desistiu') then p_person->>'lvResultado' end,
        nullif(left(trim(coalesce(p_person->>'lvObsFinal', '')), 1000), ''));
      return jsonb_build_object('ok', true, 'lvStatus', 'acompanhando', 'journeyId', v_j.id, 'visitasIgnoradas', v_ign, 'concluido', true);
    end if;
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

  /* discipulo (quem pode registrar visitas) conclui as visitas com sugestao e observacao; o lider recebe o aviso */
  create or replace function app.v39_lv_concluir(p_church_id uuid, p_person_id uuid, p_dados jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor uuid := app.current_user_account_id(); v_j app.life_home_journeys%rowtype;
    v_sug text := case when p_dados->>'sugestao' in ('Ficou', 'Não ficou', 'Mudou-se', 'Desistiu') then p_dados->>'sugestao' end;
    v_obs text := nullif(left(trim(coalesce(p_dados->>'obs', '')), 1000), '');
  begin
    if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_j from app.life_home_journeys where church_id = p_church_id and person_id = p_person_id
       and status in ('in_progress', 'paused') order by created_at desc limit 1 for update;
    if v_j.id is null then perform app.raise_domain_error('LV_SEM_ACOMPANHAMENTO', 'Esta casa nao esta em acompanhamento'); end if;
    if not private.v39_lv_pode_registrar(p_church_id, v_j.id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para concluir as visitas desta casa');
    end if;
    perform private.v39_lv_concluir_int(v_j.id, v_actor, v_sug, v_obs);
    return jsonb_build_object('ok', true, 'lvConclusao', private.v39_lv_conclusao_json(v_j.id), 'lvPrevista', null);
  end $f$;

  /* lider do GC (ou supervisor do setor, pastor, master) decide o proximo passo: Ficou (etapa da jornada; visitante passa a Ativo),
     Nao ficou, Mudou-se ou Desistiu (com motivo). Fecha o Lar de Vida e grava tudo no historico. */
  create or replace function app.v39_lv_decidir(p_church_id uuid, p_person_id uuid, p_dados jsonb)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare
    v_actor uuid := app.current_user_account_id(); v_j app.life_home_journeys%rowtype; v_cp app.church_people%rowtype;
    v_res text := p_dados->>'resultado'; v_etapa text := nullif(trim(coalesce(p_dados->>'etapa', '')), '');
    v_obs text := nullif(left(trim(coalesce(p_dados->>'obs', '')), 1000), ''); v_fim text; v_novo text; v_ok boolean;
  begin
    if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_j from app.life_home_journeys where church_id = p_church_id and person_id = p_person_id
       and status in ('in_progress', 'paused') order by created_at desc limit 1 for update;
    if v_j.id is null then perform app.raise_domain_error('LV_SEM_ACOMPANHAMENTO', 'Esta casa nao esta em acompanhamento'); end if;
    v_ok := private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
         or private.v39_lv_supervisor_can(p_church_id, p_person_id)
         or (v_j.source_growth_group_id is not null and private.has_active_gc_membership(v_j.source_growth_group_id, array['leader', 'co_leader']))
         or exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id and g.church_id = p_church_id
                     where m.person_id = p_person_id and m.status = 'active' and m.ended_at is null
                       and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']));
    if not v_ok then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o lider do GC, o supervisor ou o pastor decide o proximo passo'); end if;
    if v_res is null or v_res not in ('Ficou', 'Não ficou', 'Mudou-se', 'Desistiu') then
      perform app.raise_domain_error('LIFE_HOME_INVALID', 'Escolha o resultado do Lar de Vida');
    end if;
    if v_res = 'Ficou' then
      if v_etapa is null or not coalesce(private.v39_journey_cfg(p_church_id)->'etapas', '[]'::jsonb) ? v_etapa then
        perform app.raise_domain_error('LV_ETAPA_INVALIDA', 'Escolha a etapa da jornada', jsonb_build_object('etapa', v_etapa));
      end if;
    else
      v_etapa := null;
      if v_obs is null then perform app.raise_domain_error('LV_MOTIVO', 'Informe o motivo'); end if;
    end if;
    select * into v_cp from app.church_people where church_id = p_church_id and person_id = p_person_id for update;
    if v_cp.id is null then perform app.raise_domain_error('PERSON_NOT_IN_CHURCH', 'Pessoa nao vinculada a igreja'); end if;
    v_novo := v_cp.status;
    if v_res = 'Ficou' then
      v_novo := case when v_cp.status = 'visiting' then 'active' else v_cp.status end;
      update app.church_people set status = v_novo, journey_stage = v_etapa where id = v_cp.id;
    end if;
    v_fim := case v_res when 'Desistiu' then 'refused' when 'Mudou-se' then 'cancelled' else 'completed' end;
    update app.life_home_journeys set status = v_fim, closed_at = coalesce(closed_at, now()), close_reason = v_res, final_notes = v_obs,
           concluded_at = coalesce(concluded_at, clock_timestamp()), decided_at = clock_timestamp(), decided_by_user_account_id = v_actor,
           decision_stage = v_etapa, updated_by_user_account_id = v_actor
     where id = v_j.id;
    update app.life_home_assignments set status = 'ended', ended_at = current_date, end_reason = 'Lar de Vida encerrado pelo lider',
           ended_by_user_account_id = v_actor where journey_id = v_j.id and ended_at is null;
    update app.life_home_visit_alerts set resolved_at = now() where journey_id = v_j.id and resolved_at is null;
    update app.notifications set status = 'read', read_at = coalesce(read_at, now())
     where source_type = 'life_home_journey' and source_id = v_j.id and notification_type = 'lar_de_vida_decisao' and status = 'unread';
    insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_j.id, v_fim, v_j.status, v_fim, v_actor, coalesce(v_obs, v_res),
            jsonb_build_object('tipo', 'decisao', 'resultado', v_res, 'etapa', v_etapa, 'etapaAnterior', v_cp.journey_stage,
                               'statusAnterior', v_cp.status, 'statusNovo', v_novo, 'sugestao', v_j.conclusion_suggestion, 'lv_decisao_1', true));
    return jsonb_build_object('ok', true, 'lvStatus', 'encerrado', 'lvResultado', v_res, 'lvObsFinal', coalesce(v_obs, ''),
      'lvEncerradoEm', private.v39_lv_hoje(), 'lvEtapaDecidida', coalesce(v_etapa, ''),
      'status', case v_novo when 'active' then 'Ativo' when 'visiting' then 'Em visita' else v_novo end, 'jornada', v_etapa,
      'lvConclusao', private.v39_lv_conclusao_json(v_j.id));
  exception
    when check_violation then perform app.raise_domain_error('LIFE_HOME_INVALID', 'Dados invalidos: ' || sqlerrm); return null;
  end $f$;

  revoke all on function private.v39_lv_conclusao_json(uuid), private.v39_lv_avisar_decisao(uuid),
    private.v39_lv_concluir_int(uuid, uuid, text, text), private.v39_lv_prevista(uuid), private.v39_lv_avisar(),
    private.v39_list_life_home__d5raw(uuid) from public, anon, authenticated;
  revoke all on function app.v39_lv_concluir(uuid, uuid, jsonb), app.v39_lv_decidir(uuid, uuid, jsonb),
    app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_save_life_home(uuid, jsonb) from public, anon;
  grant execute on function app.v39_lv_concluir(uuid, uuid, jsonb), app.v39_lv_decidir(uuid, uuid, jsonb),
    app.v39_lv_registrar_visita(uuid, uuid, jsonb), app.v39_save_life_home(uuid, jsonb) to authenticated;
end
$a$;

-- ---------- testes ----------
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_resp text := 'c4a8bdfa-e88c-4391-978a-6cf232116859';   -- auth de quem está com a casa J1 (participante do GC)
  v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';  -- auth do líder do GC
  v_part text := '724283c0-dce4-486a-a65b-bc088ed3f076';   -- participante do GC, sem casa
  j1 uuid := '149d6192-eb8e-4773-8e3a-398ddf879390'; p1 uuid := '8ba98b4f-61ff-42c3-8aec-a109ee779579';
  j3 uuid := '3ac448a4-b4f1-4ece-8377-3f61008c0960';
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_etapa text; v_r text; v_x jsonb; v_res text := ''; v_n integer; v_j app.life_home_journeys%rowtype; v_cp app.church_people%rowtype;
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
  create temp table t_dec1_res (txt text) on commit drop;
  v_etapa := private.v39_journey_cfg(v_ch)->>'promovido';
  -- preparo: a pessoa da J1 como visitante, para ver a passagem para Ativo
  update app.church_people set status = 'visiting', journey_stage = private.v39_journey_cfg(v_ch)->>'visitante' where church_id = v_ch and person_id = p1;

  -- T1 estrutura e grants
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'life_home_journeys' and column_name = 'decision_stage') then
    raise exception 'FALHOU T1 (colunas)'; end if;
  if has_function_privilege('anon', 'app.v39_lv_decidir(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_decidir(uuid, uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_lv_concluir(uuid, uuid, jsonb)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_lv_concluir_int(uuid, uuid, text, text)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_lv_avisar_decisao(uuid)', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;
  v_res := v_res || 'T1 estrutura/grants; ';

  -- T2 discípulo "encerrando" pelo caminho antigo (app em cache): vira conclusão, a situação da pessoa não muda; líder avisado
  v_r := pg_temp.g_como(v_resp, format('select app.v39_save_life_home(%L::uuid, %L::jsonb)::text', v_ch, jsonb_build_object(
           'id', p1, 'gcId', v_gc, 'lvStatus', 'encerrado', 'lvResultado', 'Ficou', 'lvObsFinal', 'familia receptiva', 'lvDiscipuloId', '', 'lvVisitas', '[]'::jsonb)));
  if v_r like 'X:%' or v_r::jsonb->>'concluido' <> 'true' then raise exception 'FALHOU T2 (caminho antigo): %', v_r; end if;
  select * into v_j from app.life_home_journeys where id = j1;
  select * into v_cp from app.church_people where church_id = v_ch and person_id = p1;
  if v_j.status <> 'in_progress' or v_j.concluded_at is null or v_j.conclusion_suggestion <> 'Ficou' or v_j.conclusion_note <> 'familia receptiva'
     or v_j.decision_notified_at is null or v_cp.status <> 'visiting' then raise exception 'FALHOU T2 (estado): % % %', v_j.status, v_j.conclusion_suggestion, v_cp.status; end if;
  select count(*) into v_n from app.notifications where source_id = j1 and notification_type = 'lar_de_vida_decisao' and status = 'unread';
  if v_n < 1 then raise exception 'FALHOU T2 (aviso ao lider)'; end if;
  if private.v39_lv_prevista(j1) is not null then raise exception 'FALHOU T2 (prevista deveria sumir)'; end if;
  -- concluir de novo pela RPC nova: não duplica nem troca a sugestão
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_concluir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1, '{"sugestao":"Não ficou","obs":"outra"}'));
  if v_r like 'X:%' or v_r::jsonb#>>'{lvConclusao,sugestao}' <> 'Ficou' or v_r::jsonb#>>'{lvConclusao,pendente}' <> 'true' then raise exception 'FALHOU T2 (concluir de novo): %', v_r; end if;
  if (select count(*) from app.notifications where source_id = j1 and notification_type = 'lar_de_vida_decisao') <> v_n then raise exception 'FALHOU T2 (aviso duplicado)'; end if;
  v_res := v_res || 'T2 discipulo conclui (app antigo vira conclusao), lider avisado, sem duplicar; ';

  -- T3 casa concluída não recebe visita
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_registrar_visita(%L::uuid, %L::uuid, ''{"realizada":"Sim","dispositivo":"computador"}''::jsonb)::text', v_ch, p1));
  if v_r not like 'X:LV_CONCLUIDO%' and v_r not like 'X:%concluidas%' then raise exception 'FALHOU T3: %', v_r; end if;
  v_res := v_res || 'T3 visita recusada depois de concluir; ';

  -- T4 leitura do líder mostra a conclusão pendente
  v_r := pg_temp.g_como(v_lider, format('select x::text from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x where x->>''personId'' = %L', v_ch, p1));
  if v_r like 'X:%' or v_r = 'OK' then raise exception 'FALHOU T4 (leitura): %', v_r; end if;
  v_x := v_r::jsonb;
  if v_x->>'lvStatus' <> 'acompanhando' or v_x#>>'{lvConclusao,pendente}' <> 'true' or v_x#>>'{lvConclusao,sugestao}' <> 'Ficou'
     or v_x#>>'{lvConclusao,automatico}' <> 'false' then raise exception 'FALHOU T4: %', left(v_r, 500); end if;
  v_res := v_res || 'T4 lider ve a conclusao pendente; ';

  -- T5 quem não é líder não decide
  v_r := pg_temp.g_como(v_resp, format('select app.v39_lv_decidir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1, jsonb_build_object('resultado', 'Ficou', 'etapa', v_etapa)));
  if v_r not like 'X:%' then raise exception 'FALHOU T5 (discipulo decidiu): %', v_r; end if;
  v_r := pg_temp.g_como(v_part, format('select app.v39_lv_decidir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1, jsonb_build_object('resultado', 'Ficou', 'etapa', v_etapa)));
  if v_r not like 'X:%' then raise exception 'FALHOU T5 (participante decidiu): %', v_r; end if;
  v_res := v_res || 'T5 discipulo e participante nao decidem; ';

  -- T6 validações: Ficou pede etapa válida; os outros pedem motivo
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_decidir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1, '{"resultado":"Ficou","etapa":"Etapa inventada"}'));
  if v_r not like 'X:%' then raise exception 'FALHOU T6 (etapa invalida): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_decidir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1, '{"resultado":"Não ficou"}'));
  if v_r not like 'X:%' then raise exception 'FALHOU T6 (sem motivo): %', v_r; end if;
  v_res := v_res || 'T6 etapa e motivo conferidos; ';

  -- T7 líder decide: ficou, etapa escolhida; visitante passa a Ativo; aviso lido; histórico
  v_r := pg_temp.g_como(v_lider, format('select app.v39_lv_decidir(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, p1,
           jsonb_build_object('resultado', 'Ficou', 'etapa', v_etapa, 'obs', 'vai continuar no GC')));
  if v_r like 'X:%' or v_r::jsonb->>'status' <> 'Ativo' or v_r::jsonb->>'jornada' <> v_etapa or v_r::jsonb->>'lvStatus' <> 'encerrado' then
    raise exception 'FALHOU T7 (retorno): %', v_r; end if;
  select * into v_j from app.life_home_journeys where id = j1;
  select * into v_cp from app.church_people where church_id = v_ch and person_id = p1;
  if v_j.status <> 'completed' or v_j.close_reason <> 'Ficou' or v_j.decision_stage <> v_etapa or v_j.decided_at is null
     or v_cp.status <> 'active' or v_cp.journey_stage <> v_etapa then raise exception 'FALHOU T7 (estado): % % % %', v_j.status, v_j.decision_stage, v_cp.status, v_cp.journey_stage; end if;
  if exists (select 1 from app.notifications where source_id = j1 and notification_type = 'lar_de_vida_decisao' and status = 'unread') then raise exception 'FALHOU T7 (aviso nao lido)'; end if;
  if exists (select 1 from app.life_home_assignments where journey_id = j1 and ended_at is null) then raise exception 'FALHOU T7 (responsavel nao encerrado)'; end if;
  if not exists (select 1 from app.life_home_journey_history where journey_id = j1 and metadata->>'tipo' = 'decisao' and metadata->>'statusAnterior' = 'visiting'
                   and metadata->>'statusNovo' = 'active' and metadata->>'etapa' = v_etapa) then raise exception 'FALHOU T7 (historico)'; end if;
  v_res := v_res || 'T7 lider decide: etapa, visitante -> Ativo, aviso lido, historico; ';

  -- T8 job: prazo terminado conclui sozinho e avisa (sem aviso de atraso de visita)
  update app.life_home_journeys set started_at = v_hoje - 50 where id = j3;
  select count(*) into v_n from app.life_home_visit_alerts where journey_id = j3;
  v_x := private.v39_lv_avisar();
  select * into v_j from app.life_home_journeys where id = j3;
  if v_j.concluded_at is null or v_j.concluded_by_user_account_id is not null or v_j.decision_notified_at is null or v_j.status <> 'in_progress'
     or v_j.conclusion_note not like 'Prazo%' then raise exception 'FALHOU T8 (conclusao automatica): % %', v_x, v_j.conclusion_note; end if;
  if (select count(*) from app.life_home_visit_alerts where journey_id = j3) <> v_n then raise exception 'FALHOU T8 (aviso de atraso criado)'; end if;
  if (private.v39_lv_conclusao_json(j3)->>'automatico')::boolean is not true then raise exception 'FALHOU T8 (json)'; end if;
  v_x := private.v39_lv_avisar();   -- de novo: não reavisa
  if (v_x->>'decisoes')::int <> 0 then raise exception 'FALHOU T8 (reaviso): %', v_x; end if;
  v_res := v_res || 'T8 job conclui no fim do prazo e avisa uma vez; ';

  insert into t_dec1_res values (v_res);
end
$t$;

-- ---------- LV_DECISAO_1_reverter (mesmo bloco do arquivo de reverter) ----------
do $r$
declare r record;
begin
  if to_regclass('private.lvdecisao1_backup') is null then
    raise exception 'LV_DECISAO_1 REVERTER ABORTADO: LV_DECISAO_1 nao esta aplicado';
  end if;
  for r in select fn, def from private.lvdecisao1_backup loop
    execute r.def;
  end loop;
  /* as funcoes novas ficam sem acesso para o app (nada e apagado) */
  revoke all on function app.v39_lv_concluir(uuid, uuid, jsonb), app.v39_lv_decidir(uuid, uuid, jsonb) from authenticated;
  alter table private.lvdecisao1_backup rename to lvdecisao1_backup_revertido;
end
$r$;

do $z$
declare v_res text;
begin
  select txt into v_res from t_dec1_res;
  if exists (select 1 from private.lvdecisao1_backup_revertido b where pg_get_functiondef(b.fn::regprocedure) <> b.def) then
    raise exception 'FALHOU T9 (funcoes nao voltaram)';
  end if;
  raise exception 'TESTE LV_DECISAO_1 CONCLUIDO (nada foi gravado): % T9 reverter volta como era', v_res;
end
$z$;
rollback;
