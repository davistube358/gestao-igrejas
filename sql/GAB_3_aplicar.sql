-- GAB_3 · avisos da agenda pastoral (sino e push), lembrete 1 h antes, resumo às 7h, WhatsApp pastoral (desligado) e
-- prontuário/pacientes do Instituto só para a função de saúde. Pré-requisito: GAB_1, GAB_2_virada e GAB_2B.
-- Os avisos gab_* têm prioridade normal (não vão para e-mail nem para o WhatsApp de avisos), não entram na lista de
-- textos abertos do push e não levam nome de pessoa atendida, assunto nem motivo. Rodar o arquivo inteiro de uma vez.
set local lock_timeout = '3s';

--#
-- um aviso por destinatário, tipo e item; quem fez a ação (p_ator) não recebe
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
end $f$;

--#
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
end $f$;

--#
-- pastor bloqueia período com atendimentos: um aviso por pessoa (quem marcou e Secretaria). Nada é cancelado.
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
end $f$;

--#
-- tarefa do banco: lembrete 1 h antes e resumo do dia às 7h (fuso da igreja). p_agora existe para o teste.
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
end $f$;

--#
revoke all on function private.v39_gab_avisar(uuid,uuid,uuid,text,text,text,text,uuid,text,jsonb), private.v39_gab_aviso_atend_trg(),
  private.v39_gab_aviso_bloqueio_trg(), private.v39_gab_lembretes(timestamptz) from public, anon, authenticated;

--#
drop trigger if exists gab_aviso_atend on app.pastoral_appointments;

--#
create trigger gab_aviso_atend after insert or update of status on app.pastoral_appointments
  for each row execute function private.v39_gab_aviso_atend_trg();

--#
drop trigger if exists gab_aviso_bloqueio on app.pastoral_availability;

--#
create trigger gab_aviso_bloqueio after insert on app.pastoral_availability
  for each row execute function private.v39_gab_aviso_bloqueio_trg();

--#
-- a cada 10 min, no minuto 5 (fora dos minutos das outras tarefas de 10 em 10, IO_CRON_1); com o mesmo nome, só atualiza
select cron.schedule('v39-gab-lembretes', '5-59/10 * * * *', 'select private.v39_gab_lembretes()');

--#
-- WhatsApp: ação própria, desligada (manual) até a igreja ligar em Mensagens; sem assunto no texto
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours,
  min_interval_hours, sort_order, is_active, modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed, variables)
values ('gab_agendamento', 'Gabinete: comprovante do atendimento', 'Confirmação do atendimento marcado na agenda pastoral.', 'gabinete',
  'Olá, {nome}! Seu atendimento foi agendado para {data} às {hora}. Guarde esta mensagem.', 'once', 0, 1, 89, true,
  array['manual','automatic'], 'manual', 'event', 'Gabinete › Agendar › Enviar comprovante', null, true, array['nome','data','hora'])
on conflict (code) do update set is_active = true, listed = true;

--#
-- trocas pontuais nas definições atuais do banco (o texto novo é sempre conferido antes do antigo)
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
end $f$;
