-- TESTE PUBLICO_8 (nada e gravado: o bloco termina em erro de proposito).
do $t$
declare v_ch uuid; u uuid; d text; n text; a jsonb; res text := ''; e_pass uuid; e_fut uuid; b_form uuid; b_venc uuid;
begin
  execute $ddl$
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
$ddl$;
  d := pg_get_functiondef('private.v39_pub_events(uuid)'::regprocedure);
  if position('coalesce(e.ends_at, e.starts_at) > now()' in d) = 0 then
    n := replace(d, $a$coalesce(e.ends_at, e.starts_at) >= now() - interval '2 hours'$a$, $b$coalesce(e.ends_at, e.starts_at) > now()$b$);
    if n = d then raise exception 'PUBLICO_8: trecho nao encontrado em v39_pub_events'; end if;
    execute n;
  end if;
  select id into v_ch from app.churches where slug = 'viver-church-matao';
  select created_by_user_account_id into u from app.atend_broadcasts where church_id = v_ch limit 1;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, visibility, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, 'T-ev-passou', event_type, now() - interval '3 hours', now() - interval '1 minute', 'open', 'church', u, u from app.church_events where church_id = v_ch limit 1 returning id into e_pass;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, visibility, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, 'T-ev-futuro', event_type, now() + interval '2 days', null, 'open', 'church', u, u from app.church_events where church_id = v_ch limit 1 returning id into e_fut;
  insert into app.atend_broadcasts (church_id, title, body, audience, status, scheduled_at, started_at, source_type, source_id, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, x.t, 'x', 'all', 'sent', now(), now(), x.st, x.sid, u, u from (values
    ('T-passou', 'church_event', e_pass), ('T-futuro', 'church_event', e_fut), ('T-solto', null::text, null::uuid), ('T-inscricao', null, null), ('T-vencida', null, null)) x(t, st, sid);
  select id into b_form from app.atend_broadcasts where church_id = v_ch and title = 'T-inscricao';
  select id into b_venc from app.atend_broadcasts where church_id = v_ch and title = 'T-vencida';
  insert into app.com_forms (root_id, church_id, is_active, ask_type, answer_until, updated_by_user_account_id)
  values (b_form, v_ch, true, 'participar', current_date + 1, u), (b_venc, v_ch, true, 'participar', current_date - 1, u);
  select coalesce(jsonb_agg(k.titulo), '[]') into a from private.v39_pub_coms(v_ch) k;
  if not a ? 'T-futuro' or not a ? 'T-inscricao' then raise exception 'FALHOU T1: %', a; end if; res := res || 'T1 ';
  if a ?| array['T-passou','T-solto','T-vencida'] then raise exception 'FALHOU T2: %', a; end if; res := res || 'T2 ';
  if exists (select 1 from private.v39_pub_events(v_ch) k where k.id = e_pass) or not exists (select 1 from private.v39_pub_events(v_ch) k where k.id = e_fut) then raise exception 'FALHOU T3'; end if; res := res || 'T3';
  raise exception 'TESTE PUBLICO_8 CONCLUIDO (nada foi gravado): % / hoje ficam: %', res, (select jsonb_agg(x) from jsonb_array_elements_text(a) x where x not like 'T-%');
end $t$;
