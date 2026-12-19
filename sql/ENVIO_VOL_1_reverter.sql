-- ENVIO_VOL_1: volta ao limite único do número. A tabela atend_day_limits fica (histórico).
do $p$
declare d text;
begin
  d := pg_get_functiondef('private.atend_broadcast_run()'::regprocedure);
  execute replace(d, 'least(100, private.atend_day_limit(b.church_id, private.atend_church_today(b.church_id), k.daily_auto_limit) - (', 'least(100, k.daily_auto_limit - (');
  d := pg_get_functiondef('app.edge_atend_enqueue_auto(uuid,text,uuid,text,text,timestamptz)'::regprocedure);
  execute replace(d, 'if v_n >= private.atend_day_limit(p_church_id, private.atend_church_today(p_church_id), k.daily_auto_limit) then', 'if v_n >= k.daily_auto_limit then');
end $p$;
drop function app.atend_volume(uuid, uuid);
drop function app.atend_day_limit_set(uuid, date, integer, text);
