-- TESTE PUBLICO_9 (nada e gravado: o bloco termina em erro de proposito).
do $t$
declare v_ch uuid; a jsonb;
begin
  declare d text; n text;
begin
  d := pg_get_functiondef('private.v39_pub_events(uuid)'::regprocedure);
  n := replace(d, $a$e.visibility = 'church'$a$, $b$(e.visibility = 'church' or exists (select 1 from app.atend_broadcasts b where b.church_id = e.church_id and b.source_type = 'church_event' and b.source_id = e.id and b.audience = 'all' and b.status in ('scheduled','sent')))$b$);
  if n = d then raise exception 'PUBLICO_9: trecho nao encontrado em v39_pub_events'; end if;
  execute n;
end;
  select id into v_ch from app.churches where slug = 'viver-church-matao';
  select coalesce(jsonb_agg(k.nome order by k.inicio), '[]') into a from private.v39_pub_events(v_ch) k;
  if not a ? 'CULTO DA VIRADA 2027' then raise exception 'FALHOU T1: %', a; end if;
  if exists (select 1 from private.v39_pub_events(v_ch) k join app.church_events e on e.id = k.id where e.parent_event_id is not null or e.view_person_ids is not null
             or (e.visibility <> 'church' and not exists (select 1 from app.atend_broadcasts b where b.source_id = e.id and b.audience = 'all' and b.status in ('scheduled','sent'))))
    then raise exception 'FALHOU T2: %', a; end if;
  raise exception 'TESTE PUBLICO_9 CONCLUIDO (nada foi gravado): T1 T2 / eventos na pagina: %', a;
end $t$;
