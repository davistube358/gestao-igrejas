-- reverte COM_REC_1D (a coluna fica: nada é apagado)
begin;
do $p$ declare d text := pg_get_functiondef('app.atend_settings_get(uuid)'::regprocedure); n text;
begin
  n := replace(d, $a$'midiaMaxMb', coalesce(s.media_max_mb, 1), 'janelaInicio', coalesce$a$, $b$'janelaInicio', coalesce$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_settings_get(uuid)'; end if;
  execute n;
end $p$;
do $p$ declare d text := pg_get_functiondef('app.atend_settings_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := replace(d, $a$media_max_mb = coalesce((p ->> 'midiaMaxMb')::smallint, media_max_mb),
      auto_window_start = coalesce$a$, $b$auto_window_start = coalesce$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_settings_save(uuid,jsonb)'; end if;
  execute n;
end $p$;
do $p$ declare d text := pg_get_functiondef('app.atend_broadcast_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := replace(d, $a$v_tem_mid := true;
    if coalesce((select (o.metadata ->> 'size')::bigint from storage.objects o where o.bucket_id = '2gather-comunicados' and o.name = v_mp), 0)
       > 1000000 * coalesce((select s.media_max_mb from app.atend_settings s where s.church_id = p_church_id), 1) then
      perform app.raise_domain_error('MEDIA_TOO_BIG', 'Anexo maior que o limite de Regras de envio'); end if;$a$, $b$v_tem_mid := true;$b$);
  if n = d then raise exception 'COM_REC_1D: trecho nao encontrado em app.atend_broadcast_save(uuid,jsonb)'; end if;
  execute n;
end $p$;
update storage.buckets set allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif','image/heic','image/heif','video/mp4','video/quicktime','video/3gpp','video/x-m4v','audio/mpeg','audio/mp4','audio/x-m4a','audio/aac','audio/ogg','audio/amr','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain','text/csv']
 where id = '2gather-comunicados';
commit;
