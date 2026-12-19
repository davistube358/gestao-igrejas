-- MIN_ESC_2 · TESTE COM ROLLBACK. Esperado: "TESTE MIN_ESC_2 CONCLUIDO (nada foi gravado): T1 ok; ... T5 ok"
-- Gerado: corpo de MIN_ESC_2_aplicar.sql + MIN_ESC_2_teste_cauda.tpl
do $t$
declare
  v_ch uuid; v_au_l uuid := gen_random_uuid(); v_au_a uuid := gen_random_uuid(); v_au_b uuid := gen_random_uuid(); v_au_c uuid := gen_random_uuid();
  v_p_l uuid; v_p_a uuid; v_p_b uuid; v_p_c uuid; v_ua uuid; v_min uuid; v_ev uuid; v_ev2 uuid; v_n bigint; v_res text := '';
begin

do $g$
begin
  if to_regclass('app.ministry_event_staff') is null then
    raise exception 'MIN_ESC_2 ABORTADO: MIN_ESC_1 nao aplicado. Nada foi alterado.';
  end if;
end $g$;

create or replace function private.v39_min_schedule_reminders() returns integer
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare x record; v_n integer := 0; v_falta text;
begin
  for x in
    select s.id, s.church_id, s.person_id, s.staff_role, s.response_status, s.ministry_id, m.name min_nome, e,
           case when e.starts_at - now() <= interval '2 hours' then 2 when e.starts_at - now() <= interval '12 hours' then 12 else 24 end janela
      from app.ministry_event_staff s
      join app.church_events e on e.id = s.event_id
      join app.ministries m on m.id = s.ministry_id
     where s.status = 'active' and s.response_status in ('confirmed','pending') and m.status = 'active'
       and e.status not in ('completed','cancelled') and e.starts_at > now() and e.starts_at <= now() + interval '24 hours'
  loop
    if exists (select 1 from app.notifications n where n.source_id = x.id and n.notification_type = 'min_lembrete' and n.metadata->>'janela' = x.janela::text) then
      continue;
    end if;
    v_falta := case x.janela when 2 then 'menos de 2 h' when 12 then 'menos de 12 h' else 'menos de 24 h' end;
    perform private.v39_notify(x.church_id, x.person_id, 'min_lembrete',
              case when x.response_status = 'confirmed' then 'Lembrete: você serve em ' || x.min_nome || ' em ' || v_falta else 'Responda sua escala de ' || x.min_nome || ' (em ' || v_falta || ')' end,
              private.v39_min_esc_label(x.e) || ' (' || x.staff_role || ').' ||
              case when x.response_status = 'confirmed' then ' Até lá!' else ' Confirme ou avise que não pode em "Minhas escalas".' end,
              'ministry_event_staff', x.id, jsonb_build_object('janela', x.janela, 'event_id', (x.e).id, 'ministry_id', x.ministry_id, 'resposta', x.response_status),
              case when x.janela = 2 or x.response_status = 'pending' then 'high' else 'normal' end);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $f$;
revoke all on function private.v39_min_schedule_reminders() from public;

create extension if not exists pg_cron;
do $c$
begin
  if exists (select 1 from cron.job where jobname = 'v39-min-lembretes') then perform cron.unschedule('v39-min-lembretes'); end if;
  perform cron.schedule('v39-min-lembretes', '*/10 * * * *', 'select private.v39_min_schedule_reminders()');
end $c$;
  create function pg_temp.me_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p::text, true) $x$;
  create function pg_temp.me_q(p_sql text) returns jsonb language plpgsql as $x$
    declare v jsonb; begin execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return v; end $x$;
  create function pg_temp.me_user(p_ch uuid, p_au uuid, p_nome text, p_user text, out o_pessoa uuid) language plpgsql as $x$
    declare v_ua uuid; v_cua uuid; v_prof uuid; begin
      insert into auth.users (id, email) values (p_au, p_user || '@teste.invalid');
      insert into app.people (full_name) values (p_nome) returning id into o_pessoa;
      insert into app.church_people (church_id, person_id, status) values (p_ch, o_pessoa, 'active');
      insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (p_au, o_pessoa, 'active', now(), p_user) returning id into v_ua;
      insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (p_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
      select id into v_prof from app.access_profiles where code = 'disciple';
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
    end $x$;
  create function pg_temp.me_avisos(p uuid) returns text language sql as $x$
    select coalesce(string_agg(n.metadata->>'janela' || ':' || left(n.title, 9) || ':' || n.priority, ',' order by (n.metadata->>'janela')::int desc), '')
      from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id where ua.person_id = p and n.notification_type = 'min_lembrete' $x$;

  v_ch := gen_random_uuid();
  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste MIN_ESC_2', 'teste-minesc2-' || left(v_ch::text, 8), 'America/Sao_Paulo');
  v_p_l := (select o_pessoa from pg_temp.me_user(v_ch, v_au_l, 'M2 Lider', 'm2l'));
  v_p_a := (select o_pessoa from pg_temp.me_user(v_ch, v_au_a, 'M2 A', 'm2a'));
  v_p_b := (select o_pessoa from pg_temp.me_user(v_ch, v_au_b, 'M2 B', 'm2b'));
  v_p_c := (select o_pessoa from pg_temp.me_user(v_ch, v_au_c, 'M2 C', 'm2c'));
  select id into v_ua from app.user_accounts where person_id = v_p_l;
  insert into app.ministries (church_id, name, status, kind, leader_person_id, created_by_user_account_id) values (v_ch, 'Louvor M2', 'active', 'general', v_p_l, v_ua) returning id into v_min;
  insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, approved_at, approved_by_user_account_id) values
    (v_ch, v_min, v_p_a, 'volunteer', 'active', now(), v_ua), (v_ch, v_min, v_p_b, 'volunteer', 'active', now(), v_ua), (v_ch, v_min, v_p_c, 'volunteer', 'active', now(), v_ua);
  insert into app.church_events (church_id, name, event_type, starts_at, status, ministry_id, visibility)
    values (v_ch, 'Ensaio M2', 'ministry', now() + interval '20 hours', 'planned', v_min, 'church') returning id into v_ev;
  perform pg_temp.me_as(v_au_l);
  perform pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe',
    jsonb_build_array(jsonb_build_object('pessoaId', v_p_a), jsonb_build_object('pessoaId', v_p_b), jsonb_build_object('pessoaId', v_p_c)))));
  perform pg_temp.me_as(v_au_a);
  perform pg_temp.me_q(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', (select id from app.ministry_event_staff where event_id = v_ev and person_id = v_p_a and status = 'active'), 'resposta', 'confirmed')));
  perform pg_temp.me_as(v_au_c);
  perform pg_temp.me_q(format('app.v39_min_schedule_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', (select id from app.ministry_event_staff where event_id = v_ev and person_id = v_p_c and status = 'active'), 'resposta', 'declined', 'motivo', 'Viagem')));
  reset role;

  perform private.v39_min_schedule_reminders();
  if pg_temp.me_avisos(v_p_a) <> '24:Lembrete::normal' or pg_temp.me_avisos(v_p_b) <> '24:Responda :high' or pg_temp.me_avisos(v_p_c) <> '' then
    raise exception 'FALHOU T1: A=% B=% C=%', pg_temp.me_avisos(v_p_a), pg_temp.me_avisos(v_p_b), pg_temp.me_avisos(v_p_c); end if;
  v_res := v_res || 'T1 ok; ';
  perform private.v39_min_schedule_reminders();
  if pg_temp.me_avisos(v_p_a) <> '24:Lembrete::normal' then raise exception 'FALHOU T2: %', pg_temp.me_avisos(v_p_a); end if;
  v_res := v_res || 'T2 ok; ';
  update app.church_events set starts_at = now() + interval '10 hours' where id = v_ev;
  perform private.v39_min_schedule_reminders();
  update app.church_events set starts_at = now() + interval '1 hour' where id = v_ev;
  perform private.v39_min_schedule_reminders();
  if pg_temp.me_avisos(v_p_a) <> '24:Lembrete::normal,12:Lembrete::normal,2:Lembrete::high' then raise exception 'FALHOU T3: %', pg_temp.me_avisos(v_p_a); end if;
  v_res := v_res || 'T3 ok; ';
  -- T4: escala nova já dentro de 90 min: só a faixa 2
  insert into app.church_events (church_id, name, event_type, starts_at, status, ministry_id, visibility) values (v_ch, 'Ensaio Ja', 'ministry', now() + interval '90 minutes', 'planned', v_min, 'church') returning id into v_ev2;
  perform pg_temp.me_as(v_au_l);
  perform pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev2, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p_b)))));
  reset role;
  v_n := (select count(*) from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id where ua.person_id = v_p_b and n.notification_type = 'min_lembrete' and n.metadata->>'event_id' = v_ev2::text);
  perform private.v39_min_schedule_reminders();
  if (select count(*) from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id where ua.person_id = v_p_b and n.notification_type = 'min_lembrete' and n.metadata->>'event_id' = v_ev2::text and n.metadata->>'janela' = '2') <> 1 or v_n <> 0 then
    raise exception 'FALHOU T4: antes=% ', v_n; end if;
  v_res := v_res || 'T4 ok; ';
  -- T5: evento cancelado não lembra; job agendado
  update app.church_events set status = 'cancelled', cancelled_at = now(), cancellation_reason = 'teste' where id = v_ev2;
  v_n := (select count(*) from app.notifications where notification_type = 'min_lembrete');
  perform private.v39_min_schedule_reminders();
  if (select count(*) from app.notifications where notification_type = 'min_lembrete') <> v_n then raise exception 'FALHOU T5: lembrou evento cancelado'; end if;
  if not exists (select 1 from cron.job where jobname = 'v39-min-lembretes' and schedule = '*/10 * * * *') then raise exception 'FALHOU T5: job nao agendado'; end if;
  v_res := v_res || 'T5 ok';
  raise exception 'TESTE MIN_ESC_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
