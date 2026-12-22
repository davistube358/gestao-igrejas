-- IO_CRON_1: espacar e desencontrar as tarefas do pg_cron para poupar Disk IO (incidente 22/12/2026).
do $t$
declare r record; v_id bigint; v_n int := 0; v_res text;
begin
  for r in select * from (values
      ('select private.atend_tick()','*/2 * * * *'),
      ('select private.push_tick()','1-59/2 * * * *'),
      ('select private.v39_agenda_lembretes()','3-59/5 * * * *'),
      ('select private.atend_dispatch_tick()','2-59/5 * * * *'),
      ('select private.v39_kids_schedule_reminders()','4-59/10 * * * *'),
      ('select private.v39_gc_ciclo()','6-59/10 * * * *'),
      ('select private.v39_min_schedule_reminders()','8-59/10 * * * *'),
      ('select private.v39_sp_lembretes()','9-59/10 * * * *')) as x(cmd, sched)
  loop
    select jobid into strict v_id from cron.job where command = r.cmd;
    perform cron.alter_job(v_id, schedule := r.sched);
    v_n := v_n + 1;
  end loop;
  select string_agg(replace(replace(command,'select private.',''),'()','') || ' = ' || schedule, '; ' order by jobid) into v_res
    from cron.job where command in ('select private.atend_tick()','select private.push_tick()','select private.v39_agenda_lembretes()','select private.atend_dispatch_tick()','select private.v39_kids_schedule_reminders()','select private.v39_gc_ciclo()','select private.v39_min_schedule_reminders()','select private.v39_sp_lembretes()');
  raise exception 'TESTE IO_CRON_1 CONCLUIDO (nada foi gravado): % tarefas. %', v_n, v_res;
end
$t$;
