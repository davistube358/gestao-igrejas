-- EVENTO_IMG_1: a pagina publica traz a imagem da mensagem do evento (so as marcadas para a igreja toda). Nao cria nem apaga dados.
do $m$
declare d text; n text;
begin
  d := pg_get_functiondef('app.edge_public_page(text)'::regprocedure);
  if position('em.source_id = x.id' in d) = 0 then
    n := replace(d, '''local'', x.local) order by x.inicio)', '''local'', x.local, ''imagemPath'', (select em.image_path from app.church_event_messages em where em.church_id = c.id and em.source_type = ''church_event'' and em.source_id = x.id and em.audience = ''all'' and em.image_path is not null order by em.updated_at desc limit 1)) order by x.inicio)');
    if n = d then raise exception 'EVENTO_IMG_1: trecho dos eventos nao encontrado'; end if;
    execute n;
  end if;
end $m$;
