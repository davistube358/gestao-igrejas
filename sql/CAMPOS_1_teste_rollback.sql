-- CAMPOS_1 · TESTE COM ROLLBACK (nada é gravado)
-- Trava de último nível no banco para os campos digitados: nascimento e telefones.
-- O front (CAMPOS-1, app/app_v39_campos.js) já barra antes; isto protege contra versão antiga em cache,
-- chamada direta à API e qualquer tela futura que esqueça a máscara.
-- Regras: nascimento entre 1900-01-01 e 2100-12-31; telefone/WhatsApp com 10 a 13 dígitos (DDD + número, com ou sem 55).
-- growth_groups.phone entra NOT VALID: há 1 registro antigo fora do padrão; ele fica como está (nada é apagado), só novos/alterados são conferidos.
do $t$
declare
  v_pessoa uuid; v_contato uuid; v_gc uuid; v_ok int := 0; v_msg text := '';
begin
  -- 0) dados atuais passam?
  if exists (select 1 from app.people where birth_date is not null and birth_date not between date '1900-01-01' and date '2100-12-31') then
    raise exception 'TESTE CAMPOS_1 FALHOU: há nascimento fora do intervalo'; end if;
  if exists (select 1 from app.person_contacts where contact_type in ('whatsapp','phone')
             and coalesce(normalized_value, regexp_replace(contact_value,'\D','','g')) !~ '^[0-9]{10,13}$') then
    raise exception 'TESTE CAMPOS_1 FALHOU: há contato de telefone fora do padrão'; end if;

  -- 1) restrições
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

  -- 2) nascimento: ano 0202 é recusado; data válida passa
  select id into v_pessoa from app.people where birth_date is not null limit 1;
  begin update app.people set birth_date = date '0202-05-12' where id = v_pessoa;
        raise exception 'TESTE CAMPOS_1 FALHOU: aceitou nascimento em 0202';
  exception when check_violation then v_ok := v_ok + 1; end;
  update app.people set birth_date = date '1990-12-05' where id = v_pessoa; v_ok := v_ok + 1;

  -- 3) contato: 8 dígitos é recusado; (16) 99999-0000 passa
  select id into v_contato from app.person_contacts where contact_type = 'whatsapp' limit 1;
  begin update app.person_contacts set contact_value = '9999-0000', normalized_value = '99990000' where id = v_contato;
        raise exception 'TESTE CAMPOS_1 FALHOU: aceitou telefone sem DDD';
  exception when check_violation then v_ok := v_ok + 1; end;
  update app.person_contacts set contact_value = '(16) 99999-0000', normalized_value = '16999990000' where id = v_contato; v_ok := v_ok + 1;

  -- 4) GC: o registro antigo continua lá; telefone novo inválido é recusado; vazio passa
  select id into v_gc from app.growth_groups limit 1;
  begin update app.growth_groups set phone = 'abc' where id = v_gc;
        raise exception 'TESTE CAMPOS_1 FALHOU: aceitou telefone do GC = abc';
  exception when check_violation then v_ok := v_ok + 1; end;
  update app.growth_groups set phone = null where id = v_gc; v_ok := v_ok + 1;

  -- 5) as restrições existem
  select string_agg(conname, ', ' order by conname) into v_msg from pg_constraint
   where conname in ('people_birth_date_range','person_contacts_phone_digits','growth_groups_phone_digits',
                     'churches_responsible_phone_digits','institute_health_professionals_phone_digits');

  raise exception 'TESTE CAMPOS_1 CONCLUIDO (nada foi gravado): % verificações ok; restrições: %', v_ok, v_msg;
end
$t$;
