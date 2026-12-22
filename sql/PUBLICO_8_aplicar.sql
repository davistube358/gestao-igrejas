-- PUBLICO_8 · pagina publica so mostra o que esta no prazo.
-- APLICADO em 22/12/2026.

-- So aparece o que ainda esta no prazo:
--  evento (ou comunicado de evento): ate a hora de terminar (sem hora de termino, ate comecar);
--  comunicado com inscricao: ate a data limite para responder;
--  comunicado solto, sem data nenhuma: nao aparece (nao da para saber se ja passou).
create or replace function private.v39_pub_coms(p_church_id uuid)
returns table(id uuid, titulo text, texto text, enviado timestamptz, evento_id uuid, inicio timestamptz, local text, imagem text, bucket text)
language sql stable security definer set search_path = pg_catalog, app as $f$
  select * from (
    select distinct on (coalesce(b.source_id, b.com_root, b.id))
           coalesce(b.source_id, b.com_root, b.id), b.title,
           left(btrim(regexp_replace(regexp_replace(coalesce(b.body, ''), '(ol[aá][ ,]*)?\{nome\}[ ]*[!,.:]?', '', 'gi'), '\{[a-z_]+\}', '', 'gi'), E' \n\r\t'), 1500),
           coalesce(b.started_at, b.finished_at, b.scheduled_at) as enviado,
           e.id, e.starts_at, e.location_text,
           coalesce(b.image_path, case when b.media_kind = 'image' then b.media_path end),
           case when b.image_path is not null then '2gather-media' else '2gather-comunicados' end
      from app.atend_broadcasts b
      left join app.church_events e on b.source_type = 'church_event' and e.id = b.source_id and e.church_id = b.church_id
      left join app.com_forms f on f.root_id = coalesce(b.com_root, b.id) and f.church_id = b.church_id
     where b.church_id = p_church_id and b.audience = 'all' and b.status = 'sent'
       and (f.answer_until is null or f.answer_until >= current_date)
       and case when b.source_type = 'church_event'
                then e.id is not null and e.status in ('planned','open') and coalesce(e.ends_at, e.starts_at) > now()
                else f.answer_until is not null end
     order by coalesce(b.source_id, b.com_root, b.id), coalesce(b.started_at, b.finished_at, b.scheduled_at) desc
  ) x order by enviado desc limit 10
$f$;

do $p$
declare d text; n text;
begin
  d := pg_get_functiondef('private.v39_pub_events(uuid)'::regprocedure);
  if position('coalesce(e.ends_at, e.starts_at) > now()' in d) = 0 then
    n := replace(d, $a$coalesce(e.ends_at, e.starts_at) >= now() - interval '2 hours'$a$, $b$coalesce(e.ends_at, e.starts_at) > now()$b$);
    if n = d then raise exception 'PUBLICO_8: trecho nao encontrado em v39_pub_events'; end if;
    execute n;
  end if;
end $p$;
