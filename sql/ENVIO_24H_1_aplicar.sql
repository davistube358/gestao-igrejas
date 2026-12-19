-- ENVIO_24H_1: o fim da janela de envio automático passa de 14h–22h para 14h–24h (24 = até o fim do dia).
-- Só muda a regra da coluna; nenhum valor gravado é alterado.
begin;
alter table app.atend_settings drop constraint atend_settings_auto_window_end_check;
alter table app.atend_settings add constraint atend_settings_auto_window_end_check check (auto_window_end between 14 and 24);
commit;
