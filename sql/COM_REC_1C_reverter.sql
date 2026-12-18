-- COM_REC_1C_reverter. Só se nenhum comunicado usar os tipos novos (arquivos já enviados continuam no Storage).
begin;
update storage.buckets set allowed_mime_types = array['image/jpeg','image/png','image/webp','video/mp4','application/pdf'] where id = '2gather-comunicados';
commit;
