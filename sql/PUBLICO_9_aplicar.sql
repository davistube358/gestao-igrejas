-- PUBLICO_9 · evento cujo comunicado e para a igreja toda tambem aparece na pagina publica,
-- APLICADO em 22/12/2026.
-- mesmo com "Quem ve" restrito a ministerio. O texto do comunicado so aparece depois de enviado.
do $p$
declare d text; n text;
begin
  d := pg_get_functiondef('private.v39_pub_events(uuid)'::regprocedure);
  if position('atend_broadcasts' in d) > 0 then return; end if;
  n := replace(d, $a$e.visibility = 'church'$a$, $b$(e.visibility = 'church' or exists (select 1 from app.atend_broadcasts b where b.church_id = e.church_id and b.source_type = 'church_event' and b.source_id = e.id and b.audience = 'all' and b.status in ('scheduled','sent')))$b$);
  if n = d then raise exception 'PUBLICO_9: trecho nao encontrado em v39_pub_events'; end if;
  execute n;
end $p$;
