-- AGENDA_1_reverter: volta as funções como eram e retira o pausar/retomar. Conferido no T7 do teste.
-- Recusa se houver envio pausado.
begin;
-- ===== AGENDA_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_broadcasts where status = 'paused') then
    raise exception 'AGENDA_1 reverter: há envios pausados; retome ou cancele antes de reverter';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'AGENDA_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'',''paused'') and not', 'if b.status not in (''scheduled'',''sending'') and not', '1']);
select pg_temp.troca('app.atend_queue_cancel_all(uuid,text)'::regprocedure, array[
  '(status in (''scheduled'',''sending'',''paused'') or', '(status in (''scheduled'',''sending'') or', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''motivoCancelamento'', b.cancel_reason, ''pausadoEm'', b.paused_at, ''pausadoDe'', b.paused_from,', '''motivoCancelamento'', b.cancel_reason,', '1',
  'case when b.status in (''scheduled'',''sending'',''paused'') then greatest', 'case when b.status in (''scheduled'',''sending'') then greatest', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'elsif b.id is not null and b.status in (''sending'',''paused'') then', 'elsif b.id is not null and b.status = ''sending'' then', '1',
  'elsif b.id is not null and b.status in (''scheduled'',''sending'',''paused'') then', 'elsif b.id is not null and b.status in (''scheduled'',''sending'') then', '1']);

drop function app.atend_broadcast_pause(uuid, uuid);
drop function app.atend_broadcast_resume(uuid, uuid);
alter table app.atend_broadcasts drop constraint atend_broadcasts_paused_check;
alter table app.atend_broadcasts drop constraint atend_broadcasts_status_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_status_check check (status in ('scheduled','sending','sent','cancelled'));
alter table app.atend_broadcasts drop column paused_by_user_account_id, drop column paused_from, drop column paused_at;

commit;
