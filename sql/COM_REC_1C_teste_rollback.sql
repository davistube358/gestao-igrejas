-- COM_REC_1C_teste_rollback: a exceção final desfaz tudo; nada fica gravado.
begin;
-- COM_REC_1C: o anexo do comunicado aceita mais formatos (18/12/2026). Só amplia a lista de tipos do bucket; limite de 16 MB não muda.
update storage.buckets set allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif','image/heic','image/heif','video/mp4','video/quicktime','video/3gpp','video/x-m4v','audio/mpeg','audio/mp4','audio/x-m4a','audio/aac','audio/ogg','audio/amr','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain','text/csv']
 where id = '2gather-comunicados';
do $v$ begin
  if not exists (select 1 from storage.buckets where id='2gather-comunicados' and allowed_mime_types @> array['video/quicktime','image/heic','application/vnd.openxmlformats-officedocument.wordprocessingml.document','audio/mpeg','application/pdf','video/mp4'])
  then raise exception 'COM_REC_1C: lista de tipos nao ficou como esperado'; end if;
end $v$;
do $t$ begin
  raise exception 'TESTE COM_REC_1C CONCLUIDO (nada foi gravado): bucket aceita % tipos', (select cardinality(allowed_mime_types) from storage.buckets where id='2gather-comunicados');
end $t$;
