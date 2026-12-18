-- COM_REC_1_reverter. Só se nenhum comunicado usar mídia ou recorrência (nada é apagado sozinho).
begin;
do $c$ begin
  if exists (select 1 from app.atend_broadcasts where media_path is not null or series_id is not null) then
    raise exception 'COM_REC_1: ha comunicados com midia ou recorrencia; trate antes de reverter'; end if;
end $c$;
drop policy v39_com_media_insert on storage.objects;
drop policy v39_com_media_select on storage.objects;
drop function private.v39_com_media_pode(text);
drop function app.atend_broadcast_cancel_series(uuid, uuid, text);
-- as funções list/enqueue/run/save voltam pelos scripts anteriores (ATEND_WA_4, CANAIS_1, PUBLICO_EXTRA_1); depois, solte private.atend_series_extend e as colunas:
-- drop function private.atend_series_extend(uuid);
-- alter table app.atend_broadcasts drop column media_path, drop column media_kind, drop column media_name, drop column series_id, drop column recur_freq, drop column recur_days, drop column recur_until, drop column recur_count, drop column recur_index, drop column recur_stopped;
-- delete from storage.buckets where id = '2gather-comunicados';  (só vazio)
commit;
