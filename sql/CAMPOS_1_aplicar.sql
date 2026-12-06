-- CAMPOS_1 · APLICAR (rode só depois do CAMPOS_1_teste_rollback.sql passar e com aprovação do Diogo)
-- Nascimento entre 1900 e 2100; telefones com 10 a 13 dígitos. growth_groups.phone NOT VALID (1 registro antigo fica como está).
begin;
alter table app.people add constraint people_birth_date_range
  check (birth_date is null or birth_date between date '1900-01-01' and date '2100-12-31');
alter table app.person_contacts add constraint person_contacts_phone_digits
  check (contact_type not in ('whatsapp','phone')
         or coalesce(normalized_value, regexp_replace(contact_value,'\D','','g')) ~ '^[0-9]{10,13}$');
alter table app.growth_groups add constraint growth_groups_phone_digits
  check (phone is null or btrim(phone) = '' or length(regexp_replace(phone,'\D','','g')) between 10 and 13) not valid;
alter table app.churches add constraint churches_responsible_phone_digits
  check (responsible_phone is null or btrim(responsible_phone) = '' or length(regexp_replace(responsible_phone,'\D','','g')) between 10 and 13);
alter table app.institute_health_professionals add constraint institute_health_professionals_phone_digits
  check (phone is null or btrim(phone) = '' or length(regexp_replace(phone,'\D','','g')) between 10 and 13);
commit;

-- conferência
select conrelid::regclass as tabela, conname, convalidated
  from pg_constraint
 where conname in ('people_birth_date_range','person_contacts_phone_digits','growth_groups_phone_digits',
                   'churches_responsible_phone_digits','institute_health_professionals_phone_digits')
 order by 1;
