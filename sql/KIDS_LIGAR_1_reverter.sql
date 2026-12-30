-- Desfaz KIDS_LIGAR_1. Ministérios e salas já criados continuam (nada é apagado).
drop trigger if exists v39_kids_ligar on private.plat_license_modules;
drop function if exists private.v39_kids_ligar_trg();
drop function if exists private.v39_kids_ligar(uuid);
