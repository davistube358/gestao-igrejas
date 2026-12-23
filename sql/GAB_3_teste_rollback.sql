-- GAB_3 · teste com rollback (gerado do aplicar e do reverter). Termina sempre em erro: nada é gravado.
-- Não envia nada: não chama push_tick, e-mail nem WhatsApp. Depois de rodar, confira que a tarefa não ficou:
--   select count(*) from cron.job where jobname = 'v39-gab-lembretes';  (antes de aplicar, o esperado é 0)
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  acc uuid[]; au uuid[]; pe uuid[]; cua uuid[]; r jsonb; ok text := ''; n int; i int;
  f0 jsonb; t0 text; k0 text; j0 text; s text;
  d date; ag1 uuid; ag2 uuid; a1 uuid; a2 uuid; a3 uuid; b1 uuid; b2 uuid; l1 uuid; l2 uuid; av uuid; pac uuid;
  pr5 uuid; pr2 uuid; h0 text; iag uuid; ih uuid; ip uuid; is1 uuid;
  fq text := $q$select jsonb_object_agg(p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid))) from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname in ('app','private') and p.prokind = 'f'$q$;
  tq text := $q$select coalesce(string_agg(pg_get_triggerdef(t.oid), '|' order by t.tgname), '') from pg_trigger t
     where t.tgrelid in ('app.pastoral_appointments'::regclass, 'app.pastoral_availability'::regclass) and not t.tgisinternal$q$;
  kq text := $q$select md5(coalesce(string_agg(to_jsonb(x)::text, '|' order by x.code), '')) from app.atend_automation_catalog x$q$;
  jq text := $q$select coalesce(string_agg(jobname || ' ' || schedule || ' ' || command, '|' order by jobname), '') from cron.job$q$;
begin
  set local lock_timeout = '3s';
  execute $c$create function pg_temp.gab_as(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', coalesce(a::text, ''), true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.gab_chk(cond boolean, m text) returns void language plpgsql as $x$ begin if cond is not true then raise exception 'FALHOU %', m; end if; end $x$$c$;
  execute $c$create function pg_temp.gab_n(u uuid, tipo text, src uuid default null) returns int language sql as $x$
    select count(*)::int from app.notifications n where n.user_account_id = u and n.notification_type like tipo and (src is null or n.source_id = src) and n.created_at >= now() $x$$c$;
  execute $c$create function pg_temp.gab_err_ok(q text) returns boolean language plpgsql as $x$ begin execute q; return true; end $x$$c$;
  execute fq into f0; execute tq into t0; execute kq into k0; execute jq into j0;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create or replace function private.v39_gab_avisar(p_church uuid, p_person uuid, p_ator uuid, p_tipo text, p_titulo text, p_texto text,
  p_src_type text, p_src_id uuid, p_chave text, p_meta jsonb)
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if p_person is null or p_person is not distinct from p_ator then return 0; end if;
  if exists (select 1 from app.notifications n join app.user_accounts u on u.id = n.user_account_id
              where n.source_type = p_src_type and n.source_id = p_src_id and n.church_id = p_church and u.person_id = p_person
                and n.notification_type = p_tipo and coalesce(n.metadata->>'chave', '') = coalesce(p_chave, '')) then return 0; end if;
  return private.v39_notify(p_church, p_person, p_tipo, p_titulo, p_texto, p_src_type, p_src_id,
                            coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('chave', coalesce(p_chave, '')), 'normal');
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_atend_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_acao text; v_ag app.pastoral_agendas; v_ant app.pastoral_appointments;
  v_ag_ant app.pastoral_agendas; v_marcou uuid; v_nome text; v_quando text; v_meta jsonb;
begin
  -- sem usuário (migração, tarefa do banco) não há aviso
  if v_ua is null then return null; end if;
  if tg_op = 'INSERT' then
    if new.migrated_from is not null or new.status <> 'scheduled' then return null; end if;
    v_acao := case when new.rescheduled_from is null then 'marcado' else 'remarcado' end;
  else
    -- 'rescheduled' é avisado pela inclusão do horário novo
    if not (new.status = 'cancelled' and old.status is distinct from 'cancelled') then return null; end if;
    v_acao := 'cancelado';
  end if;
  begin
    if new.appointment_date < (now() at time zone private.v39_cal_tz(new.church_id))::date then return null; end if;
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select * into v_ag from app.pastoral_agendas where id = new.agenda_id;
    if new.rescheduled_from is not null then
      select * into v_ant from app.pastoral_appointments where id = new.rescheduled_from and church_id = new.church_id;
      select * into v_ag_ant from app.pastoral_agendas where id = v_ant.agenda_id;
    end if;
    v_quando := to_char(new.appointment_date, 'DD/MM') || ' às ' || to_char(new.start_time, 'HH24:MI');
    v_meta := jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', new.id, 'data', new.appointment_date, 'hora', to_char(new.start_time, 'HH24:MI'));

    if v_ator is distinct from v_ag.person_id then
      perform private.v39_gab_avisar(new.church_id, v_ag.person_id, v_ator, 'gab_' || v_acao,
        case v_acao when 'marcado' then 'Atendimento marcado' when 'remarcado' then 'Atendimento remarcado' else 'Atendimento cancelado' end,
        case v_acao when 'marcado' then 'Novo atendimento em ' when 'remarcado' then 'Atendimento remarcado para ' else 'Atendimento cancelado: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
      -- remarcado para outro pastor: o pastor anterior também fica sabendo que o horário saiu
      if v_acao = 'remarcado' and v_ag_ant.person_id is distinct from v_ag.person_id then
        perform private.v39_gab_avisar(new.church_id, v_ag_ant.person_id, v_ator, 'gab_remarcado', 'Atendimento remarcado',
          'O atendimento de ' || to_char(v_ant.appointment_date, 'DD/MM') || ' às ' || to_char(v_ant.start_time, 'HH24:MI') || ' saiu da sua agenda.',
          'pastoral_appointment', v_ant.id, '', jsonb_build_object('agendaId', v_ant.agenda_id, 'data', v_ant.appointment_date));
      end if;
    elsif v_acao <> 'marcado' then
      -- o próprio pastor remarcou ou cancelou: avisa quem tinha marcado
      select u.person_id into v_marcou from app.user_accounts u
       where u.id = case when v_acao = 'remarcado' then v_ant.booked_by_user_account_id else new.booked_by_user_account_id end;
      select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_ag.person_id;
      perform private.v39_gab_avisar(new.church_id, v_marcou, v_ator, case v_acao when 'remarcado' then 'gab_pastor_remarcou' else 'gab_pastor_cancelou' end,
        case v_acao when 'remarcado' then 'Atendimento remarcado pelo pastor' else 'Atendimento cancelado pelo pastor' end,
        coalesce(v_nome, 'O pastor') || case v_acao when 'remarcado' then ' remarcou um atendimento que você marcou. Novo horário: '
          else ' cancelou um atendimento que você marcou: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
    end if;
  exception when others then
    raise warning 'GAB_3: aviso do atendimento % não enviado: %', new.id, sqlerrm;   -- o aviso nunca impede a marcação
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_bloqueio_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_pastor uuid; v_nome text; v_agora timestamp; r record;
begin
  if v_ua is null or new.migrated or new.kind <> 'unavailable' or new.status <> 'active' then return null; end if;
  begin
    v_agora := now() at time zone private.v39_cal_tz(new.church_id);
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select g.person_id into v_pastor from app.pastoral_agendas g where g.id = new.agenda_id;
    select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_pastor;
    for r in
      with af as (
        select a.id, a.appointment_date, a.start_time, a.booked_by_user_account_id
          from app.pastoral_appointments a
         where a.agenda_id = new.agenda_id and a.status in ('scheduled','confirmed')
           and a.appointment_date between new.date_from and new.date_to and (a.appointment_date + a.start_time) > v_agora
           and (new.time_from is null or (a.start_time < new.time_to and a.end_time > new.time_from))
           -- quem já estava coberto por outro bloqueio ativo já foi avisado
           and not exists (select 1 from app.pastoral_availability v where v.agenda_id = a.agenda_id and v.id <> new.id
                 and v.status = 'active' and v.kind = 'unavailable' and a.appointment_date between v.date_from and v.date_to
                 and (v.time_from is null or (a.start_time < v.time_to and a.end_time > v.time_from)))
      ), sec as (
        select distinct u.person_id from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
         where c.church_id = new.church_id and c.status = 'active' and exists (select 1 from af)
           and private.v39_pode_conta(new.church_id, u.id, 'pastoral.schedule') and not private.v39_pode_conta(new.church_id, u.id, 'pastoral.care')
      ), dest as (
        select s.person_id, af.* from sec s cross join af
        union
        select u.person_id, af.* from af join app.user_accounts u on u.id = af.booked_by_user_account_id
      )
      select d.person_id, count(*) n, min(d.appointment_date) primeira,
             (array_agg(d.id order by d.appointment_date, d.start_time))[1] primeiro
        from dest d where d.person_id is distinct from v_pastor group by d.person_id
    loop
      perform private.v39_gab_avisar(new.church_id, r.person_id, v_ator, 'gab_pastor_bloqueou', 'Atendimento para remarcar',
        'Período bloqueado na agenda de ' || coalesce(v_nome, 'um pastor') || '. ' || case when r.n = 1 then '1 atendimento precisa' else r.n || ' atendimentos precisam' end
          || ' ser remarcado' || case when r.n = 1 then '' else 's' end || ', a partir de ' || to_char(r.primeira, 'DD/MM') || '.',
        'pastoral_availability', new.id, '',
        jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', r.primeiro, 'data', r.primeira, 'aba', 'remarcar'));
    end loop;
  exception when others then
    raise warning 'GAB_3: aviso do bloqueio % não enviado: %', new.id, sqlerrm;
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_lembretes(p_agora timestamptz default now())
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare r record; v_n integer := 0; v_at integer; v_ini time; v_ev integer;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('v39_gab_lembretes', 0)) then return 0; end if;

  for r in
    select a.id, a.church_id, a.agenda_id, a.appointment_date, a.start_time, g.person_id
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     cross join lateral (select (a.appointment_date + a.start_time) at time zone private.v39_cal_tz(a.church_id) as em) x
     where a.status in ('scheduled','confirmed') and a.appointment_date between p_agora::date - 1 and p_agora::date + 2
       and x.em > p_agora and x.em <= p_agora + interval '1 hour'
  loop
    if exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_lembrete', 'Atendimento em até 1 hora',
        'Atendimento às ' || to_char(r.start_time, 'HH24:MI') || '.', 'pastoral_appointment', r.id, '',
        jsonb_build_object('agendaId', r.agenda_id, 'atendimentoId', r.id, 'data', r.appointment_date, 'hora', to_char(r.start_time, 'HH24:MI')));
    end if;
  end loop;

  for r in
    select x.church_id, x.person_id, x.agenda_id, x.tz, (p_agora at time zone x.tz)::date as hoje
      from (select distinct on (g.church_id, g.person_id) g.church_id, g.person_id, g.id as agenda_id, private.v39_cal_tz(g.church_id) as tz
              from app.pastoral_agendas g
             where g.active or exists (select 1 from app.pastoral_appointments f where f.agenda_id = g.id and f.status in ('scheduled','confirmed') and f.appointment_date >= (p_agora at time zone private.v39_cal_tz(g.church_id))::date)
             order by g.church_id, g.person_id, g.active desc, g.created_at desc) x
     where extract(hour from p_agora at time zone x.tz) = 7
  loop
    select count(*), min(a.start_time) into v_at, v_ini
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     where g.church_id = r.church_id and g.person_id = r.person_id and a.appointment_date = r.hoje and a.status in ('scheduled','confirmed');
    -- mesmo critério do alerta de choque na marcação: responsável ou convidado
    select count(*) into v_ev from app.church_events e
     where e.church_id = r.church_id and e.status <> 'cancelled' and coalesce(e.approval_status, '') <> 'rejected'
       and (e.starts_at at time zone r.tz)::date = r.hoje
       and (e.responsible_person_id = r.person_id or exists (select 1 from app.event_invitees i
             where i.church_id = r.church_id and i.source_type = 'church_event' and i.source_id = e.id and i.person_id = r.person_id and i.removed_at is null));
    if v_at + v_ev > 0
       and exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_resumo', 'Sua agenda de hoje',
        'Hoje: ' || concat_ws(' · ',
          case when v_at = 1 then '1 atendimento às ' || to_char(v_ini, 'HH24:MI')
               when v_at > 1 then v_at || ' atendimentos, o primeiro às ' || to_char(v_ini, 'HH24:MI') end,
          case when v_ev = 1 then '1 culto ou evento' when v_ev > 1 then v_ev || ' cultos ou eventos' end) || '.',
        'pastoral_agenda', r.agenda_id, r.hoje::text, jsonb_build_object('agendaId', r.agenda_id, 'data', r.hoje));
    end if;
  end loop;
  return v_n;
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb), private.v39_gab_aviso_atend_trg(),
  private.v39_gab_aviso_bloqueio_trg(), private.v39_gab_lembretes(timestamptz) from public, anon, authenticated
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_atend on app.pastoral_appointments
$cmd$;
execute $cmd$
create trigger gab_aviso_atend after insert or update of status on app.pastoral_appointments
  for each row execute function private.v39_gab_aviso_atend_trg()
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability
$cmd$;
execute $cmd$
create trigger gab_aviso_bloqueio after insert on app.pastoral_availability
  for each row execute function private.v39_gab_aviso_bloqueio_trg()
$cmd$;
execute $cmd$
select cron.schedule('v39-gab-lembretes', '5-59/10 * * * *', 'select private.v39_gab_lembretes()')
$cmd$;
execute $cmd$
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours,
  min_interval_hours, sort_order, is_active, modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed, variables)
values ('gab_agendamento', 'Gabinete: comprovante do atendimento', 'Confirmação do atendimento marcado na agenda pastoral.', 'gabinete',
  'Olá, {nome}! Seu atendimento foi agendado para {data} às {hora}. Guarde esta mensagem.', 'once', 0, 1, 89, true,
  array['manual','automatic'], 'manual', 'event', 'Gabinete › Agendar › Enviar comprovante', null, true, array['nome','data','hora'])
on conflict (code) do update set is_active = true, listed = true
$cmd$;
execute $cmd$
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.v39_inst_my_prof(uuid)',
     $a$ or private.v39_pode(p_church_id, 'institute.care.pastoral')$a$,
     $a$ /* GAB_3: a agenda pastoral saiu do Instituto */$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.b in v) > 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_3: % mudou no banco; revisar o ponto de insercao antes de aplicar', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
$cmd$;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create or replace function private.v39_gab_avisar(p_church uuid, p_person uuid, p_ator uuid, p_tipo text, p_titulo text, p_texto text,
  p_src_type text, p_src_id uuid, p_chave text, p_meta jsonb)
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if p_person is null or p_person is not distinct from p_ator then return 0; end if;
  if exists (select 1 from app.notifications n join app.user_accounts u on u.id = n.user_account_id
              where n.source_type = p_src_type and n.source_id = p_src_id and n.church_id = p_church and u.person_id = p_person
                and n.notification_type = p_tipo and coalesce(n.metadata->>'chave', '') = coalesce(p_chave, '')) then return 0; end if;
  return private.v39_notify(p_church, p_person, p_tipo, p_titulo, p_texto, p_src_type, p_src_id,
                            coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('chave', coalesce(p_chave, '')), 'normal');
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_atend_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_acao text; v_ag app.pastoral_agendas; v_ant app.pastoral_appointments;
  v_ag_ant app.pastoral_agendas; v_marcou uuid; v_nome text; v_quando text; v_meta jsonb;
begin
  -- sem usuário (migração, tarefa do banco) não há aviso
  if v_ua is null then return null; end if;
  if tg_op = 'INSERT' then
    if new.migrated_from is not null or new.status <> 'scheduled' then return null; end if;
    v_acao := case when new.rescheduled_from is null then 'marcado' else 'remarcado' end;
  else
    -- 'rescheduled' é avisado pela inclusão do horário novo
    if not (new.status = 'cancelled' and old.status is distinct from 'cancelled') then return null; end if;
    v_acao := 'cancelado';
  end if;
  begin
    if new.appointment_date < (now() at time zone private.v39_cal_tz(new.church_id))::date then return null; end if;
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select * into v_ag from app.pastoral_agendas where id = new.agenda_id;
    if new.rescheduled_from is not null then
      select * into v_ant from app.pastoral_appointments where id = new.rescheduled_from and church_id = new.church_id;
      select * into v_ag_ant from app.pastoral_agendas where id = v_ant.agenda_id;
    end if;
    v_quando := to_char(new.appointment_date, 'DD/MM') || ' às ' || to_char(new.start_time, 'HH24:MI');
    v_meta := jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', new.id, 'data', new.appointment_date, 'hora', to_char(new.start_time, 'HH24:MI'));

    if v_ator is distinct from v_ag.person_id then
      perform private.v39_gab_avisar(new.church_id, v_ag.person_id, v_ator, 'gab_' || v_acao,
        case v_acao when 'marcado' then 'Atendimento marcado' when 'remarcado' then 'Atendimento remarcado' else 'Atendimento cancelado' end,
        case v_acao when 'marcado' then 'Novo atendimento em ' when 'remarcado' then 'Atendimento remarcado para ' else 'Atendimento cancelado: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
      -- remarcado para outro pastor: o pastor anterior também fica sabendo que o horário saiu
      if v_acao = 'remarcado' and v_ag_ant.person_id is distinct from v_ag.person_id then
        perform private.v39_gab_avisar(new.church_id, v_ag_ant.person_id, v_ator, 'gab_remarcado', 'Atendimento remarcado',
          'O atendimento de ' || to_char(v_ant.appointment_date, 'DD/MM') || ' às ' || to_char(v_ant.start_time, 'HH24:MI') || ' saiu da sua agenda.',
          'pastoral_appointment', v_ant.id, '', jsonb_build_object('agendaId', v_ant.agenda_id, 'data', v_ant.appointment_date));
      end if;
    elsif v_acao <> 'marcado' then
      -- o próprio pastor remarcou ou cancelou: avisa quem tinha marcado
      select u.person_id into v_marcou from app.user_accounts u
       where u.id = case when v_acao = 'remarcado' then v_ant.booked_by_user_account_id else new.booked_by_user_account_id end;
      select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_ag.person_id;
      perform private.v39_gab_avisar(new.church_id, v_marcou, v_ator, case v_acao when 'remarcado' then 'gab_pastor_remarcou' else 'gab_pastor_cancelou' end,
        case v_acao when 'remarcado' then 'Atendimento remarcado pelo pastor' else 'Atendimento cancelado pelo pastor' end,
        coalesce(v_nome, 'O pastor') || case v_acao when 'remarcado' then ' remarcou um atendimento que você marcou. Novo horário: '
          else ' cancelou um atendimento que você marcou: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
    end if;
  exception when others then
    raise warning 'GAB_3: aviso do atendimento % não enviado: %', new.id, sqlerrm;   -- o aviso nunca impede a marcação
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_bloqueio_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_pastor uuid; v_nome text; v_agora timestamp; r record;
begin
  if v_ua is null or new.migrated or new.kind <> 'unavailable' or new.status <> 'active' then return null; end if;
  begin
    v_agora := now() at time zone private.v39_cal_tz(new.church_id);
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select g.person_id into v_pastor from app.pastoral_agendas g where g.id = new.agenda_id;
    select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_pastor;
    for r in
      with af as (
        select a.id, a.appointment_date, a.start_time, a.booked_by_user_account_id
          from app.pastoral_appointments a
         where a.agenda_id = new.agenda_id and a.status in ('scheduled','confirmed')
           and a.appointment_date between new.date_from and new.date_to and (a.appointment_date + a.start_time) > v_agora
           and (new.time_from is null or (a.start_time < new.time_to and a.end_time > new.time_from))
           -- quem já estava coberto por outro bloqueio ativo já foi avisado
           and not exists (select 1 from app.pastoral_availability v where v.agenda_id = a.agenda_id and v.id <> new.id
                 and v.status = 'active' and v.kind = 'unavailable' and a.appointment_date between v.date_from and v.date_to
                 and (v.time_from is null or (a.start_time < v.time_to and a.end_time > v.time_from)))
      ), sec as (
        select distinct u.person_id from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
         where c.church_id = new.church_id and c.status = 'active' and exists (select 1 from af)
           and private.v39_pode_conta(new.church_id, u.id, 'pastoral.schedule') and not private.v39_pode_conta(new.church_id, u.id, 'pastoral.care')
      ), dest as (
        select s.person_id, af.* from sec s cross join af
        union
        select u.person_id, af.* from af join app.user_accounts u on u.id = af.booked_by_user_account_id
      )
      select d.person_id, count(*) n, min(d.appointment_date) primeira,
             (array_agg(d.id order by d.appointment_date, d.start_time))[1] primeiro
        from dest d where d.person_id is distinct from v_pastor group by d.person_id
    loop
      perform private.v39_gab_avisar(new.church_id, r.person_id, v_ator, 'gab_pastor_bloqueou', 'Atendimento para remarcar',
        'Período bloqueado na agenda de ' || coalesce(v_nome, 'um pastor') || '. ' || case when r.n = 1 then '1 atendimento precisa' else r.n || ' atendimentos precisam' end
          || ' ser remarcado' || case when r.n = 1 then '' else 's' end || ', a partir de ' || to_char(r.primeira, 'DD/MM') || '.',
        'pastoral_availability', new.id, '',
        jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', r.primeiro, 'data', r.primeira, 'aba', 'remarcar'));
    end loop;
  exception when others then
    raise warning 'GAB_3: aviso do bloqueio % não enviado: %', new.id, sqlerrm;
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_lembretes(p_agora timestamptz default now())
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare r record; v_n integer := 0; v_at integer; v_ini time; v_ev integer;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('v39_gab_lembretes', 0)) then return 0; end if;

  for r in
    select a.id, a.church_id, a.agenda_id, a.appointment_date, a.start_time, g.person_id
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     cross join lateral (select (a.appointment_date + a.start_time) at time zone private.v39_cal_tz(a.church_id) as em) x
     where a.status in ('scheduled','confirmed') and a.appointment_date between p_agora::date - 1 and p_agora::date + 2
       and x.em > p_agora and x.em <= p_agora + interval '1 hour'
  loop
    if exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_lembrete', 'Atendimento em até 1 hora',
        'Atendimento às ' || to_char(r.start_time, 'HH24:MI') || '.', 'pastoral_appointment', r.id, '',
        jsonb_build_object('agendaId', r.agenda_id, 'atendimentoId', r.id, 'data', r.appointment_date, 'hora', to_char(r.start_time, 'HH24:MI')));
    end if;
  end loop;

  for r in
    select x.church_id, x.person_id, x.agenda_id, x.tz, (p_agora at time zone x.tz)::date as hoje
      from (select distinct on (g.church_id, g.person_id) g.church_id, g.person_id, g.id as agenda_id, private.v39_cal_tz(g.church_id) as tz
              from app.pastoral_agendas g
             where g.active or exists (select 1 from app.pastoral_appointments f where f.agenda_id = g.id and f.status in ('scheduled','confirmed') and f.appointment_date >= (p_agora at time zone private.v39_cal_tz(g.church_id))::date)
             order by g.church_id, g.person_id, g.active desc, g.created_at desc) x
     where extract(hour from p_agora at time zone x.tz) = 7
  loop
    select count(*), min(a.start_time) into v_at, v_ini
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     where g.church_id = r.church_id and g.person_id = r.person_id and a.appointment_date = r.hoje and a.status in ('scheduled','confirmed');
    -- mesmo critério do alerta de choque na marcação: responsável ou convidado
    select count(*) into v_ev from app.church_events e
     where e.church_id = r.church_id and e.status <> 'cancelled' and coalesce(e.approval_status, '') <> 'rejected'
       and (e.starts_at at time zone r.tz)::date = r.hoje
       and (e.responsible_person_id = r.person_id or exists (select 1 from app.event_invitees i
             where i.church_id = r.church_id and i.source_type = 'church_event' and i.source_id = e.id and i.person_id = r.person_id and i.removed_at is null));
    if v_at + v_ev > 0
       and exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_resumo', 'Sua agenda de hoje',
        'Hoje: ' || concat_ws(' · ',
          case when v_at = 1 then '1 atendimento às ' || to_char(v_ini, 'HH24:MI')
               when v_at > 1 then v_at || ' atendimentos, o primeiro às ' || to_char(v_ini, 'HH24:MI') end,
          case when v_ev = 1 then '1 culto ou evento' when v_ev > 1 then v_ev || ' cultos ou eventos' end) || '.',
        'pastoral_agenda', r.agenda_id, r.hoje::text, jsonb_build_object('agendaId', r.agenda_id, 'data', r.hoje));
    end if;
  end loop;
  return v_n;
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb), private.v39_gab_aviso_atend_trg(),
  private.v39_gab_aviso_bloqueio_trg(), private.v39_gab_lembretes(timestamptz) from public, anon, authenticated
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_atend on app.pastoral_appointments
$cmd$;
execute $cmd$
create trigger gab_aviso_atend after insert or update of status on app.pastoral_appointments
  for each row execute function private.v39_gab_aviso_atend_trg()
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability
$cmd$;
execute $cmd$
create trigger gab_aviso_bloqueio after insert on app.pastoral_availability
  for each row execute function private.v39_gab_aviso_bloqueio_trg()
$cmd$;
execute $cmd$
select cron.schedule('v39-gab-lembretes', '5-59/10 * * * *', 'select private.v39_gab_lembretes()')
$cmd$;
execute $cmd$
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours,
  min_interval_hours, sort_order, is_active, modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed, variables)
values ('gab_agendamento', 'Gabinete: comprovante do atendimento', 'Confirmação do atendimento marcado na agenda pastoral.', 'gabinete',
  'Olá, {nome}! Seu atendimento foi agendado para {data} às {hora}. Guarde esta mensagem.', 'once', 0, 1, 89, true,
  array['manual','automatic'], 'manual', 'event', 'Gabinete › Agendar › Enviar comprovante', null, true, array['nome','data','hora'])
on conflict (code) do update set is_active = true, listed = true
$cmd$;
execute $cmd$
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.v39_inst_my_prof(uuid)',
     $a$ or private.v39_pode(p_church_id, 'institute.care.pastoral')$a$,
     $a$ /* GAB_3: a agenda pastoral saiu do Instituto */$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.b in v) > 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_3: % mudou no banco; revisar o ponto de insercao antes de aplicar', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
$cmd$;
  ok := ok || 'aplicar-2x,';
  perform pg_temp.gab_chk((select count(*) from cron.job where jobname = 'v39-gab-lembretes' and schedule = '5-59/10 * * * *') = 1, 'uma tarefa so');
  perform pg_temp.gab_chk((select count(*) from app.atend_automation_catalog where code = 'gab_agendamento' and default_mode = 'manual') = 1, 'whatsapp desligado por padrao');

  -- 1 pastor, 2 outro pastor, 3 master, 4 secretaria, 5 discipulo + profissional de saude, 6 segunda secretaria
  select array_agg(z.id), array_agg(z.auth_user_id), array_agg(z.person_id), array_agg(z.cua) into acc, au, pe, cua from (
    select ua.id, ua.auth_user_id, ua.person_id, a.id as cua from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
     where ua.status = 'active' and a.ended_at is null order by ua.id limit 6) z;
  perform pg_temp.gab_chk(array_length(acc, 1) = 6 and (select count(distinct x) from unnest(pe) x) = 6, '6 contas');
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id = any (cua) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[1], revocation_reason = 'teste' where church_user_access_id = any (cua) and revoked_at is null;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select cua[v.i], p.id, now() - interval '1 second', 'teste' from (values (1,'pastor'),(2,'pastor'),(3,'master'),(4,'secretary'),(5,'disciple'),(5,'health_professional'),(6,'secretary')) v(i, code)
    join app.access_profiles p on p.code = v.code and p.church_id is null;
  insert into app.pastoral_church_state (church_id) values (c) on conflict (church_id) do nothing;
  update app.pastoral_agendas set active = false where church_id = c and person_id = any (pe) and active;
  insert into app.pastoral_agendas (church_id, person_id, title, slot_minutes, weekly) values (c, pe[1], 'Zz Teste 3 um', 60,
    (select jsonb_agg(jsonb_build_object('dow', x, 'ini', '08:00', 'fim', '18:00')) from generate_series(0, 6) x)) returning id into ag1;
  insert into app.pastoral_agendas (church_id, person_id, title, slot_minutes, weekly) select c, pe[2], 'Zz Teste 3 dois', 60, weekly from app.pastoral_agendas where id = ag1 returning id into ag2;
  d := (now() at time zone private.v39_cal_tz(c))::date + 40;
  insert into app.people (full_name, birth_date) values ('Zz Pessoa Ficticia Tres', current_date - 12000) returning id into pac;
  insert into app.church_people (church_id, person_id, status, started_at) values (c, pac, 'active', current_date);

  -- secretaria marca: so o pastor e avisado
  perform pg_temp.gab_as(au[4]);
  a1 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d, 'hora', '09:00', 'pessoaId', pac, 'autorizou', true, 'responsavel', 'x', 'assunto', 'ASSUNTOSECRETO'))->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_marcado', a1) = 1, 'pastor avisado da marcacao');
  perform pg_temp.gab_chk((select count(*) from app.notifications where source_id = a1) = 1, 'so o pastor');
  perform pg_temp.gab_chk(pg_temp.gab_err_ok(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', a1, 'status', 'confirmed'))), 'confirmar');
  perform pg_temp.gab_chk((select count(*) from app.notifications where source_id = a1) = 1, 'confirmar nao avisa');
  a2 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d, 'hora', '10:00', 'pessoaId', pac))->>'id')::uuid;
  perform app.v39_gab_set_status(c, jsonb_build_object('id', a2, 'status', 'cancelled', 'motivo', 'MOTIVOSECRETO'));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_cancelado', a2) = 1, 'pastor avisado do cancelamento');
  a3 := (app.v39_gab_reschedule(c, jsonb_build_object('id', a1, 'data', d + 1, 'hora', '09:00'))->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_remarcado', a3) = 1 and pg_temp.gab_n(acc[1], 'gab_marcado', a3) = 0, 'pastor avisado da remarcacao');
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_%') = 0, 'quem fez nao e avisado');
  ok := ok || 'secretaria,';

  -- o proprio pastor marca: ninguem e avisado
  perform pg_temp.gab_as(au[1]);
  a1 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d, 'hora', '11:00', 'pessoaId', pac))->>'id')::uuid;
  perform pg_temp.gab_chk((select count(*) from app.notifications where source_id = a1) = 0, 'pastor marcando nao avisa');
  perform app.v39_gab_set_status(c, jsonb_build_object('id', a1, 'status', 'cancelled', 'motivo', 'teste'));
  perform pg_temp.gab_chk((select count(*) from app.notifications where source_id = a1) = 0, 'cancelar o que ele mesmo marcou nao avisa');
  -- pastor remarca e cancela o que a secretaria marcou
  a2 := (app.v39_gab_reschedule(c, jsonb_build_object('id', a3, 'data', d + 2, 'hora', '09:00'))->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_pastor_remarcou', a2) = 1 and pg_temp.gab_n(acc[1], 'gab_%', a2) = 0, 'quem marcou avisado da remarcacao');
  perform pg_temp.gab_as(au[4]);
  a3 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 2, 'hora', '10:00', 'pessoaId', pac))->>'id')::uuid;
  -- remarcacao que falha (horario ocupado) nao avisa e mantem o original
  select count(*) into n from app.notifications where created_at >= now();
  begin
    perform app.v39_gab_reschedule(c, jsonb_build_object('id', a3, 'data', d + 2, 'hora', '09:00'));
    raise exception 'FALHOU remarcacao em horario ocupado passou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if;
  end;
  perform pg_temp.gab_chk((select status from app.pastoral_appointments where id = a3) = 'scheduled' and (select count(*) from app.notifications where created_at >= now()) = n, 'falha sem efeito');
  perform pg_temp.gab_as(au[1]);
  perform app.v39_gab_set_status(c, jsonb_build_object('id', a3, 'status', 'cancelled', 'motivo', 'MOTIVOSECRETO'));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_pastor_cancelou', a3) = 1, 'quem marcou avisado do cancelamento');
  -- secretaria move de um pastor para outro: os dois sabem
  perform pg_temp.gab_as(au[4]);
  a3 := (app.v39_gab_reschedule(c, jsonb_build_object('id', a2, 'agendaId', ag2, 'data', d + 2, 'hora', '15:00'))->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[2], 'gab_remarcado', a3) = 1 and pg_temp.gab_n(acc[1], 'gab_remarcado', a2) = 1, 'troca de pastor');
  ok := ok || 'pastor,';

  -- bloqueio
  b1 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 3, 'hora', '09:00', 'pessoaId', pac))->>'id')::uuid;
  b2 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 3, 'hora', '10:00', 'pessoaId', pac))->>'id')::uuid;
  perform pg_temp.gab_as(au[1]);
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag1, 'tipo', 'unavailable', 'de', d + 3, 'motivo', 'MOTIVOSECRETO'));
  perform pg_temp.gab_chk((r->>'precisaConfirmar')::boolean and pg_temp.gab_n(acc[4], 'gab_pastor_bloqueou') = 0, 'sem confirmar nao avisa');
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag1, 'tipo', 'unavailable', 'de', d + 3, 'motivo', 'MOTIVOSECRETO', 'confirmar', true));
  av := (r->>'id')::uuid;
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_pastor_bloqueou', av) = 1 and pg_temp.gab_n(acc[6], 'gab_pastor_bloqueou', av) = 1, 'quem marcou e secretaria avisados');
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_pastor_bloqueou') + pg_temp.gab_n(acc[2], 'gab_%', av) + pg_temp.gab_n(acc[3], 'gab_%', av) + pg_temp.gab_n(acc[5], 'gab_%') = 0, 'ninguem mais');
  perform pg_temp.gab_chk(exists (select 1 from app.notifications where source_id = av and user_account_id = acc[4] and body like '%2 atendimentos precisam ser remarcados%'), 'texto do bloqueio');
  perform pg_temp.gab_chk((select count(*) from app.pastoral_appointments where id in (b1, b2) and status = 'scheduled') = 2, 'nada cancelado');
  r := app.v39_gab_availability_save(c, jsonb_build_object('agendaId', ag1, 'tipo', 'unavailable', 'de', d + 3, 'confirmar', true));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_pastor_bloqueou') = 1, 'sem repeticao no segundo bloqueio');
  ok := ok || 'bloqueio,';

  -- lembrete e resumo (como a tarefa do banco: sem usuario)
  perform pg_temp.gab_as(au[4]);
  l1 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 5, 'hora', '09:00', 'pessoaId', pac, 'assunto', 'ASSUNTOSECRETO'))->>'id')::uuid;
  l2 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 5, 'hora', '10:00', 'pessoaId', pac))->>'id')::uuid;
  perform pg_temp.gab_as(null);
  insert into app.church_events (church_id, name, event_type, status, responsible_person_id, starts_at)
  values (c, 'Zz Evento Ficticio', 'Evento', 'planned', pe[2], (d + 5 + time '19:00') at time zone private.v39_cal_tz(c));
  perform private.v39_gab_lembretes((d + 5 + time '07:05') at time zone private.v39_cal_tz(c));
  perform private.v39_gab_lembretes((d + 5 + time '07:15') at time zone private.v39_cal_tz(c));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_resumo', ag1) = 1 and exists (select 1 from app.notifications where source_id = ag1 and user_account_id = acc[1] and body like '%2 atendimentos, o primeiro às 09:00%'), 'resumo do pastor uma vez');
  perform pg_temp.gab_chk(exists (select 1 from app.notifications where source_id = ag2 and user_account_id = acc[2] and notification_type = 'gab_resumo' and body like '%ou evento%'), 'resumo com evento');
  perform private.v39_gab_lembretes((d + 5 + time '12:05') at time zone private.v39_cal_tz(c));
  perform private.v39_gab_lembretes((d + 20 + time '07:05') at time zone private.v39_cal_tz(c));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_resumo') = 1, 'fora das 7h ou dia vazio nao tem resumo');
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_lembrete') = 0, 'ainda sem lembrete');
  perform private.v39_gab_lembretes((d + 5 + time '08:05') at time zone private.v39_cal_tz(c));
  perform private.v39_gab_lembretes((d + 5 + time '08:30') at time zone private.v39_cal_tz(c));
  perform private.v39_gab_lembretes((d + 5 + time '08:40') at time zone private.v39_cal_tz(c));
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[1], 'gab_lembrete', l1) = 1 and pg_temp.gab_n(acc[1], 'gab_lembrete', l2) = 0, 'lembrete uma vez, 1 h antes');
  perform pg_temp.gab_chk(pg_temp.gab_n(acc[4], 'gab_lembrete') + pg_temp.gab_n(acc[4], 'gab_resumo') = 0, 'so o pastor');
  ok := ok || 'lembrete,resumo,';

  -- textos e canais: sem nome, assunto ou motivo; prioridade normal; fora do push aberto, do e-mail e do WhatsApp de avisos
  perform pg_temp.gab_chk(not exists (select 1 from app.notifications where notification_type like 'gab\_%' and created_at >= now()
     and (title || ' ' || body ~ 'ASSUNTOSECRETO|MOTIVOSECRETO|Zz Pessoa' or priority <> 'normal' or metadata::text ~ 'SECRETO|Zz Pessoa')), 'texto sem dado sensivel');
  s := pg_get_functiondef('app.v39_push_claim(integer)'::regprocedure);
  perform pg_temp.gab_chk(position('gab' in s) = 0 and position($s$'^(kids_escala|kids_lembrete|min_)'$s$ in s) > 0, 'push generico');
  perform pg_temp.gab_chk(position($s$n.priority = 'high'$s$ in pg_get_functiondef('app.v39_email_avisos_claim(integer)'::regprocedure)) > 0
    and position($s$n.priority = 'high'$s$ in pg_get_functiondef('private.wa_avisos_run()'::regprocedure)) > 0, 'e-mail e whatsapp so os urgentes');
  ok := ok || 'canais,';

  -- WhatsApp: candidatos (so leitura, nada e enfileirado)
  perform pg_temp.gab_chk(exists (select 1 from private.atend_dispatch_candidates(jsonb_populate_record(null::app.atend_automations,
      jsonb_build_object('church_id', c, 'action_code', 'gab_agendamento', 'mode', 'automatic', 'active_since', now() - interval '1 hour'))) x
    where x.ref = 'gab:' || l1 and x.pessoa = pac and x.vars - 'data' - 'hora' = '{}'::jsonb), 'candidato pastoral sem assunto');
  insert into app.institute_agendas (church_id, agenda_type, title, active) values (c, 'pastoral', 'Zz pastoral antiga', false) returning id into iag;
  insert into app.institute_agendas (church_id, agenda_type, title, active) values (c, 'saude', 'Zz saude', false) returning id into ih;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, appointment_date, start_time, status) values (c, iag, pac, d, '09:00', 'scheduled') returning id into ip;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, appointment_date, start_time, status) values (c, ih, pac, d, '10:00', 'scheduled') returning id into is1;
  select string_agg(x.ref, ',') into s from private.atend_dispatch_candidates(jsonb_populate_record(null::app.atend_automations,
      jsonb_build_object('church_id', c, 'action_code', 'inst_agendamento', 'mode', 'automatic', 'active_since', now() - interval '1 hour'))) x;
  perform pg_temp.gab_chk(position('ia:' || is1 in s) > 0 and position('ia:' || ip in s) = 0, 'instituto nao pega agenda pastoral');
  ok := ok || 'whatsapp,';

  -- prontuario e pacientes: saude igual; funcao pastoral sozinha nao abre
  select id into pr5 from app.institute_professionals where church_id = c and person_id = pe[5] limit 1;
  if pr5 is null then insert into app.institute_professionals (church_id, person_id, name, active) values (c, pe[5], 'Zz Saude', true) returning id into pr5;
  else update app.institute_professionals set active = true where id = pr5; end if;
  select id into pr2 from app.institute_professionals where church_id = c and person_id = pe[2] limit 1;
  if pr2 is null then insert into app.institute_professionals (church_id, person_id, name, active) values (c, pe[2], 'Zz Pastor', true) returning id into pr2;
  else update app.institute_professionals set active = true where id = pr2; end if;
  perform pg_temp.gab_as(au[5]);
  perform pg_temp.gab_chk(private.v39_inst_my_prof(c) = pr5, 'saude continua profissional');
  h0 := md5((app.v39_inst_dados(c, d, d))::text);
  perform pg_temp.gab_as(au[2]);
  perform pg_temp.gab_chk(private.v39_inst_my_prof(c) is null, 'pastor sem funcao de saude');
  ok := ok || 'saude,';

execute $rv$
do $r$
declare r record; v text;
begin
  set local lock_timeout = '3s';
  perform cron.unschedule(jobid) from cron.job where jobname = 'v39-gab-lembretes';

  drop trigger if exists gab_aviso_atend on app.pastoral_appointments;
  drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability;
  drop function if exists private.v39_gab_aviso_atend_trg();
  drop function if exists private.v39_gab_aviso_bloqueio_trg();
  drop function if exists private.v39_gab_lembretes(timestamptz);
  drop function if exists private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb);

  for r in select * from (values
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.v39_inst_my_prof(uuid)',
     $a$ or private.v39_pode(p_church_id, 'institute.care.pastoral')$a$,
     $a$ /* GAB_3: a agenda pastoral saiu do Instituto */$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    -- testa o trecho NOVO: o antigo pode estar contido nele
    if position(r.b in v) > 0 then execute replace(v, r.b, r.a);
    elsif position(r.a in v) = 0 then raise exception 'GAB_3 reverter: % mudou no banco; revisar', r.f; end if;
  end loop;

  if exists (select 1 from app.atend_automations where action_code = 'gab_agendamento')
     or exists (select 1 from app.atend_auto_sends where action_code = 'gab_agendamento')
     or exists (select 1 from app.atend_dispatch_facts where action_code = 'gab_agendamento') then
    update app.atend_automation_catalog set is_active = false, listed = false where code = 'gab_agendamento';
  else
    delete from app.atend_automation_catalog where code = 'gab_agendamento';
  end if;
end $r$
$rv$;
execute $rv$
do $r$
declare r record; v text;
begin
  set local lock_timeout = '3s';
  perform cron.unschedule(jobid) from cron.job where jobname = 'v39-gab-lembretes';

  drop trigger if exists gab_aviso_atend on app.pastoral_appointments;
  drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability;
  drop function if exists private.v39_gab_aviso_atend_trg();
  drop function if exists private.v39_gab_aviso_bloqueio_trg();
  drop function if exists private.v39_gab_lembretes(timestamptz);
  drop function if exists private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb);

  for r in select * from (values
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.v39_inst_my_prof(uuid)',
     $a$ or private.v39_pode(p_church_id, 'institute.care.pastoral')$a$,
     $a$ /* GAB_3: a agenda pastoral saiu do Instituto */$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    -- testa o trecho NOVO: o antigo pode estar contido nele
    if position(r.b in v) > 0 then execute replace(v, r.b, r.a);
    elsif position(r.a in v) = 0 then raise exception 'GAB_3 reverter: % mudou no banco; revisar', r.f; end if;
  end loop;

  if exists (select 1 from app.atend_automations where action_code = 'gab_agendamento')
     or exists (select 1 from app.atend_auto_sends where action_code = 'gab_agendamento')
     or exists (select 1 from app.atend_dispatch_facts where action_code = 'gab_agendamento') then
    update app.atend_automation_catalog set is_active = false, listed = false where code = 'gab_agendamento';
  else
    delete from app.atend_automation_catalog where code = 'gab_agendamento';
  end if;
end $r$
$rv$;
  execute fq into r;
  perform pg_temp.gab_chk(r = f0, 'funcoes iguais as de antes: ' || coalesce((select string_agg(k, ', ') from (select coalesce(a.key, b.key) k from jsonb_each(f0) a full join jsonb_each(r) b using (key) where a.value is distinct from b.value) z), ''));
  execute tq into s; perform pg_temp.gab_chk(s = t0, 'gatilhos iguais');
  execute kq into s; perform pg_temp.gab_chk(s = k0, 'catalogo igual');
  execute jq into s; perform pg_temp.gab_chk(s = j0, 'tarefas iguais');
  perform pg_temp.gab_as(au[5]);
  perform pg_temp.gab_chk(private.v39_inst_my_prof(c) = pr5 and md5((app.v39_inst_dados(c, d, d))::text) = h0, 'saude igual antes e depois');
  ok := ok || 'reverter-2x,';
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create or replace function private.v39_gab_avisar(p_church uuid, p_person uuid, p_ator uuid, p_tipo text, p_titulo text, p_texto text,
  p_src_type text, p_src_id uuid, p_chave text, p_meta jsonb)
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if p_person is null or p_person is not distinct from p_ator then return 0; end if;
  if exists (select 1 from app.notifications n join app.user_accounts u on u.id = n.user_account_id
              where n.source_type = p_src_type and n.source_id = p_src_id and n.church_id = p_church and u.person_id = p_person
                and n.notification_type = p_tipo and coalesce(n.metadata->>'chave', '') = coalesce(p_chave, '')) then return 0; end if;
  return private.v39_notify(p_church, p_person, p_tipo, p_titulo, p_texto, p_src_type, p_src_id,
                            coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('chave', coalesce(p_chave, '')), 'normal');
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_atend_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_acao text; v_ag app.pastoral_agendas; v_ant app.pastoral_appointments;
  v_ag_ant app.pastoral_agendas; v_marcou uuid; v_nome text; v_quando text; v_meta jsonb;
begin
  -- sem usuário (migração, tarefa do banco) não há aviso
  if v_ua is null then return null; end if;
  if tg_op = 'INSERT' then
    if new.migrated_from is not null or new.status <> 'scheduled' then return null; end if;
    v_acao := case when new.rescheduled_from is null then 'marcado' else 'remarcado' end;
  else
    -- 'rescheduled' é avisado pela inclusão do horário novo
    if not (new.status = 'cancelled' and old.status is distinct from 'cancelled') then return null; end if;
    v_acao := 'cancelado';
  end if;
  begin
    if new.appointment_date < (now() at time zone private.v39_cal_tz(new.church_id))::date then return null; end if;
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select * into v_ag from app.pastoral_agendas where id = new.agenda_id;
    if new.rescheduled_from is not null then
      select * into v_ant from app.pastoral_appointments where id = new.rescheduled_from and church_id = new.church_id;
      select * into v_ag_ant from app.pastoral_agendas where id = v_ant.agenda_id;
    end if;
    v_quando := to_char(new.appointment_date, 'DD/MM') || ' às ' || to_char(new.start_time, 'HH24:MI');
    v_meta := jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', new.id, 'data', new.appointment_date, 'hora', to_char(new.start_time, 'HH24:MI'));

    if v_ator is distinct from v_ag.person_id then
      perform private.v39_gab_avisar(new.church_id, v_ag.person_id, v_ator, 'gab_' || v_acao,
        case v_acao when 'marcado' then 'Atendimento marcado' when 'remarcado' then 'Atendimento remarcado' else 'Atendimento cancelado' end,
        case v_acao when 'marcado' then 'Novo atendimento em ' when 'remarcado' then 'Atendimento remarcado para ' else 'Atendimento cancelado: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
      -- remarcado para outro pastor: o pastor anterior também fica sabendo que o horário saiu
      if v_acao = 'remarcado' and v_ag_ant.person_id is distinct from v_ag.person_id then
        perform private.v39_gab_avisar(new.church_id, v_ag_ant.person_id, v_ator, 'gab_remarcado', 'Atendimento remarcado',
          'O atendimento de ' || to_char(v_ant.appointment_date, 'DD/MM') || ' às ' || to_char(v_ant.start_time, 'HH24:MI') || ' saiu da sua agenda.',
          'pastoral_appointment', v_ant.id, '', jsonb_build_object('agendaId', v_ant.agenda_id, 'data', v_ant.appointment_date));
      end if;
    elsif v_acao <> 'marcado' then
      -- o próprio pastor remarcou ou cancelou: avisa quem tinha marcado
      select u.person_id into v_marcou from app.user_accounts u
       where u.id = case when v_acao = 'remarcado' then v_ant.booked_by_user_account_id else new.booked_by_user_account_id end;
      select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_ag.person_id;
      perform private.v39_gab_avisar(new.church_id, v_marcou, v_ator, case v_acao when 'remarcado' then 'gab_pastor_remarcou' else 'gab_pastor_cancelou' end,
        case v_acao when 'remarcado' then 'Atendimento remarcado pelo pastor' else 'Atendimento cancelado pelo pastor' end,
        coalesce(v_nome, 'O pastor') || case v_acao when 'remarcado' then ' remarcou um atendimento que você marcou. Novo horário: '
          else ' cancelou um atendimento que você marcou: ' end || v_quando || '.',
        'pastoral_appointment', new.id, '', v_meta);
    end if;
  exception when others then
    raise warning 'GAB_3: aviso do atendimento % não enviado: %', new.id, sqlerrm;   -- o aviso nunca impede a marcação
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_aviso_bloqueio_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ua uuid := app.current_user_account_id(); v_ator uuid; v_pastor uuid; v_nome text; v_agora timestamp; r record;
begin
  if v_ua is null or new.migrated or new.kind <> 'unavailable' or new.status <> 'active' then return null; end if;
  begin
    v_agora := now() at time zone private.v39_cal_tz(new.church_id);
    select person_id into v_ator from app.user_accounts where id = v_ua;
    select g.person_id into v_pastor from app.pastoral_agendas g where g.id = new.agenda_id;
    select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = v_pastor;
    for r in
      with af as (
        select a.id, a.appointment_date, a.start_time, a.booked_by_user_account_id
          from app.pastoral_appointments a
         where a.agenda_id = new.agenda_id and a.status in ('scheduled','confirmed')
           and a.appointment_date between new.date_from and new.date_to and (a.appointment_date + a.start_time) > v_agora
           and (new.time_from is null or (a.start_time < new.time_to and a.end_time > new.time_from))
           -- quem já estava coberto por outro bloqueio ativo já foi avisado
           and not exists (select 1 from app.pastoral_availability v where v.agenda_id = a.agenda_id and v.id <> new.id
                 and v.status = 'active' and v.kind = 'unavailable' and a.appointment_date between v.date_from and v.date_to
                 and (v.time_from is null or (a.start_time < v.time_to and a.end_time > v.time_from)))
      ), sec as (
        select distinct u.person_id from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
         where c.church_id = new.church_id and c.status = 'active' and exists (select 1 from af)
           and private.v39_pode_conta(new.church_id, u.id, 'pastoral.schedule') and not private.v39_pode_conta(new.church_id, u.id, 'pastoral.care')
      ), dest as (
        select s.person_id, af.* from sec s cross join af
        union
        select u.person_id, af.* from af join app.user_accounts u on u.id = af.booked_by_user_account_id
      )
      select d.person_id, count(*) n, min(d.appointment_date) primeira,
             (array_agg(d.id order by d.appointment_date, d.start_time))[1] primeiro
        from dest d where d.person_id is distinct from v_pastor group by d.person_id
    loop
      perform private.v39_gab_avisar(new.church_id, r.person_id, v_ator, 'gab_pastor_bloqueou', 'Atendimento para remarcar',
        'Período bloqueado na agenda de ' || coalesce(v_nome, 'um pastor') || '. ' || case when r.n = 1 then '1 atendimento precisa' else r.n || ' atendimentos precisam' end
          || ' ser remarcado' || case when r.n = 1 then '' else 's' end || ', a partir de ' || to_char(r.primeira, 'DD/MM') || '.',
        'pastoral_availability', new.id, '',
        jsonb_build_object('agendaId', new.agenda_id, 'atendimentoId', r.primeiro, 'data', r.primeira, 'aba', 'remarcar'));
    end loop;
  exception when others then
    raise warning 'GAB_3: aviso do bloqueio % não enviado: %', new.id, sqlerrm;
  end;
  return null;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_lembretes(p_agora timestamptz default now())
returns integer language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare r record; v_n integer := 0; v_at integer; v_ini time; v_ev integer;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('v39_gab_lembretes', 0)) then return 0; end if;

  for r in
    select a.id, a.church_id, a.agenda_id, a.appointment_date, a.start_time, g.person_id
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     cross join lateral (select (a.appointment_date + a.start_time) at time zone private.v39_cal_tz(a.church_id) as em) x
     where a.status in ('scheduled','confirmed') and a.appointment_date between p_agora::date - 1 and p_agora::date + 2
       and x.em > p_agora and x.em <= p_agora + interval '1 hour'
  loop
    if exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_lembrete', 'Atendimento em até 1 hora',
        'Atendimento às ' || to_char(r.start_time, 'HH24:MI') || '.', 'pastoral_appointment', r.id, '',
        jsonb_build_object('agendaId', r.agenda_id, 'atendimentoId', r.id, 'data', r.appointment_date, 'hora', to_char(r.start_time, 'HH24:MI')));
    end if;
  end loop;

  for r in
    select x.church_id, x.person_id, x.agenda_id, x.tz, (p_agora at time zone x.tz)::date as hoje
      from (select distinct on (g.church_id, g.person_id) g.church_id, g.person_id, g.id as agenda_id, private.v39_cal_tz(g.church_id) as tz
              from app.pastoral_agendas g
             where g.active or exists (select 1 from app.pastoral_appointments f where f.agenda_id = g.id and f.status in ('scheduled','confirmed') and f.appointment_date >= (p_agora at time zone private.v39_cal_tz(g.church_id))::date)
             order by g.church_id, g.person_id, g.active desc, g.created_at desc) x
     where extract(hour from p_agora at time zone x.tz) = 7
  loop
    select count(*), min(a.start_time) into v_at, v_ini
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id
     where g.church_id = r.church_id and g.person_id = r.person_id and a.appointment_date = r.hoje and a.status in ('scheduled','confirmed');
    -- mesmo critério do alerta de choque na marcação: responsável ou convidado
    select count(*) into v_ev from app.church_events e
     where e.church_id = r.church_id and e.status <> 'cancelled' and coalesce(e.approval_status, '') <> 'rejected'
       and (e.starts_at at time zone r.tz)::date = r.hoje
       and (e.responsible_person_id = r.person_id or exists (select 1 from app.event_invitees i
             where i.church_id = r.church_id and i.source_type = 'church_event' and i.source_id = e.id and i.person_id = r.person_id and i.removed_at is null));
    if v_at + v_ev > 0
       and exists (select 1 from app.user_accounts u where u.person_id = r.person_id and private.v39_pode_conta(r.church_id, u.id, 'pastoral.care')) then
      v_n := v_n + private.v39_gab_avisar(r.church_id, r.person_id, null, 'gab_resumo', 'Sua agenda de hoje',
        'Hoje: ' || concat_ws(' · ',
          case when v_at = 1 then '1 atendimento às ' || to_char(v_ini, 'HH24:MI')
               when v_at > 1 then v_at || ' atendimentos, o primeiro às ' || to_char(v_ini, 'HH24:MI') end,
          case when v_ev = 1 then '1 culto ou evento' when v_ev > 1 then v_ev || ' cultos ou eventos' end) || '.',
        'pastoral_agenda', r.agenda_id, r.hoje::text, jsonb_build_object('agendaId', r.agenda_id, 'data', r.hoje));
    end if;
  end loop;
  return v_n;
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb), private.v39_gab_aviso_atend_trg(),
  private.v39_gab_aviso_bloqueio_trg(), private.v39_gab_lembretes(timestamptz) from public, anon, authenticated
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_atend on app.pastoral_appointments
$cmd$;
execute $cmd$
create trigger gab_aviso_atend after insert or update of status on app.pastoral_appointments
  for each row execute function private.v39_gab_aviso_atend_trg()
$cmd$;
execute $cmd$
drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability
$cmd$;
execute $cmd$
create trigger gab_aviso_bloqueio after insert on app.pastoral_availability
  for each row execute function private.v39_gab_aviso_bloqueio_trg()
$cmd$;
execute $cmd$
select cron.schedule('v39-gab-lembretes', '5-59/10 * * * *', 'select private.v39_gab_lembretes()')
$cmd$;
execute $cmd$
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours,
  min_interval_hours, sort_order, is_active, modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed, variables)
values ('gab_agendamento', 'Gabinete: comprovante do atendimento', 'Confirmação do atendimento marcado na agenda pastoral.', 'gabinete',
  'Olá, {nome}! Seu atendimento foi agendado para {data} às {hora}. Guarde esta mensagem.', 'once', 0, 1, 89, true,
  array['manual','automatic'], 'manual', 'event', 'Gabinete › Agendar › Enviar comprovante', null, true, array['nome','data','hora'])
on conflict (code) do update set is_active = true, listed = true
$cmd$;
execute $cmd$
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.v39_inst_my_prof(uuid)',
     $a$ or private.v39_pode(p_church_id, 'institute.care.pastoral')$a$,
     $a$ /* GAB_3: a agenda pastoral saiu do Instituto */$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.b in v) > 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_3: % mudou no banco; revisar o ponto de insercao antes de aplicar', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
$cmd$;
  ok := ok || 'reaplicar';
  raise exception 'TESTE GAB_3 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
