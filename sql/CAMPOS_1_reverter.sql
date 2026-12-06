-- CAMPOS_1 · REVERTER (tira as restrições; não mexe em dado nenhum)
begin;
alter table app.people drop constraint if exists people_birth_date_range;
alter table app.person_contacts drop constraint if exists person_contacts_phone_digits;
alter table app.growth_groups drop constraint if exists growth_groups_phone_digits;
alter table app.churches drop constraint if exists churches_responsible_phone_digits;
alter table app.institute_health_professionals drop constraint if exists institute_health_professionals_phone_digits;
commit;
