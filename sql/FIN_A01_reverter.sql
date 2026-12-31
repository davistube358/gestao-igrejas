-- FIN_A01: volta a política antiga. A função nova fica, sem uso.
begin;
alter policy v39_fin_evid_select on storage.objects using (bucket_id = 'fin-comprovantes' and private.v39_fin_can_read_file((storage.foldername(name))[1]));
commit;
