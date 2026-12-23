-- GAB_3 · reverter: tira a tarefa, os gatilhos e as funções da GAB_3 e restaura as definições anteriores.
-- Nada é apagado: avisos já criados ficam; a ação de WhatsApp só é removida se nunca foi configurada nem usada
-- (senão fica desligada e fora da lista). Rodar antes de um eventual GAB_1_reverter. Rodar o arquivo inteiro de uma vez.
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
     $a$elsif a.action_code = 'est_comprovante' then$a$,
     $a$elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then$a$),
    ('private.atend_dispatch_candidates(app.atend_automations)',
     $a$and i.appointment_date >= v_today and i.created_at >= v_since;$a$,
     $a$and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */$a$),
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
end $r$;
