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
