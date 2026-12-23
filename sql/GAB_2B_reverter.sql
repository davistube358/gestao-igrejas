-- GAB_2B · reverter: restaura as definições anteriores e tira o que a GAB_2B criou. Nada é apagado: bairro, cidade e fotos
-- já cadastrados ficam, e a tabela de registro (ficha/impressão) só é removida se estiver vazia.
-- Rodar antes de um eventual GAB_1_reverter. Rodar o arquivo inteiro de uma vez.
do $r$
declare r record; v text;
begin
  set local lock_timeout = '3s';
  for r in select * from (values
    ('app.v39_gab_set_status(uuid,jsonb)',
     $a$if not (v_owner or coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false)) then$a$,
     $a$if not (v_owner or private.v39_gab_ver_nomes(p_church_id)) then$a$),
    ('app.v39_gab_schedule(uuid,jsonb)',
     $a$if not (coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false) or private.v39_gab_owner(p_church_id, v_ag)) then$a$,
     $a$if not (private.v39_gab_ver_nomes(p_church_id) or private.v39_gab_owner(p_church_id, v_ag)) then$a$),
    ('app.v39_gab_reschedule(uuid,jsonb)',
     $a$if not coalesce(private.v39_pode(p_church_id, 'pastoral.schedule'), false)$a$,
     $a$if not private.v39_gab_ver_nomes(p_church_id)$a$),
    ('app.v39_gab_people_create(uuid,jsonb)',
     $a$if not private.v39_inst_has_consent(p_church_id, v_id) then perform app.v39_person_consent_set$a$,
     $a$if not v_existe and coalesce(nullif(btrim(p->>'bairro'), ''), nullif(btrim(p->>'cidade'), '')) is not null then insert into app.person_addresses (person_id, district, city, is_primary, created_by, updated_by) values (v_id, nullif(left(btrim(p->>'bairro'), 120), ''), nullif(left(btrim(p->>'cidade'), 120), ''), true, v_ua, v_ua); end if; if not private.v39_inst_has_consent(p_church_id, v_id) then perform app.v39_person_consent_set$a$),
    ('app.v39_inst_register_photo(uuid,uuid,text,text,text)',
     $a$or app.v39_inst_photo_can_write(p_church_id, p_person_id)) then$a$,
     $a$or app.v39_inst_photo_can_write(p_church_id, p_person_id) or private.v39_gab_photo_new(p_church_id, p_person_id)) then$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    -- testa o trecho NOVO: o antigo pode estar contido nele
    if position(r.b in v) > 0 then execute replace(v, r.b, r.a);
    elsif position(r.a in v) = 0 then raise exception 'GAB_2B reverter: % mudou no banco; revisar', r.f; end if;
  end loop;

  drop policy if exists p_gab_photos_select on storage.objects;
  drop policy if exists p_gab_photos_insert on storage.objects;
  drop function if exists app.v39_gab_photo_name_ok(text,boolean);
  drop function if exists app.v39_gab_photo(uuid,uuid);
  drop function if exists app.v39_gab_ficha(uuid,uuid);
  drop function if exists app.v39_gab_print_log(uuid,jsonb);
  drop function if exists private.v39_gab_ve_pessoa(uuid,uuid);
  drop function if exists private.v39_gab_photo_new(uuid,uuid);

  if to_regclass('app.pastoral_access_log') is not null and not exists (select 1 from app.pastoral_access_log) then
    drop table app.pastoral_access_log;
  end if;
end $r$;
