-- CULTO_FECHA_1: desliga o cron e remove as funções e o ponto de envio. Avisos já criados ficam no histórico.
do $r$
begin
  perform cron.unschedule('v39-culto-fecha');
  drop function private.v39_culto_fecha_tick(timestamptz);
  drop function private.v39_culto_fecha_pendentes(timestamptz);
  update app.atend_automation_catalog set is_active = false, listed = false where code = 'culto_fechar';
  update app.atend_automations set mode = 'manual' where action_code = 'culto_fechar';
end $r$;
