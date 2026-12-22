-- TESTE PUBLICO_7 (nada e gravado: o bloco termina em erro de proposito).
do $t$
declare v_ch uuid; v_ev uuid; v_old uuid; p jsonb; a jsonb; res text := ''; u uuid;
begin
  execute $ddl$
-- comunicados enviados para a igreja toda (audience = 'all'), para os cards "Vem ai" da pagina publica.
-- Comunicado de evento sai quando o evento termina; o avulso fica 7 dias. Agendado ou cancelado nao aparece.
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
     where b.church_id = p_church_id and b.audience = 'all' and b.status = 'sent'
       and case when b.source_type = 'church_event'
                then e.id is not null and e.status in ('planned','open') and coalesce(e.ends_at, e.starts_at) >= now() - interval '2 hours'
                else coalesce(b.started_at, b.finished_at, b.scheduled_at) >= now() - interval '7 days' end
     order by coalesce(b.source_id, b.com_root, b.id), coalesce(b.started_at, b.finished_at, b.scheduled_at) desc
  ) x order by enviado desc limit 10
$f$;
$ddl$;

declare r record; d text; n text;
begin
  for r in select * from (values
    ('app.edge_public_page(text)', $a$'primeiraVez', v->>'primeiraVez',$a$,
     $b$'comunicados', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'titulo', k.titulo, 'texto', k.texto, 'data', k.enviado, 'eventoId', k.evento_id, 'inicio', k.inicio, 'local', k.local, 'imagemPath', k.imagem, 'bucket', k.bucket) order by k.enviado desc) from private.v39_pub_coms(c.id) k where not coalesce(v->'ocultos', '[]'::jsonb) ? k.id::text), '[]'::jsonb), 'primeiraVez', v->>'primeiraVez',$b$),
    ('app.v39_public_page_get(uuid)', $a$'grupos', coalesce($a$,
     $b$'comunicados', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'titulo', k.titulo, 'data', k.enviado) order by k.enviado desc) from private.v39_pub_coms(p_church_id) k), '[]'::jsonb), 'grupos', coalesce($b$)
  ) x(fn, de, para) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position('private.v39_pub_coms' in d) > 0 then continue; end if;
    n := replace(d, r.de, r.para);
    if n = d then raise exception 'PUBLICO_7: trecho nao encontrado em %', r.fn; end if;
    execute n;
  end loop;
end;
  execute $ddl2$
-- WhatsApp dos cards "Vem ai": o numero informado na configuracao; vazio = o numero conectado no Atendimento.
create or replace function private.v39_pub_whats(p_church_id uuid) returns text
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case when length(n) in (10, 11) then '55' || n else n end from (
    select regexp_replace(coalesce(
      nullif(private.v39_pub_cfg(p_church_id)->>'whatsapp', ''),
      (select a.connected_number from app.atend_channels a where a.church_id = p_church_id and a.is_active and a.connection_status = 'connected' order by a.updated_at desc limit 1),
      ''), '\D', '', 'g') as n) x
$f$;
$ddl2$;

declare r record; d text; n text;
begin
  for r in select * from (values
    ('app.edge_public_page(text)', $a$'primeiraVez', v->>'primeiraVez',$a$, $b$'whatsapp', private.v39_pub_whats(c.id), 'primeiraVez', v->>'primeiraVez',$b$, 'private.v39_pub_whats'),
    ('app.v39_public_page_get(uuid)', $a$'grupos', coalesce($a$, $b$'whatsappAuto', (select a.connected_number from app.atend_channels a where a.church_id = p_church_id and a.is_active and a.connection_status = 'connected' order by a.updated_at desc limit 1), 'grupos', coalesce($b$, 'whatsappAuto'),
    ('app.v39_public_page_save(uuid,jsonb)', $a$'ocultos', v_oc,$a$, $b$'whatsapp', case when p ? 'whatsapp' then regexp_replace(coalesce(p->>'whatsapp', ''), '\D', '', 'g') else coalesce(v_old->>'whatsapp', '') end, 'ocultos', v_oc,$b$, 'v_old->>''whatsapp'''),
    ('app.v39_public_page_save(uuid,jsonb)', $a$  v_chave := btrim($a$, $b$  if length(regexp_replace(coalesce(p->>'whatsapp', ''), '\D', '', 'g')) not in (0, 10, 11, 12, 13) then perform app.raise_domain_error('PUBLICO_TEXTO', 'WhatsApp: informe o numero com DDD'); end if;
  v_chave := btrim($b$, 'informe o numero com DDD')
  ) x(fn, de, para, marca) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position(r.marca in d) > 0 then continue; end if;
    n := replace(d, r.de, r.para);
    if n = d then raise exception 'PUBLICO_7: trecho nao encontrado em %', r.fn; end if;
    execute n;
  end loop;
end;
  select id into v_ch from app.churches where slug = 'viver-church-matao';
  select created_by_user_account_id into u from app.atend_broadcasts where church_id = v_ch limit 1;
  insert into app.atend_broadcasts (church_id, title, body, audience, status, scheduled_at, started_at, created_by_user_account_id, updated_by_user_account_id)
  select v_ch, x.t, x.b, x.a, x.s, now() - x.q, case when x.s = 'sent' then now() - x.q end, u, u from (values
    ('T-todos', 'Olá, {nome}! Venha {outro}domingo', 'all', 'sent', interval '1 hour'),
    ('T-membros', 'x', 'members', 'sent', interval '1 hour'),
    ('T-agendado', 'x', 'all', 'scheduled', interval '-1 day'),
    ('T-velho', 'x', 'all', 'sent', interval '8 days')) x(t, b, a, s, q);
  p := app.edge_public_page('viver-church-matao');
  a := p->'comunicados';
  if not exists (select 1 from jsonb_array_elements(a) j where j->>'titulo' = 'T-todos') then raise exception 'FALHOU T1: %', a; end if; res := res || 'T1 ';
  if exists (select 1 from jsonb_array_elements(a) j where j->>'titulo' in ('T-membros','T-agendado','T-velho')) then raise exception 'FALHOU T2'; end if; res := res || 'T2 ';
  if (select j->>'texto' from jsonb_array_elements(a) j where j->>'titulo' = 'T-todos') <> 'Venha domingo' then raise exception 'FALHOU T3: %', (select j->>'texto' from jsonb_array_elements(a) j where j->>'titulo' = 'T-todos'); end if; res := res || 'T3 ';
  if exists (select 1 from jsonb_array_elements(a) j join app.church_events e on e.id = (j->>'eventoId')::uuid where coalesce(e.ends_at, e.starts_at) < now() - interval '2 hours') then raise exception 'FALHOU T4'; end if; res := res || 'T4 ';
  declare hoje text;
  begin
    select string_agg((j->>'titulo') || ' [' || coalesce(j->>'bucket', '-') || case when j->>'imagemPath' is null then ' sem imagem' else '' end || ']', '; ') into hoje from jsonb_array_elements(a) j where j->>'titulo' not like 'T-%';
    perform private.v39_cfg_set(v_ch, 'public.page', private.v39_pub_cfg(v_ch) || jsonb_build_object('ocultos', (select jsonb_agg(j->>'id') from jsonb_array_elements(a) j)), 'json', u);
    if jsonb_array_length(app.edge_public_page('viver-church-matao')->'comunicados') <> 0 then raise exception 'FALHOU T5'; end if; res := res || 'T5';
    if coalesce(app.edge_public_page('viver-church-matao')->>'whatsapp', '') !~ '^55[0-9]{10,11}$' then raise exception 'FALHOU T6'; end if; res := res || ' T6';
    perform private.v39_cfg_set(v_ch, 'public.page', private.v39_pub_cfg(v_ch) || jsonb_build_object('whatsapp', '16999990000'), 'json', u);
    if app.edge_public_page('viver-church-matao')->>'whatsapp' <> '5516999990000' then raise exception 'FALHOU T7'; end if; res := res || ' T7';
    raise exception 'TESTE PUBLICO_7 CONCLUIDO (nada foi gravado): % / comunicados hoje: %', res, hoje;
  end;
end $t$;
