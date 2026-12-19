-- ENVIO_24H_1 (reverter): volta o limite para 22h. Igrejas com fim acima de 22 passam a 22.
begin;
update app.atend_settings set auto_window_end = 22, updated_at = now() where auto_window_end > 22;
alter table app.atend_settings drop constraint atend_settings_auto_window_end_check;
alter table app.atend_settings add constraint atend_settings_auto_window_end_check check (auto_window_end between 14 and 22);
commit;
