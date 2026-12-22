-- KIDS_21 TESTE COM ROLLBACK: cole inteiro; termina em excecao e nada fica gravado.
-- KIDS_21: autorizacao e foto valem 12 meses; a entrada no Kids trava com qualquer pendencia da crianca ou de quem a traz.
-- A autorizacao de menor ja so e aceita de um responsavel da mesma familia (v39_kids_consent_set).
create or replace function private.v39_kids_has_consent(p_church_id uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app' as $f$
  select exists (select 1 from app.person_consents c join app.processing_purposes pp on pp.id = c.purpose_id
                  where c.church_id = p_church_id and c.person_id = p_person and c.status = 'granted'
                    and pp.code = 'kids_care' and pp.church_id = p_church_id
                    and c.granted_at > now() - interval '12 months'
                    and (c.valid_until is null or c.valid_until > now()))
$f$;

create or replace function private.v39_kids_foto_em(p_person uuid)
returns timestamptz language sql stable security definer set search_path to 'pg_catalog','app' as $f$
  select f.created_at from app.people p join app.files f on f.id = p.photo_file_id where p.id = p_person
$f$;
revoke all on function private.v39_kids_foto_em(uuid) from public, anon, authenticated;

do $p$
declare d text; a text;
begin
  -- tela: datas de validade
  d := pg_get_functiondef('private.v39_kids_person_json(uuid,uuid,integer)'::regprocedure);
  if strpos(d, 'fotoValida') = 0 then
    a := '''temCpf'', p.cpf is not null';
    if strpos(d, a) = 0 then raise exception 'KIDS_21: trecho nao encontrado em v39_kids_person_json'; end if;
    execute replace(d, a, a || ',
           ''fotoValida'', coalesce(private.v39_kids_foto_em(p.id) > now() - interval ''12 months'', false),
           ''fotoAte'', private.v39_kids_foto_em(p.id) + interval ''12 months'',
           ''autorizacaoAte'', (select c.granted_at + interval ''12 months'' from app.person_consents c join app.processing_purposes pp on pp.id = c.purpose_id
                                 where c.church_id = p_church_id and c.person_id = p.id and c.status = ''granted'' and pp.code = ''kids_care'' limit 1)');
  end if;

  -- entrada: foto da crianca em dia, e autorizacao + foto em dia de quem traz
  d := pg_get_functiondef('app.v39_kids_checkin(uuid,jsonb)'::regprocedure);
  if strpos(d, 'KIDS_21') = 0 then
    a := 'if pe.photo_file_id is null then';
    if strpos(d, a) = 0 then raise exception 'KIDS_21: foto da crianca nao encontrada em v39_kids_checkin'; end if;
    d := replace(d, a, 'if not coalesce(private.v39_kids_foto_em(v_ch) > now() - interval ''12 months'', false) then');
    a := 'select p2.id, private.v39_kids_whatsapp(p2.id) fone into v_resp';
    if strpos(d, a) = 0 then raise exception 'KIDS_21: trecho do responsavel nao encontrado em v39_kids_checkin'; end if;
    d := replace(d, a, 'if not private.v39_kids_has_consent(p_church_id, v_by) then perform app.raise_domain_error(''KIDS_CONSENT_REQUIRED'', ''Falta a autorizacao de quem esta trazendo''); end if;   -- KIDS_21' || E'\n' ||
      '  if not coalesce(private.v39_kids_foto_em(v_by) > now() - interval ''12 months'', false) then perform app.raise_domain_error(''KIDS_ADULT_PHOTO_REQUIRED'', ''Falta a foto de quem esta trazendo''); end if;' || E'\n  ' || a);
    execute d;
  end if;

  -- renovacao: autorizacao vencida vira "expired" e uma nova e registrada
  d := pg_get_functiondef('app.v39_kids_consent_set(uuid,jsonb)'::regprocedure);
  if strpos(d, 'KIDS_21') = 0 then
    a := 'if c.id is not null then return jsonb_build_object(''ok'', true, ''id'', c.id, ''status'', c.status); end if;';
    if strpos(d, a) = 0 then raise exception 'KIDS_21: trecho nao encontrado em v39_kids_consent_set'; end if;
    execute replace(d, a, 'if c.id is not null and c.granted_at > now() - interval ''12 months'' then return jsonb_build_object(''ok'', true, ''id'', c.id, ''status'', c.status); end if;   -- KIDS_21' || E'\n' ||
      '    if c.id is not null then update app.person_consents set status = ''expired'', valid_until = c.granted_at + interval ''12 months'', updated_at = now() where id = c.id; end if;');
  end if;
end $p$;

do $t$
declare c uuid := 'dec0de00-0000-4000-8000-000000000001'; v_adm uuid; u record; v_min uuid; v_ev uuid; v_fam uuid; v_kid uuid; v_dad uuid; v_pp uuid; r jsonb; j jsonb; f1 uuid; f2 uuid; v_repo uuid; v_id uuid;
begin
  for u in select ua.id, ua.auth_user_id from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active' where ua.status = 'active' and ua.auth_user_id is not null loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.auth_user_id, 'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u.auth_user_id::text, true);
    if app.has_permission('ministries.manage', c) then v_adm := u.id; exit; end if;
  end loop;
  select id into v_min from app.ministries where church_id = c and kind = 'kids' and status = 'active' limit 1;
  insert into app.file_repositories (church_id, code, name) values (c, 'teste-kids21', 'TESTE') returning id into v_repo;
  insert into app.files (church_id, repository_id, file_category, original_file_name, current_file_name, created_at) values (c, v_repo, 'photo', 't1.jpg', 't1.jpg', now() - interval '13 months') returning id into f1;
  insert into app.files (church_id, repository_id, file_category, original_file_name, current_file_name) values (c, v_repo, 'photo', 't2.jpg', 't2.jpg') returning id into f2;
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id, created_by_user_account_id) values (c, 'TESTE kids21', 'Kids', now() + interval '1 hour', v_min, v_adm) returning id into v_ev;
  insert into app.people (full_name, birth_date, photo_file_id) values ('TESTE Crianca', current_date - interval '5 years', f1) returning id into v_kid;
  insert into app.people (full_name) values ('TESTE Pai') returning id into v_dad;
  insert into app.person_contacts (person_id, contact_type, contact_value) values (v_dad, 'whatsapp', '16999990000');
  insert into app.families (church_id, name) values (c, 'TESTE familia') returning id into v_fam;
  insert into app.family_members (church_id, family_id, person_id, role) values (c, v_fam, v_kid, 'crianca'), (c, v_fam, v_dad, 'responsavel');
  v_pp := private.v39_kids_purpose(c);
  insert into app.person_consents (church_id, person_id, purpose_id, term_version, status, granted_at) values (c, v_kid, v_pp, 'teste', 'granted', now() - interval '13 months') returning id into v_id;
  j := jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'criancaId', v_kid, 'trazidoPorId', v_dad);
  if private.v39_kids_has_consent(c, v_kid) then raise exception 'T1 autorizacao de 13 meses ainda vale'; end if;
  begin perform app.v39_kids_consent_set(c, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_kid)); raise exception 'T2 aceitou crianca sem responsavel';
  exception when others then if sqlerrm like 'T2%' then raise; end if; if sqlerrm not like '%KIDS_GUARDIAN_REQUIRED%' then raise exception 'T2 erro: %', sqlerrm; end if; end;
  perform app.v39_kids_consent_set(c, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_kid, 'autorizadoPorId', v_dad));
  if not private.v39_kids_has_consent(c, v_kid) then raise exception 'T3 nao renovou'; end if;
  if not exists (select 1 from app.person_consents where id = v_id and status = 'expired') then raise exception 'T3 antiga nao ficou vencida'; end if;
  begin perform app.v39_kids_checkin(c, j); raise exception 'T4 entrou com foto de crianca vencida';
  exception when others then if sqlerrm like 'T4%' then raise; end if; if sqlerrm not like '%KIDS_PHOTO_REQUIRED%' then raise exception 'T4 erro: %', sqlerrm; end if; end;
  update app.people set photo_file_id = f2 where id = v_kid;
  begin perform app.v39_kids_checkin(c, j); raise exception 'T5 entrou sem autorizacao do adulto';
  exception when others then if sqlerrm like 'T5%' then raise; end if; if sqlerrm not like '%KIDS_CONSENT_REQUIRED%' then raise exception 'T5 erro: %', sqlerrm; end if; end;
  perform app.v39_kids_consent_set(c, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_dad));
  update app.people set photo_file_id = f1 where id = v_dad;
  begin perform app.v39_kids_checkin(c, j); raise exception 'T6 entrou com foto do adulto vencida';
  exception when others then if sqlerrm like 'T6%' then raise; end if; if sqlerrm not like '%KIDS_ADULT_PHOTO_REQUIRED%' then raise exception 'T6 erro: %', sqlerrm; end if; end;
  update app.people set photo_file_id = f2 where id = v_dad;
  r := app.v39_kids_checkin(c, j);
  if r->>'codigo' is null then raise exception 'T7 nao entrou: %', r; end if;
  r := private.v39_kids_person_json(c, v_dad, 12);
  if (r->>'fotoValida')::boolean is not true or r->>'autorizacaoAte' is null then raise exception 'T8 json sem validade: %', r; end if;
  raise exception 'TESTE KIDS_21 CONCLUIDO (nada foi gravado): T1-T8 ok';
end $t$;
