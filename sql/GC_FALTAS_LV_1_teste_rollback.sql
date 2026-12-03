-- =====================================================================
-- GC_FALTAS_LV_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Chamada aberta até 2h após o início + finalização automática (job a cada 10 min);
--   registro da mensagem de faltas; 21 dias sem presença -> Lar de Vida do discípulo/voluntário do GC com menos casas;
--   justificativa ou retorno (quem enviou, líder ou responsável) encerra; presença no GC encerra.
--   T1 janela; T2 encaminhamento; T3 lista; T4 justificativa; T5 volta + finalização; T6 sem vaga + retorno; T7 grants/job; T8 reverter.
-- =====================================================================
begin;
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';   -- auth do líder do GC
  v_davi text := '724283c0-dce4-486a-a65b-bc088ed3f076';    -- auth do Davi (participante, discípulo, 0 casas)
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735';     -- voluntário sem GC
  p_davi uuid := '8248463c-92f4-462c-bc13-aabd6c16da93';
  ua_davi uuid := 'e22db17d-52e0-4b58-b8ab-ec0053867f6d';
  p_aus uuid := '8d67cc66-b770-415e-973e-2b3c29f1db94';     -- pessoa que falta (Teste Novo Kids)
  p_aus2 uuid := '55a87c5f-4368-42b3-afb5-e3d1f03f255c';    -- segunda pessoa que falta (Teste Supervisor)
  v_m uuid; v_m28 uuid; v_hoje uuid; v_agora uuid; v_r text; v_res text := ''; v_f record; v_j record; v_n integer; v_def text;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 120); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;

  -- histórico: presente há 28 dias; faltas há 21, 14 e 7 dias (presenças reais recentes viram falta só dentro do teste)
  update app.growth_group_attendance a set attendance_status = 'absent', justification = null
    from app.growth_group_meetings m
   where m.id = a.meeting_id and m.growth_group_id = v_gc and a.person_id in (p_aus, p_aus2) and m.meeting_date > current_date - 28;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date - 28, '20:00', 'Teste faltas -28', 'planned') returning id into v_m28;
  insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (v_m28, p_aus, 'present'), (v_m28, p_aus2, 'present');
  for v_n in 1..3 loop
    insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
    values (v_ch, v_gc, current_date - 7 * v_n, '20:00', 'Teste faltas', 'planned') returning id into v_m;
    insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (v_m, p_aus, 'absent'), (v_m, p_aus2, 'absent');
  end loop;

  declare v_con text;
  begin
    if to_regclass('app.gc_absence_followups') is not null then
      raise exception 'GC_FALTAS_LV_1 ABORTADO: ja aplicado (app.gc_absence_followups existe)';
    end if;
    if to_regclass('private.gc_perm1b_backup') is null then
      raise exception 'GC_FALTAS_LV_1 ABORTADO: aplique o GC_PERM_1B antes';
    end if;
  
    create table private.gc_faltas_lv1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.gc_faltas_lv1_backup from public, anon, authenticated;
    insert into private.gc_faltas_lv1_backup (fn, def) values
      ('private.v39_gc_janela', pg_get_functiondef('private.v39_gc_janela(date, time without time zone)'::regprocedure));
  
    /* 1. Chamada aberta de 1h antes até 2h depois do início (antes: 4h). Depois disso o encontro é finalizado
          automaticamente; correção só pelo líder, com motivo, dentro da trava de 24h (regra atual). */
    create or replace function private.v39_gc_janela(p_date date, p_start time without time zone)
    returns boolean language sql stable set search_path to 'pg_catalog' as $f$
      select p_date is not null and p_date = current_date
         and (p_start is null or localtimestamp between (p_date + p_start) - interval '60 minutes' and (p_date + p_start) + interval '120 minutes')
    $f$;   /* GC_FALTAS_LV_1 */
  
    /* 2. Lar de Vida ganha a origem "Faltas no GC" (os valores antigos continuam valendo). */
    select conname into v_con from pg_constraint
     where conrelid = 'app.life_home_journeys'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%source_type = ANY%';
    insert into private.gc_faltas_lv1_backup (fn, def)
    select 'app.life_home_journeys.' || v_con, pg_get_constraintdef(oid) from pg_constraint
     where conrelid = 'app.life_home_journeys'::regclass and conname = v_con;
    execute format('alter table app.life_home_journeys drop constraint %I', v_con);
    alter table app.life_home_journeys add constraint life_home_journeys_source_type_check
      check (source_type = any (array['church_visit','gc_visit','cult','direct','other','gc_absence']));
    alter table app.life_home_journeys add constraint life_home_journeys_gc_absence_gc_check
      check (source_type <> 'gc_absence' or source_growth_group_id is not null);
  
    /* 3. Acompanhamento de faltas: quem enviou a mensagem, retorno/justificativa e encaminhamento ao Lar de Vida. */
    create table app.gc_absence_followups (
      id uuid primary key default gen_random_uuid(),
      church_id uuid not null references app.churches(id),
      growth_group_id uuid not null references app.growth_groups(id),
      person_id uuid not null references app.people(id),
      status text not null default 'contacting',
      first_contact_at timestamptz not null default now(),
      last_contact_at timestamptz not null default now(),
      contact_count integer not null default 1 check (contact_count >= 1),
      contacted_by_user_account_id uuid references app.user_accounts(id),
      life_home_journey_id uuid references app.life_home_journeys(id),
      life_home_created boolean not null default false,
      routed_at timestamptz,
      closed_at timestamptz,
      close_reason text,
      closed_by_user_account_id uuid references app.user_accounts(id),
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now(),
      constraint gc_absence_followups_status_check check (status in ('contacting','life_home','justified','returned')),
      constraint gc_absence_followups_close_check check (
        (status in ('contacting','life_home') and closed_at is null)
        or (status in ('justified','returned') and closed_at is not null and close_reason is not null))
    );
    create unique index gc_absence_followups_open_idx on app.gc_absence_followups (growth_group_id, person_id)
      where status in ('contacting','life_home');
    create index gc_absence_followups_church_idx on app.gc_absence_followups (church_id, status);
    create index gc_absence_followups_journey_idx on app.gc_absence_followups (life_home_journey_id) where life_home_journey_id is not null;
    create trigger gc_absence_followups_set_updated_at before update on app.gc_absence_followups
      for each row execute function app.set_updated_at();
  
    create table app.gc_absence_followup_events (
      id bigint generated always as identity primary key,
      followup_id uuid not null references app.gc_absence_followups(id),
      event_type text not null check (event_type in ('contact_sent','routed','routing_waiting','already_in_life_home','justified','returned')),
      notes text,
      performed_by_user_account_id uuid references app.user_accounts(id),
      occurred_at timestamptz not null default now(),
      metadata jsonb not null default '{}'::jsonb
    );
    create index gc_absence_followup_events_f_idx on app.gc_absence_followup_events (followup_id, occurred_at);
  
    alter table app.gc_absence_followups enable row level security;
    alter table app.gc_absence_followup_events enable row level security;
    revoke all on app.gc_absence_followups, app.gc_absence_followup_events from public, anon, authenticated;
  
    /* Última presença (ou falta justificada) da pessoa no GC. */
    create function private.v39_gc_ref_presenca(p_gc uuid, p_person uuid) returns date
    language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
      select max(m.meeting_date) from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id
       where m.growth_group_id = p_gc and m.status <> 'cancelled' and a.person_id = p_person
         and a.attendance_status in ('present','justified')
    $f$;
  
    /* Quem cuida das faltas do GC: master/pastor ou quem faz a chamada do GC. */
    create function private.v39_gc_falta_pode(p_gc uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select exists (select 1 from app.growth_groups g where g.id = p_gc
                      and (private.has_active_profile_in_church(g.church_id, array['master','pastor'])
                           or private.v39_gc_pode(g.id, 'gcs.attendance.manage')))
    $f$;
  
    /* Avisa líder, co-líder e supervisores (do GC e do setor). */
    create function private.v39_gc_falta_avisar_lideres(p_gc uuid, p_titulo text, p_texto text, p_src uuid, p_meta jsonb)
    returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_g app.growth_groups%rowtype; v_p uuid; v_n integer := 0;
    begin
      select * into v_g from app.growth_groups where id = p_gc;
      for v_p in
        select gm.person_id from app.growth_group_memberships gm
         where gm.growth_group_id = p_gc and gm.status = 'active' and gm.ended_at is null and gm.role_type in ('leader','co_leader','supervisor')
        union
        select s.person_id from app.growth_group_sector_supervisors s
         where v_g.sector_id is not null and s.sector_id = v_g.sector_id and (s.ended_at is null or s.ended_at > current_date)
      loop
        v_n := v_n + private.v39_notify(v_g.church_id, v_p, 'gc_faltas', p_titulo, p_texto, 'gc_absence_followup', p_src, p_meta, 'normal');
      end loop;
      return v_n;
    end $f$;
  
    /* Encerra o Lar de Vida aberto pelo acompanhamento (só o que ele mesmo criou). */
    create function private.v39_gc_falta_fechar_lv(p_followup uuid, p_status text, p_motivo text, p_actor uuid)
    returns void language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_f app.gc_absence_followups%rowtype; v_j app.life_home_journeys%rowtype; v_resp uuid; v_nome text;
    begin
      select * into v_f from app.gc_absence_followups where id = p_followup;
      if v_f.life_home_journey_id is null or not v_f.life_home_created then return; end if;
      select * into v_j from app.life_home_journeys where id = v_f.life_home_journey_id for update;
      if v_j.status not in ('waiting_assignment','assigned','in_progress','paused') then return; end if;
      select a.responsible_person_id into v_resp from app.life_home_assignments a
       where a.journey_id = v_j.id and a.status in ('pending','active','paused') and a.ended_at is null limit 1;
      update app.life_home_assignments set status = 'ended', ended_at = greatest(current_date, coalesce(started_at, current_date)),
             end_reason = p_motivo, ended_by_user_account_id = p_actor
       where journey_id = v_j.id and status in ('pending','active','paused') and ended_at is null;
      update app.life_home_journeys set status = p_status, closed_at = now(), close_reason = p_motivo, updated_by_user_account_id = p_actor
       where id = v_j.id;
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
      values (v_j.id, p_status, v_j.status, p_status, p_actor, p_motivo, jsonb_build_object('origem','gc_absence','followup_id',p_followup));
      if v_resp is not null then
        select coalesce(preferred_name, full_name) into v_nome from app.people where id = v_j.person_id;
        perform private.v39_notify(v_j.church_id, v_resp, 'lar_de_vida', 'Lar de Vida encerrado',
                format('O Lar de Vida de %s foi encerrado: %s', v_nome, p_motivo), 'life_home_journey', v_j.id,
                jsonb_build_object('followup_id', p_followup), 'normal');
      end if;
    end $f$;
  
    /* Depois do contato e de 21 dias sem presença: cria o Lar de Vida para o discípulo/voluntário do GC com menos casas. */
    create function private.v39_gc_falta_encaminhar(p_followup uuid) returns text
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_f app.gc_absence_followups%rowtype; v_ref date; v_dias integer; v_lim integer; v_resp uuid; v_j uuid;
            v_nome text; v_gc text; v_rnome text; v_open app.life_home_journeys%rowtype;
    begin
      select * into v_f from app.gc_absence_followups where id = p_followup for update;
      if not found or v_f.status <> 'contacting' then return 'ignorado'; end if;
      v_ref := coalesce(private.v39_gc_ref_presenca(v_f.growth_group_id, v_f.person_id),
                        (select min(gm.started_at) from app.growth_group_memberships gm
                          where gm.growth_group_id = v_f.growth_group_id and gm.person_id = v_f.person_id and gm.status = 'active'),
                        v_f.first_contact_at::date);
      v_dias := current_date - v_ref;
      if v_dias < 21 then return 'aguardando'; end if;
  
      select coalesce(preferred_name, full_name) into v_nome from app.people where id = v_f.person_id;
      select name into v_gc from app.growth_groups where id = v_f.growth_group_id;
  
      select * into v_open from app.life_home_journeys
       where church_id = v_f.church_id and person_id = v_f.person_id
         and status in ('waiting_assignment','assigned','in_progress','paused') limit 1;
      if found then   -- já está em Lar de Vida: só liga, não cria outro
        update app.gc_absence_followups set status = 'life_home', life_home_journey_id = v_open.id, life_home_created = false, routed_at = now()
         where id = v_f.id;
        insert into app.gc_absence_followup_events (followup_id, event_type, notes, metadata)
        values (v_f.id, 'already_in_life_home', 'Pessoa já estava em Lar de Vida', jsonb_build_object('journey_id', v_open.id, 'dias', v_dias));
        return 'ja_em_lar';
      end if;
  
      v_lim := coalesce((select s.max_active_journeys_per_responsible from app.life_home_settings s
                          where s.church_id = v_f.church_id and s.is_active order by s.updated_at desc limit 1), 5);
      select c.pid into v_resp from (
        select gm.person_id pid,
               (select count(*) from app.life_home_assignments a join app.life_home_journeys jj on jj.id = a.journey_id
                 where a.responsible_person_id = gm.person_id and a.status = 'active' and a.ended_at is null and jj.church_id = v_f.church_id) n,
               (select max(a.assigned_at) from app.life_home_assignments a where a.responsible_person_id = gm.person_id) ult
          from app.growth_group_memberships gm
         where gm.growth_group_id = v_f.growth_group_id and gm.status = 'active' and gm.ended_at is null
           and gm.role_type in ('participant','host','co_leader') and gm.person_id <> v_f.person_id
           and exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                        where ua.person_id = gm.person_id and ua.status = 'active' and cua.church_id = v_f.church_id
                          and coalesce(cua.status,'active') = 'active' and (cua.ended_at is null or cua.ended_at > now())
                          and app.v39_lv_elegivel(cua.id))
         group by gm.person_id) c
       where c.n < v_lim
       order by c.n, c.ult nulls first, c.pid
       limit 1;
  
      insert into app.life_home_journeys (church_id, person_id, source_type, source_growth_group_id, source_notes, accepts_home_visit, status, started_at)
      values (v_f.church_id, v_f.person_id, 'gc_absence', v_f.growth_group_id,
              format('Faltas no GC %s: sem presença desde %s (%s dias); mensagem enviada em %s.', v_gc, to_char(v_ref, 'DD/MM/YYYY'), v_dias,
                     to_char(v_f.first_contact_at, 'DD/MM/YYYY')),
              true, case when v_resp is null then 'waiting_assignment' else 'in_progress' end,
              case when v_resp is null then null else current_date end)
      returning id into v_j;
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, reason, metadata)
      values (v_j, 'created', null, case when v_resp is null then 'waiting_assignment' else 'in_progress' end,
              'Encaminhado automaticamente: 21 dias sem presença no GC', jsonb_build_object('origem','gc_absence','followup_id',v_f.id,'dias',v_dias));
  
      update app.gc_absence_followups set status = 'life_home', life_home_journey_id = v_j, life_home_created = true, routed_at = now()
       where id = v_f.id;
  
      if v_resp is null then
        insert into app.gc_absence_followup_events (followup_id, event_type, notes, metadata)
        values (v_f.id, 'routing_waiting', format('Ninguém do GC abaixo do limite de %s casas', v_lim), jsonb_build_object('journey_id', v_j, 'dias', v_dias));
        perform private.v39_gc_falta_avisar_lideres(v_f.growth_group_id, 'Lar de Vida sem responsável',
                format('%s não vai ao GC %s há %s dias e já recebeu a mensagem. Ninguém do GC está abaixo do limite de %s casas: escolha um responsável na tela Lar de Vida.',
                       v_nome, v_gc, v_dias, v_lim), v_f.id, jsonb_build_object('journey_id', v_j));
        return 'sem_responsavel';
      end if;
  
      insert into app.life_home_assignments (journey_id, responsible_person_id, status, started_at, assignment_reason)
      values (v_j, v_resp, 'active', current_date, 'Encaminhado automaticamente: 21 dias sem presença no GC');
      insert into app.life_home_journey_history (journey_id, action, previous_status, new_status, reason, metadata)
      values (v_j, 'assigned', 'in_progress', 'in_progress', 'Responsável escolhido automaticamente (menos casas no GC)',
              jsonb_build_object('responsible_person_id', v_resp));
      select coalesce(preferred_name, full_name) into v_rnome from app.people where id = v_resp;
      insert into app.gc_absence_followup_events (followup_id, event_type, notes, metadata)
      values (v_f.id, 'routed', 'Lar de Vida com ' || v_rnome, jsonb_build_object('journey_id', v_j, 'responsible_person_id', v_resp, 'dias', v_dias));
      perform private.v39_notify(v_f.church_id, v_resp, 'lar_de_vida', 'Você recebeu um Lar de Vida',
              format('Você está recebendo um Lar de Vida de %s, que não vai ao GC %s há %s dias (mais de 3 semanas). Veja na tela Lar de Vida.',
                     v_nome, v_gc, v_dias), 'life_home_journey', v_j, jsonb_build_object('followup_id', v_f.id), 'high');
      perform private.v39_gc_falta_avisar_lideres(v_f.growth_group_id, 'Lar de Vida encaminhado',
              format('%s (sem presença no GC %s há %s dias) foi encaminhado para o Lar de Vida com %s.', v_nome, v_gc, v_dias, v_rnome),
              v_f.id, jsonb_build_object('journey_id', v_j));
      return 'encaminhado';
    end $f$;
  
    /* Reavalia um acompanhamento: voltou ao GC (presença depois da mensagem) encerra; senão tenta encaminhar. */
    create function private.v39_gc_falta_avaliar(p_followup uuid) returns text
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_f app.gc_absence_followups%rowtype; v_data date; v_nome text;
    begin
      select * into v_f from app.gc_absence_followups where id = p_followup for update;
      if not found or v_f.status not in ('contacting','life_home') then return 'fechado'; end if;
      select max(m.meeting_date) into v_data from app.growth_group_attendance a join app.growth_group_meetings m on m.id = a.meeting_id
       where m.growth_group_id = v_f.growth_group_id and m.status <> 'cancelled' and a.person_id = v_f.person_id
         and a.attendance_status = 'present' and m.meeting_date >= v_f.first_contact_at::date;
      if v_data is not null then
        update app.gc_absence_followups set status = 'returned', closed_at = now(),
               close_reason = 'Voltou ao GC em ' || to_char(v_data, 'DD/MM/YYYY') where id = v_f.id;
        insert into app.gc_absence_followup_events (followup_id, event_type, notes, metadata)
        values (v_f.id, 'returned', 'Presença na chamada de ' || to_char(v_data, 'DD/MM/YYYY'), jsonb_build_object('automatico', true));
        perform private.v39_gc_falta_fechar_lv(v_f.id, 'completed', 'Voltou ao GC', null);
        select coalesce(preferred_name, full_name) into v_nome from app.people where id = v_f.person_id;
        perform private.v39_gc_falta_avisar_lideres(v_f.growth_group_id, 'Voltou ao GC',
                format('%s voltou ao GC (presença em %s). O acompanhamento foi encerrado.', v_nome, to_char(v_data, 'DD/MM/YYYY')),
                v_f.id, '{}'::jsonb);
        return 'voltou';
      end if;
      if v_f.status = 'contacting' then return private.v39_gc_falta_encaminhar(v_f.id); end if;
      return 'em_lar';
    end $f$;
  
    /* Ciclo do job (a cada 10 min): finaliza encontros 2h após o início e reavalia os acompanhamentos. */
    create function private.v39_gc_ciclo() returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_m app.growth_group_meetings%rowtype; v_ini time; v_fin integer := 0; v_av integer := 0; v_err integer := 0; v_id uuid;
    begin
      for v_m in
        select m.* from app.growth_group_meetings m
         where m.status in ('planned','open') and m.meeting_date between current_date - 2 and current_date
           and exists (select 1 from app.growth_group_attendance a where a.meeting_id = m.id and a.attendance_status <> 'not_recorded')
      loop
        v_ini := coalesce(v_m.starts_at,
                   (select s.start_time from app.growth_group_schedules s
                     where s.growth_group_id = v_m.growth_group_id and coalesce(s.is_active, true)
                       and s.weekday = extract(dow from v_m.meeting_date)::int
                       and (s.valid_from is null or s.valid_from <= v_m.meeting_date)
                       and (s.valid_until is null or s.valid_until >= v_m.meeting_date)
                     order by s.start_time limit 1),
                   time '23:59');
        if localtimestamp >= v_m.meeting_date + v_ini + interval '2 hours' and now() <= private.v39_trava_gc(v_m) then
          begin
            update app.growth_group_meetings set status = 'completed', completed_at = now()
             where id = v_m.id and status in ('planned','open');
            v_fin := v_fin + 1;
          exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] encontro %: %', v_m.id, sqlerrm;
          end;
        end if;
      end loop;
      for v_id in select id from app.gc_absence_followups where status in ('contacting','life_home') loop
        begin
          perform private.v39_gc_falta_avaliar(v_id); v_av := v_av + 1;
        exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] acompanhamento %: %', v_id, sqlerrm;
        end;
      end loop;
      return jsonb_build_object('finalizados', v_fin, 'avaliados', v_av, 'erros', v_err);
    end $f$;
  
    /* RPC: registra a mensagem enviada (botão "Enviar" de "Quem precisa de contato"). */
    create function app.v39_gc_absence_contact(p_growth_group_id uuid, p_person_id uuid) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_g app.growth_groups%rowtype; v_f app.gc_absence_followups%rowtype; v_res text;
    begin
      if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
      select * into v_g from app.growth_groups where id = p_growth_group_id;
      if not found or not app.v39_has_church_access(v_g.church_id) or not private.v39_gc_falta_pode(v_g.id) then
        perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
      end if;
      if not exists (select 1 from app.growth_group_memberships gm where gm.growth_group_id = v_g.id and gm.person_id = p_person_id
                      and gm.status = 'active' and gm.ended_at is null) then
        perform app.raise_domain_error('PERSON_NOT_IN_GC','Pessoa nao participa deste GC');
      end if;
      select * into v_f from app.gc_absence_followups where growth_group_id = v_g.id and person_id = p_person_id
         and status in ('contacting','life_home') for update;
      if found then
        update app.gc_absence_followups set last_contact_at = now(), contact_count = contact_count + 1 where id = v_f.id;
      else
        insert into app.gc_absence_followups (church_id, growth_group_id, person_id, contacted_by_user_account_id)
        values (v_g.church_id, v_g.id, p_person_id, v_actor) returning * into v_f;
      end if;
      insert into app.gc_absence_followup_events (followup_id, event_type, performed_by_user_account_id, notes)
      values (v_f.id, 'contact_sent', v_actor, 'Mensagem de WhatsApp enviada');
      v_res := private.v39_gc_falta_avaliar(v_f.id);
      return jsonb_build_object('ok', true, 'id', v_f.id, 'resultado', v_res);
    end $f$;
  
    /* RPC: quem enviou a mensagem (ou o líder, ou o responsável do Lar de Vida) informa a justificativa ou o retorno. */
    create function app.v39_gc_absence_reply(p_followup_id uuid, p_tipo text, p_texto text) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_f app.gc_absence_followups%rowtype; v_txt text := nullif(btrim(p_texto), '');
            v_motivo text; v_nome text;
    begin
      if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
      select * into v_f from app.gc_absence_followups where id = p_followup_id for update;
      if not found or not app.v39_has_church_access(v_f.church_id)
         or not (private.v39_gc_falta_pode(v_f.growth_group_id)
                 or v_f.contacted_by_user_account_id = v_actor
                 or exists (select 1 from app.life_home_assignments a join app.user_accounts ua on ua.person_id = a.responsible_person_id
                             where a.journey_id = v_f.life_home_journey_id and a.ended_at is null and ua.id = v_actor)) then
        perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
      end if;
      if v_f.status not in ('contacting','life_home') then perform app.raise_domain_error('GC_ABSENCE_CLOSED','Acompanhamento ja encerrado'); end if;
      if p_tipo = 'justificativa' then
        if v_txt is null or length(v_txt) < 3 then perform app.raise_domain_error('REASON_REQUIRED','Informe a justificativa'); end if;
        v_motivo := left('Justificou: ' || v_txt, 500);
        update app.gc_absence_followups set status = 'justified', closed_at = now(), close_reason = v_motivo, closed_by_user_account_id = v_actor
         where id = v_f.id;
        insert into app.gc_absence_followup_events (followup_id, event_type, notes, performed_by_user_account_id) values (v_f.id, 'justified', v_txt, v_actor);
        perform private.v39_gc_falta_fechar_lv(v_f.id, 'cancelled', left('Justificou a ausência no GC: ' || v_txt, 500), v_actor);
      elsif p_tipo = 'retorno' then
        v_motivo := left('Retorno informado' || coalesce(': ' || v_txt, ''), 500);
        update app.gc_absence_followups set status = 'returned', closed_at = now(), close_reason = v_motivo, closed_by_user_account_id = v_actor
         where id = v_f.id;
        insert into app.gc_absence_followup_events (followup_id, event_type, notes, performed_by_user_account_id) values (v_f.id, 'returned', v_txt, v_actor);
        perform private.v39_gc_falta_fechar_lv(v_f.id, 'completed', left('Voltou ao GC' || coalesce(': ' || v_txt, ''), 500), v_actor);
      else
        perform app.raise_domain_error('GC_ABSENCE_INVALID','Tipo invalido');
      end if;
      select coalesce(preferred_name, full_name) into v_nome from app.people where id = v_f.person_id;
      perform private.v39_gc_falta_avisar_lideres(v_f.growth_group_id, 'Faltas no GC: ' || case when p_tipo = 'retorno' then 'retorno' else 'justificativa' end,
              format('%s: %s', v_nome, v_motivo), v_f.id, '{}'::jsonb);
      return jsonb_build_object('ok', true, 'id', v_f.id, 'status', case when p_tipo = 'retorno' then 'returned' else 'justified' end);
    end $f$;
  
    /* RPC: acompanhamentos que a pessoa logada pode ver (abertos e encerrados nos últimos 30 dias). */
    create function app.v39_gc_absence_list(p_church_id uuid) returns jsonb
    language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid;
    begin
      if v_actor is null or not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
      select person_id into v_pid from app.user_accounts where id = v_actor;
      return coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', f.id, 'gcId', f.growth_group_id, 'gcNome', g.name, 'personId', f.person_id,
          'nome', coalesce(p.preferred_name, p.full_name), 'status', f.status,
          'primeiroContato', f.first_contact_at, 'ultimoContato', f.last_contact_at, 'contatos', f.contact_count,
          'enviadoPor', (select coalesce(ep.preferred_name, ep.full_name) from app.user_accounts eu join app.people ep on ep.id = eu.person_id
                          where eu.id = f.contacted_by_user_account_id),
          'enviadoPorMim', f.contacted_by_user_account_id = v_actor,
          'ultimaPresenca', private.v39_gc_ref_presenca(f.growth_group_id, f.person_id),
          'lvResponsavel', (select coalesce(rp.preferred_name, rp.full_name) from app.life_home_assignments a join app.people rp on rp.id = a.responsible_person_id
                             where a.journey_id = f.life_home_journey_id order by (a.ended_at is null) desc, a.assigned_at desc limit 1),
          'lvCriado', f.life_home_created, 'encaminhadoEm', f.routed_at,
          'encerradoEm', f.closed_at, 'motivo', f.close_reason) order by f.status in ('justified','returned'), f.last_contact_at desc)
          from app.gc_absence_followups f
          join app.growth_groups g on g.id = f.growth_group_id
          join app.people p on p.id = f.person_id
         where f.church_id = p_church_id
           and (f.status in ('contacting','life_home') or f.closed_at > now() - interval '30 days')
           and (private.v39_gc_falta_pode(f.growth_group_id)
                or f.contacted_by_user_account_id = v_actor
                or exists (select 1 from app.life_home_assignments a where a.journey_id = f.life_home_journey_id
                            and a.ended_at is null and a.responsible_person_id = v_pid))), '[]'::jsonb);
    end $f$;
  
    revoke all on function private.v39_gc_ref_presenca(uuid, uuid), private.v39_gc_falta_pode(uuid),
      private.v39_gc_falta_avisar_lideres(uuid, text, text, uuid, jsonb), private.v39_gc_falta_fechar_lv(uuid, text, text, uuid),
      private.v39_gc_falta_encaminhar(uuid), private.v39_gc_falta_avaliar(uuid), private.v39_gc_ciclo() from public, anon, authenticated;
    revoke all on function app.v39_gc_absence_contact(uuid, uuid), app.v39_gc_absence_reply(uuid, text, text), app.v39_gc_absence_list(uuid) from public, anon;
    grant execute on function app.v39_gc_absence_contact(uuid, uuid), app.v39_gc_absence_reply(uuid, text, text), app.v39_gc_absence_list(uuid) to authenticated;
  
    perform cron.schedule('v39-gc-ciclo', '*/10 * * * *', 'select private.v39_gc_ciclo()');
  end;
  -- T1 janela da chamada: 2h depois do início (antes 4h)
  if localtime(0) between time '03:00' and time '21:30' then
    if private.v39_gc_janela(current_date, (localtime(0) - interval '150 minutes')::time) then raise exception 'FALHOU T1 (2h30 depois ainda aberto)'; end if;
    if not private.v39_gc_janela(current_date, (localtime(0) - interval '90 minutes')::time) then raise exception 'FALHOU T1 (1h30 depois fechado)'; end if;
    v_res := v_res || 'T1 janela 2h; ';
  else
    v_res := v_res || 'T1 pulado (madrugada/noite); ';
  end if;

  -- T2 voluntário sem GC não registra; líder registra a mensagem e, com 28 dias sem presença, vai para o Lar de Vida do Davi
  v_r := pg_temp.g_como(v_vol, format('select app.v39_gc_absence_contact(%L::uuid, %L::uuid)::text', v_gc, p_aus));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU T2 (voluntario sem GC): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_absence_contact(%L::uuid, %L::uuid)::text', v_gc, p_aus));
  if v_r like 'X:%' or v_r::jsonb->>'resultado' <> 'encaminhado' then raise exception 'FALHOU T2 (contato do lider): %', v_r; end if;
  select * into v_f from app.gc_absence_followups where person_id = p_aus and growth_group_id = v_gc;
  select j.*, a.responsible_person_id resp into v_j from app.life_home_journeys j
    join app.life_home_assignments a on a.journey_id = j.id and a.ended_at is null where j.id = v_f.life_home_journey_id;
  if v_f.status <> 'life_home' or not v_f.life_home_created or v_j.source_type <> 'gc_absence' or v_j.status <> 'in_progress' or v_j.resp <> p_davi then
    raise exception 'FALHOU T2 (encaminhamento): % % % % %', v_f.status, v_f.life_home_created, v_j.source_type, v_j.status, v_j.resp;
  end if;
  select count(*) into v_n from app.notifications where user_account_id = ua_davi and notification_type = 'lar_de_vida' and source_id = v_j.id;
  if v_n <> 1 then raise exception 'FALHOU T2 (notificacao do Davi): %', v_n; end if;
  v_r := pg_temp.g_como(v_davi, format('select x::text from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x where x->>''personId'' = %L', v_ch, p_aus));
  if v_r like 'X:%' or v_r::jsonb->>'lvStatus' <> 'acompanhando' or v_r::jsonb->>'lvDiscipuloId' <> ua_davi::text then
    raise exception 'FALHOU T2 (mesma tela do Lar de Vida): %', v_r;
  end if;
  v_res := v_res || 'T2 contato + 21 dias -> Lar de Vida do discipulo com menos casas, notificado, aparece na tela; ';

  -- T3 lista: Davi (responsável) vê; voluntário sem GC não vê
  v_r := pg_temp.g_como(v_davi, format('select jsonb_array_length(app.v39_gc_absence_list(%L::uuid))::text', v_ch));
  if v_r <> '1' then raise exception 'FALHOU T3 (lista do Davi): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select jsonb_array_length(app.v39_gc_absence_list(%L::uuid))::text', v_ch));
  if v_r <> '0' then raise exception 'FALHOU T3 (lista do voluntario): %', v_r; end if;
  v_res := v_res || 'T3 lista por acesso; ';

  -- T4 justificativa: voluntário recusado; sem texto recusado; Davi justifica -> encerra e fecha o Lar de Vida
  v_r := pg_temp.g_como(v_vol, format('select app.v39_gc_absence_reply(%L::uuid, ''justificativa'', ''x y z'')::text', v_f.id));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU T4 (voluntario): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_gc_absence_reply(%L::uuid, ''justificativa'', '' '')::text', v_f.id));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'FALHOU T4 (sem motivo): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_gc_absence_reply(%L::uuid, ''justificativa'', ''Viajando a trabalho'')::text', v_f.id));
  if v_r like 'X:%' then raise exception 'FALHOU T4 (justificar): %', v_r; end if;
  select * into v_f from app.gc_absence_followups where id = v_f.id;
  select * into v_j from app.life_home_journeys where id = v_f.life_home_journey_id;
  if v_f.status <> 'justified' or v_j.status <> 'cancelled' or v_j.close_reason not like 'Justificou%'
     or exists (select 1 from app.life_home_assignments where journey_id = v_j.id and ended_at is null) then
    raise exception 'FALHOU T4 (encerramento): % % %', v_f.status, v_j.status, v_j.close_reason;
  end if;
  v_res := v_res || 'T4 justificativa encerra e fecha o Lar de Vida; ';

  -- T5 nova mensagem -> novo Lar de Vida; presença hoje -> job encerra (voltou) e finaliza só o encontro de 2h atrás
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_absence_contact(%L::uuid, %L::uuid)::text', v_gc, p_aus));
  if v_r like 'X:%' or v_r::jsonb->>'resultado' <> 'encaminhado' then raise exception 'FALHOU T5 (segundo contato): %', v_r; end if;
  select * into v_f from app.gc_absence_followups where person_id = p_aus and status = 'life_home';
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, greatest(time '00:00', (localtime(0) - interval '130 minutes')::time), 'Teste hoje 2h10 atras', 'planned') returning id into v_hoje;
  insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (v_hoje, p_aus, 'present');
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, localtime(0), 'Teste agora', 'planned') returning id into v_agora;
  insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (v_agora, p_davi, 'present');
  perform private.v39_gc_ciclo();
  select * into v_f from app.gc_absence_followups where id = v_f.id;
  select * into v_j from app.life_home_journeys where id = v_f.life_home_journey_id;
  if v_f.status <> 'returned' or v_j.status <> 'completed' then raise exception 'FALHOU T5 (voltou ao GC): % %', v_f.status, v_j.status; end if;
  if localtime(0) >= time '02:10' and (select status from app.growth_group_meetings where id = v_hoje) <> 'completed' then
    raise exception 'FALHOU T5 (encontro de 2h atras nao finalizado)';
  end if;
  if (select status from app.growth_group_meetings where id = v_agora) <> 'planned' then raise exception 'FALHOU T5 (encontro de agora finalizado cedo)'; end if;
  v_res := v_res || 'T5 presenca encerra (voltou) e job finaliza 2h apos o inicio; ';

  -- T6 todos no limite: jornada aguarda responsável e líderes são avisados
  update app.growth_group_memberships set status = 'inactive'   -- só no teste: ninguém do GC disponível
   where growth_group_id = v_gc and person_id in (p_davi, '804b7141-99be-4436-904c-ade0984a5938') and status = 'active';
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_absence_contact(%L::uuid, %L::uuid)::text', v_gc, p_aus2));
  if v_r like 'X:%' or v_r::jsonb->>'resultado' <> 'sem_responsavel' then raise exception 'FALHOU T6: %', v_r; end if;
  select * into v_f from app.gc_absence_followups where person_id = p_aus2 and status = 'life_home';
  if (select status from app.life_home_journeys where id = v_f.life_home_journey_id) <> 'waiting_assignment'
     or not exists (select 1 from app.notifications where notification_type = 'gc_faltas' and source_id = v_f.id) then
    raise exception 'FALHOU T6 (aguardando/aviso)';
  end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_absence_reply(%L::uuid, ''retorno'', ''Voltou a frequentar'')::text', v_f.id));
  if v_r like 'X:%' or (select status from app.gc_absence_followups where id = v_f.id) <> 'returned' then raise exception 'FALHOU T6 (retorno): %', v_r; end if;
  v_res := v_res || 'T6 sem vaga avisa lideres; retorno informado encerra; ';

  -- T7 grants e acesso direto às tabelas
  if has_function_privilege('anon', 'app.v39_gc_absence_contact(uuid, uuid)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_gc_absence_list(uuid)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_gc_ciclo()', 'execute')
     or has_table_privilege('authenticated', 'app.gc_absence_followups', 'select') then
    raise exception 'FALHOU T7 (grants)';
  end if;
  if not exists (select 1 from cron.job where jobname = 'v39-gc-ciclo' and schedule = '*/10 * * * *') then raise exception 'FALHOU T7 (cron)'; end if;
  v_res := v_res || 'T7 grants e job; ';

    declare v_def text; v_con text;
  begin
    if to_regclass('private.gc_faltas_lv1_backup') is null then
      raise exception 'GC_FALTAS_LV_1 REVERTER ABORTADO: GC_FALTAS_LV_1 nao esta aplicado';
    end if;
    if exists (select 1 from cron.job where jobname = 'v39-gc-ciclo') then perform cron.unschedule('v39-gc-ciclo'); end if;
  
    select def into v_def from private.gc_faltas_lv1_backup where fn = 'private.v39_gc_janela';
    execute v_def;
  
    drop function app.v39_gc_absence_contact(uuid, uuid);
    drop function app.v39_gc_absence_reply(uuid, text, text);
    drop function app.v39_gc_absence_list(uuid);
    drop function private.v39_gc_ciclo();
    drop function private.v39_gc_falta_avaliar(uuid);
    drop function private.v39_gc_falta_encaminhar(uuid);
    drop function private.v39_gc_falta_fechar_lv(uuid, text, text, uuid);
    drop function private.v39_gc_falta_avisar_lideres(uuid, text, text, uuid, jsonb);
    drop function private.v39_gc_falta_pode(uuid);
    drop function private.v39_gc_ref_presenca(uuid, uuid);
  
    /* Origem antiga volta; jornadas já criadas com "gc_absence" ficam (NOT VALID: nada é apagado). */
    alter table app.life_home_journeys drop constraint life_home_journeys_gc_absence_gc_check;
    alter table app.life_home_journeys drop constraint life_home_journeys_source_type_check;
    select substr(fn, length('app.life_home_journeys.') + 1), def into v_con, v_def from private.gc_faltas_lv1_backup
     where fn like 'app.life_home_journeys.%';
    execute format('alter table app.life_home_journeys add constraint %I %s not valid', v_con, v_def);
  
    /* Tabelas de acompanhamento ficam guardadas (renomeadas), sem acesso. */
    alter table app.gc_absence_followup_events rename to gc_absence_followup_events_revertido;
    alter table app.gc_absence_followups rename to gc_absence_followups_revertido;
    alter table private.gc_faltas_lv1_backup rename to gc_faltas_lv1_backup_revertido;
  end;
  if pg_get_functiondef('private.v39_gc_janela(date, time without time zone)'::regprocedure)
     <> (select def from private.gc_faltas_lv1_backup_revertido where fn = 'private.v39_gc_janela') then
    raise exception 'FALHOU T8 (janela nao voltou identica)';
  end if;
  if to_regprocedure('app.v39_gc_absence_contact(uuid, uuid)') is not null or exists (select 1 from cron.job where jobname = 'v39-gc-ciclo')
     or not exists (select 1 from pg_constraint where conrelid = 'app.life_home_journeys'::regclass and conname = 'life_home_journeys_source_type_check'
                     and pg_get_constraintdef(oid) not like '%gc_absence%') then
    raise exception 'FALHOU T8 (reverter)';
  end if;
  v_res := v_res || 'T8 reverter';

  raise exception 'TESTE GC_FALTAS_LV_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
