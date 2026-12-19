-- COM_REC_1D: limite de anexo por igreja (padrão 1 MB, plano Zapster) e mais formatos de vídeo/áudio (19/12/2026).
begin;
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
commit;
