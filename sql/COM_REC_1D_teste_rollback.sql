-- COM_REC_1D_teste_rollback: a exceção final desfaz tudo; nada fica gravado.
begin;
-- COM_REC_1D: limite de anexo por igreja (padrão 1 MB, plano Zapster) e mais formatos de vídeo/áudio (19/12/2026).
alter table app.atend_settings add column if not exists media_max_mb smallint not null default 1 check (media_max_mb between 1 and 16);
do $p$ declare d text := pg_get_functiondef('app.atend_settings_get(uuid)'::regprocedure); n text;
begin
  n := replace(d, $a$'janelaInicio', coalesce$a$, $b$'midiaMaxMb', coalesce(s.media_max_mb, 1), 'janelaInicio', coalesce$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_settings_get(uuid)'; end if;
  execute n;
end $p$;
do $p$ declare d text := pg_get_functiondef('app.atend_settings_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := replace(d, $a$auto_window_start = coalesce$a$, $b$media_max_mb = coalesce((p ->> 'midiaMaxMb')::smallint, media_max_mb),
      auto_window_start = coalesce$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_settings_save(uuid,jsonb)'; end if;
  execute n;
end $p$;
do $p$ declare d text := pg_get_functiondef('app.atend_broadcast_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := replace(d, $a$v_tem_mid := true;$a$, $b$v_tem_mid := true;
    if coalesce((select (o.metadata ->> 'size')::bigint from storage.objects o where o.bucket_id = '2gather-comunicados' and o.name = v_mp), 0)
       > 1000000 * coalesce((select s.media_max_mb from app.atend_settings s where s.church_id = p_church_id), 1) then
      perform app.raise_domain_error('MEDIA_TOO_BIG', 'Anexo maior que o limite de Regras de envio'); end if;$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_broadcast_save(uuid,jsonb)'; end if;
  execute n;
end $p$;
update storage.buckets set allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif','image/heic','image/heif','video/mp4','video/quicktime','video/3gpp','video/x-m4v','audio/mpeg','audio/mp4','audio/x-m4a','audio/aac','audio/ogg','audio/amr','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain','text/csv','video/3gpp2','video/x-msvideo','video/x-matroska','video/webm','video/mpeg','video/x-ms-wmv','audio/wav','audio/x-caf','audio/flac','audio/webm']
 where id = '2gather-comunicados';
do $t$
declare c uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; au text; peq text; gde text; r jsonb; base jsonb;
begin
  select ua.auth_user_id::text into au from app.user_accounts ua where ua.id = '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  select name into peq from storage.objects where bucket_id='2gather-comunicados' and name like c::text || '/%' and (metadata->>'size')::bigint < 1000000 order by created_at desc limit 1;
  select name into gde from storage.objects where bucket_id='2gather-comunicados' and name like c::text || '/%' and (metadata->>'size')::bigint between 4000000 and 5000000 order by created_at desc limit 1;
  if au is null or peq is null or gde is null then raise exception 'T0 FALHOU: massa de teste ausente'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', au, true);
  if (app.atend_settings_get(c) ->> 'midiaMaxMb')::int <> 1 then raise exception 'T1 FALHOU: padrao nao e 1'; end if;
  base := jsonb_build_object('titulo','teste 1D','mensagem','x','publico','people','pessoas',jsonb_build_array('e8a71c7a-a04c-452e-b843-9f847328ad91'),'quando', now() + interval '1 day','canais',jsonb_build_array('whatsapp'));
  r := app.atend_broadcast_save(c, base || jsonb_build_object('midia', jsonb_build_object('caminho', peq, 'tipo','video','nome','p.mp4')));
  if r ->> 'id' is null then raise exception 'T2 FALHOU'; end if;
  begin
    perform app.atend_broadcast_save(c, base || jsonb_build_object('midia', jsonb_build_object('caminho', gde, 'tipo','video','nome','g.mp4')));
    raise exception 'T3 FALHOU: aceitou anexo grande';
  exception when others then if sqlerrm like 'T3%' then raise; end if;
    if sqlerrm not ilike '%limite%' and sqlerrm not ilike '%MEDIA_TOO_BIG%' then raise; end if;
  end;
  if (app.atend_settings_save(c, '{"midiaMaxMb":5}'::jsonb) ->> 'midiaMaxMb')::int <> 5 then raise exception 'T4 FALHOU'; end if;
  perform app.atend_broadcast_save(c, base || jsonb_build_object('midia', jsonb_build_object('caminho', gde, 'tipo','video','nome','g.mp4')));
  raise exception 'TESTE COM_REC_1D CONCLUIDO (nada foi gravado): T1-T5 ok; bucket aceita % tipos', (select cardinality(allowed_mime_types) from storage.buckets where id='2gather-comunicados');
end $t$;
