-- =====================================================================
-- TRAVA24_3 · encerrar de novo depois de reaberto trava na hora · TESTE COM ROLLBACK
-- ULTIMA EXECUCAO (06/12/2026, conector Supabase, pelo Claude; reverter conferido em T9 só com o v39_trava_gc):
--   ERROR P0001: TESTE TRAVA24_3 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok; T5 ok; T6 ok; T7 ok; T8 ok; T9 ok
-- Gerado a partir do _aplicar e do _reverter (corpo identico, sem begin/commit/notify).
-- Casos:
--   T1  encontro reaberto e encerrado de novo há 30 min: trava = encerramento e editar dá REGISTRO_TRAVADO
--   T2  encontro encerrado há 30 min sem reabertura: continua com 24 h e editar passa
--   T3  encontro encerrado: salvar com status 'open' não reabre (status e data de encerramento ficam)
--   T4  com a liberação do v39_registro_reabrir o status volta a aberto
--   T5  ciclo do GC: encontro reaberto pelo pastor fica aberto; encontro comum é encerrado
--   T6  culto reaberto e encerrado de novo: trava na hora e editar dá REGISTRO_TRAVADO
--   T7  culto encerrado: salvar com status 'open' não reabre
--   T8  fluxo real (pastor): reabrir -> encerrar devolve travaEm = encerradoEm
--   T9  REVERTER: T1 volta a ter 24 h depois do encerramento
-- NAO GRAVA NADA: tudo e desfeito pelo raise final.
-- =====================================================================
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au uuid := gen_random_uuid(); v_p uuid; v_ua uuid; v_cua uuid; v_past uuid;
  v_gg uuid; m1 uuid; m2 uuid; m3 uuid; m4 uuid; m5 uuid; m6 uuid; e1 uuid; e2 uuid;
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; r jsonb; v_n int; v_res text := ''; v_ts timestamptz; v_st text;
  mm app.growth_group_meetings; ee app.church_events;
begin
  -- APLICAR (identico ao _aplicar, sem begin/commit)
create or replace function private.v39_trava_gc(m app.growth_group_meetings) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case
           when m.completed_at is not null and m.reopened_at is not null and m.completed_at >= m.reopened_at
             then m.completed_at                                   -- TRAVA24_3: encerrado de novo após reabrir trava na hora
           else coalesce(m.completed_at,
                         greatest(private.v39_trava_fim_dia(m.church_id, m.meeting_date), m.created_at, coalesce(m.reopened_at, '-infinity'::timestamptz)))
                + interval '24 hours'
         end
$f$;

create or replace function private.v39_trava_evento(e app.church_events) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case
           when e.completed_at is not null and e.reopened_at is not null and e.completed_at >= e.reopened_at
             then e.completed_at                                   -- TRAVA24_3: encerrado de novo após reabrir trava na hora
           else coalesce(e.completed_at,
                         greatest(private.v39_trava_fim_dia(e.church_id,
                                    (coalesce(e.ends_at, e.starts_at) at time zone coalesce(nullif((select timezone from app.churches where id = e.church_id), ''), 'America/Sao_Paulo'))::date),
                                  e.created_at, coalesce(e.reopened_at, '-infinity'::timestamptz)))
                + interval '24 hours'
         end
$f$;

create or replace function private.v39_trava_guard_gc_meeting() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_gc(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  -- TRAVA24_3: encerrado não volta a aberto/planejado por um salvar comum; só o v39_registro_reabrir reabre
  if old.status = 'completed' and new.status not in ('completed', 'cancelled') and not private.v39_trava_liberada(old.id) then
    new.status := old.status; new.completed_at := old.completed_at;
  end if;
  return new;
end $f$;

create or replace function private.v39_trava_guard_evento() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_evento(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Culto/evento encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  -- TRAVA24_3: encerrado não volta a aberto/planejado por um salvar comum; só o v39_registro_reabrir reabre
  if old.status = 'completed' and new.status not in ('completed', 'cancelled') and not private.v39_trava_liberada(old.id) then
    new.status := old.status; new.completed_at := old.completed_at;
  end if;
  return new;
end $f$;

create or replace function private.v39_gc_ciclo() returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare v_m app.growth_group_meetings%rowtype; v_ini time; v_fin integer := 0; v_av integer := 0; v_err integer := 0; v_id uuid;
  begin
    for v_m in
      select m.* from app.growth_group_meetings m
       where m.status in ('planned','open') and m.meeting_date between current_date - 2 and current_date
         and m.reopened_at is null   -- TRAVA24_3: reaberto pelo pastor não é encerrado pelo ciclo (travaria a correção na hora)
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

  select id into v_past from app.access_profiles where code = 'pastor' and is_active;
  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste TRAVA24_3', 'teste-trava24-3-' || left(v_ch::text, 8), 'America/Sao_Paulo');
  insert into auth.users (id, email) values (v_au, 't243p@teste.invalid');
  insert into app.people (full_name) values ('T243 Pastor') returning id into v_p;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 't243p') returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_past, true, now() - interval '1 day');
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_p, 'active');
  insert into app.growth_groups (church_id, name) values (v_ch, 'GC T243') returning id into v_gg;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gg, v_p, 'participant', 'active', now() - interval '30 days');

  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, reopened_at, created_at)
    values (v_ch, v_gg, v_hoje - 3, 'completed', now() - interval '30 minutes', now() - interval '1 hour', now() - interval '3 days') returning id into m1;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
    values (v_ch, v_gg, v_hoje - 4, 'completed', now() - interval '30 minutes', now() - interval '4 days') returning id into m2;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
    values (v_ch, v_gg, v_hoje, 'completed', now() - interval '10 minutes', now() - interval '1 day') returning id into m3;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, reopened_at, created_at)
    values (v_ch, v_gg, v_hoje - 1, '00:01', 'open', now() - interval '5 minutes', now() - interval '2 days') returning id into m4;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, created_at)
    values (v_ch, v_gg, v_hoje - 1, '00:02', 'open', now() - interval '2 days') returning id into m5;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
    values (v_ch, v_gg, v_hoje - 5, 'completed', now() - interval '4 days', now() - interval '5 days') returning id into m6;
  insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (m4, v_p, 'present'), (m5, v_p, 'present');
  insert into app.church_events (church_id, name, event_type, starts_at, status, completed_at, reopened_at, created_at)
    values (v_ch, 'Culto T243 refechado', 'Culto', now() - interval '3 days', 'completed', now() - interval '30 minutes', now() - interval '1 hour', now() - interval '4 days') returning id into e1;
  insert into app.church_events (church_id, name, event_type, starts_at, status, completed_at, created_at)
    values (v_ch, 'Culto T243 encerrado', 'Culto', now() - interval '2 hours', 'completed', now() - interval '10 minutes', now() - interval '1 day') returning id into e2;

  -- T1
  select * into mm from app.growth_group_meetings where id = m1;
  if private.v39_trava_gc(mm) is distinct from mm.completed_at then raise exception 'FALHOU T1a: trava % <> encerramento %', private.v39_trava_gc(mm), mm.completed_at; end if;
  begin
    update app.growth_group_meetings set theme = 'mudou' where id = m1; raise exception 'FALHOU T1b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'REGISTRO_TRAVADO' then raise exception 'FALHOU T1b: %', sqlerrm; end if;
  end;
  begin
    insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (m1, v_p, 'present'); raise exception 'FALHOU T1c';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'REGISTRO_TRAVADO' then raise exception 'FALHOU T1c: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T1 ok; ';

  -- T2
  select * into mm from app.growth_group_meetings where id = m2;
  if private.v39_trava_gc(mm) is distinct from mm.completed_at + interval '24 hours' then raise exception 'FALHOU T2a: %', private.v39_trava_gc(mm); end if;
  update app.growth_group_meetings set theme = 'ajuste' where id = m2;
  v_res := v_res || 'T2 ok; ';

  -- T3
  select completed_at into v_ts from app.growth_group_meetings where id = m3;
  update app.growth_group_meetings set status = 'open', completed_at = null where id = m3;
  select count(*) into v_n from app.growth_group_meetings where id = m3 and status = 'completed' and completed_at = v_ts;
  if v_n <> 1 then raise exception 'FALHOU T3: encontro encerrado foi reaberto por um salvar comum'; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4
  perform set_config('app.trava24', m3::text || ':' || txid_current()::text, true);
  update app.growth_group_meetings set status = 'open', completed_at = null where id = m3;
  perform set_config('app.trava24', '', true);
  select status into v_st from app.growth_group_meetings where id = m3;
  if v_st <> 'open' then raise exception 'FALHOU T4: status %', v_st; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  perform private.v39_gc_ciclo();
  select status into v_st from app.growth_group_meetings where id = m4;
  if v_st <> 'open' then raise exception 'FALHOU T5a: reaberto virou %', v_st; end if;
  select status into v_st from app.growth_group_meetings where id = m5;
  if v_st <> 'completed' then raise exception 'FALHOU T5b: comum ficou %', v_st; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6
  select * into ee from app.church_events where id = e1;
  if private.v39_trava_evento(ee) is distinct from ee.completed_at then raise exception 'FALHOU T6a: %', private.v39_trava_evento(ee); end if;
  begin
    update app.church_events set description = 'mudou' where id = e1; raise exception 'FALHOU T6b';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; if sqlerrm <> 'REGISTRO_TRAVADO' then raise exception 'FALHOU T6b: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T6 ok; ';

  -- T7
  select completed_at into v_ts from app.church_events where id = e2;
  update app.church_events set status = 'open', completed_at = null where id = e2;
  select count(*) into v_n from app.church_events where id = e2 and status = 'completed' and completed_at = v_ts;
  if v_n <> 1 then raise exception 'FALHOU T7: culto encerrado foi reaberto por um salvar comum'; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  begin
    set local role authenticated;
    r := app.v39_registro_reabrir(v_ch, 'gc', m6, 'Teste TRAVA24_3 reabrir');
    if r->>'status' <> 'open' then reset role; raise exception 'FALHOU T8a: %', r; end if;
    r := app.v39_registro_encerrar(v_ch, 'gc', m6);
    reset role;
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if; raise exception 'FALHOU T8: % %', sqlstate, sqlerrm;
  end;
  if r->>'status' <> 'completed' or (r->>'travaEm')::timestamptz is distinct from (r->>'encerradoEm')::timestamptz then raise exception 'FALHOU T8b: %', r; end if;
  v_res := v_res || 'T8 ok; ';

  -- REVERTER (identico ao _reverter, sem begin/commit)
create or replace function private.v39_trava_gc(m app.growth_group_meetings) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(m.completed_at,
                  greatest(private.v39_trava_fim_dia(m.church_id, m.meeting_date), m.created_at, coalesce(m.reopened_at, '-infinity'::timestamptz)))
         + interval '24 hours'
$f$;

create or replace function private.v39_trava_evento(e app.church_events) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(e.completed_at,
                  greatest(private.v39_trava_fim_dia(e.church_id,
                             (coalesce(e.ends_at, e.starts_at) at time zone coalesce(nullif((select timezone from app.churches where id = e.church_id), ''), 'America/Sao_Paulo'))::date),
                           e.created_at, coalesce(e.reopened_at, '-infinity'::timestamptz)))
         + interval '24 hours'
$f$;

create or replace function private.v39_trava_guard_gc_meeting() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_gc(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $f$;

create or replace function private.v39_trava_guard_evento() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_evento(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Culto/evento encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $f$;

create or replace function private.v39_gc_ciclo() returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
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

  select * into mm from app.growth_group_meetings where id = m1;
  if private.v39_trava_gc(mm) is distinct from mm.completed_at + interval '24 hours' then raise exception 'FALHOU T9: %', private.v39_trava_gc(mm); end if;
  v_res := v_res || 'T9 ok (REVERTER ok)';

  raise exception 'TESTE TRAVA24_3 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
