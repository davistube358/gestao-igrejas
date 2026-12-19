-- MIN_ESC_2 · REVERTER · desliga o job e remove a função. Os avisos já gravados ficam.
begin;
do $c$
begin
  if to_regclass('cron.job') is not null and exists (select 1 from cron.job where jobname = 'v39-min-lembretes') then
    perform cron.unschedule('v39-min-lembretes');
  end if;
end $c$;
drop function if exists private.v39_min_schedule_reminders();
commit;
select not exists (select 1 from pg_proc where proname = 'v39_min_schedule_reminders') as funcao_removida;
