-- GAB_2B · Gabinete: o que a agenda pastoral do Instituto tinha (ficha, foto, bairro/cidade, registro de impressão e 2ª via)
-- e agenda de outro pastor somente para leitura para quem atende. Exige GAB_1. Aplicar ANTES da virada (GAB_2_virada).
-- Testar antes com GAB_2B_teste_rollback.sql. Reversão: GAB_2B_reverter.sql. Rodar o arquivo inteiro de uma vez.

set local lock_timeout = '3s';
--#
-- quem abriu a ficha (telefone) e quem imprimiu anotações; sem conteúdo, só identificadores. RLS sem policy: acesso só por RPC
create table if not exists app.pastoral_access_log (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  user_account_id uuid references app.user_accounts(id),
  appointment_id uuid references app.pastoral_appointments(id),
  person_id uuid references app.people(id),
  action text not null check (action in ('ficha','print_atendimento','print_historico')),
  occurred_at timestamptz not null default now()
);
--#
create index if not exists pastoral_access_log_idx on app.pastoral_access_log (church_id, person_id, action);
--#
alter table app.pastoral_access_log enable row level security;
--#
revoke all on app.pastoral_access_log from public, anon, authenticated;
--#
-- Vê a pessoa: tem atendimento não cancelado numa agenda própria, ou numa agenda qualquer quando marca e não atende.
create or replace function private.v39_gab_ve_pessoa(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and exists (select 1 from app.people p where p.id = p_person and p.status not in ('merged','restricted') and p.anonymized_at is null)
     and exists (select 1 from app.church_people cp where cp.church_id = p_church and cp.person_id = p_person and cp.ended_at is null and cp.status <> 'closed')
     and exists (select 1 from app.pastoral_appointments a where a.church_id = p_church and a.person_id = p_person and a.status not in ('cancelled','rescheduled')
                    and (private.v39_gab_ver_nomes(p_church) or private.v39_gab_owner(p_church, a.agenda_id)))
$f$;
--#
-- Pode pôr a PRIMEIRA foto: só em quem a própria conta acabou de cadastrar (24 h) e ainda não tem foto.
create or replace function private.v39_gab_photo_new(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and (coalesce(private.v39_pode(p_church, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church, 'pastoral.care'), false))
     and exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null and cp.source = 'instituto'
                  where p.id = p_person and p.photo_file_id is null and p.status not in ('merged','restricted') and p.anonymized_at is null
                    and p.created_by = app.current_user_account_id() and p.created_at > now() - interval '1 day')
$f$;
--#
-- usada só pelas policies do Storage: <igreja>/people/<pessoa>/<arquivo>. Leitura: somente o arquivo da foto atual.
create or replace function app.v39_gab_photo_name_ok(p_name text, p_write boolean)
returns boolean language plpgsql stable security definer set search_path to 'pg_catalog','app','private','storage' as $f$
declare p text[] := storage.foldername(p_name); v_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if p is null or array_length(p, 1) is distinct from 3 or p[2] <> 'people' or p[1] !~* v_re or p[3] !~* v_re then return false; end if;
  -- o mesmo nome que a register_photo aceita: <uuid>.(jpg|jpeg|png|webp)
  if storage.filename(p_name) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp)$'
     and private.v39_gab_photo_new(p[1]::uuid, p[3]::uuid) then return true; end if;
  if p_write then return false; end if;
  return private.v39_gab_ve_pessoa(p[1]::uuid, p[3]::uuid)
     and exists (select 1 from app.people pe join app.files f on f.id = pe.photo_file_id and f.status = 'active' and f.archived_at is null and f.church_id = p[1]::uuid
                  where pe.id = p[3]::uuid and f.storage_path = p_name);
end $f$;
--#
create or replace function app.v39_gab_photo(p_church_id uuid, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_me(p_church_id); v_path text; v_id uuid;
begin
  if not private.v39_gab_ve_pessoa(p_church_id, p_person_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para ver a foto'); end if;
  select f.storage_path, f.id into v_path, v_id
    from app.people pe join app.files f on f.id = pe.photo_file_id and f.status = 'active' and f.archived_at is null and f.church_id = p_church_id
   where pe.id = p_person_id;
  if v_path is not null then
    perform private.v39_sensitive_log(p_church_id, p_person_id, 'personal', 'view', 'app', 'people.photo', null, 'Foto no Gabinete');
  end if;
  return jsonb_build_object('path', coalesce(v_path, ''), 'v', coalesce(v_id::text, ''));
end $f$;
--#
-- Ficha do atendimento: só para o dono da agenda ou quem marca e não atende (mesma regra do nome). A consulta fica registrada.
create or replace function app.v39_gab_ficha(p_church_id uuid, p_appointment_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); a app.pastoral_appointments; pe app.people; v_hoje date := (now() at time zone private.v39_cal_tz(p_church_id))::date;
begin
  select * into a from app.pastoral_appointments where id = p_appointment_id and church_id = p_church_id;
  if a.id is null or a.status in ('cancelled','rescheduled')
     or not (private.v39_gab_owner(p_church_id, a.agenda_id) or private.v39_gab_ver_nomes(p_church_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para ver esta ficha'); end if;
  if a.person_id is null then return jsonb_build_object('semCadastro', true); end if;
  if not exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = a.person_id and cp.ended_at is null and cp.status <> 'closed') then
    perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa sem vinculo ativo com esta igreja'); end if;
  select * into pe from app.people where id = a.person_id;
  if pe.status in ('merged','restricted') or pe.anonymized_at is not null then return jsonb_build_object('restrito', true); end if;
  insert into app.pastoral_access_log (church_id, user_account_id, appointment_id, person_id, action)
  values (p_church_id, app.current_user_account_id(), a.id, a.person_id, 'ficha');
  return jsonb_build_object(
    'pessoaId', pe.id, 'idade', date_part('year', age(v_hoje, pe.birth_date))::int, 'sexo', coalesce(pe.sex, ''),
    'bairro', coalesce((select x.district from app.person_addresses x where x.person_id = pe.id and x.valid_until is null order by x.is_primary desc, x.created_at limit 1), ''),
    'fone', coalesce((select c.contact_value from app.person_contacts c where c.person_id = pe.id and c.contact_type in ('whatsapp','phone')
                        and c.valid_until is null and coalesce(c.contact_allowed, true)
                       order by c.is_primary desc, (c.contact_type = 'whatsapp') desc, c.created_at desc limit 1), ''),
    -- mesma regra do selo da agenda do Instituto
    'membro', exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = pe.id and cp.ended_at is null
                        and cp.status <> 'institute' and coalesce(cp.source, '') <> 'instituto'));
end $f$;
--#
-- Impressão das anotações: só quem atendeu. Grava quem imprimiu e devolve o número da via.
create or replace function app.v39_gab_print_log(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := private.v39_gab_write(p_church_id); v_tipo text := p->>'tipo'; v_pes uuid := nullif(p->>'pessoaId', '')::uuid;
  v_ap uuid; a app.pastoral_appointments; v_n integer;
begin
  if v_tipo is null or v_tipo not in ('atendimento','historico') then perform app.raise_domain_error('PRINT_TYPE_INVALID', 'Tipo de documento invalido'); end if;
  if not coalesce(private.v39_pode(p_church_id, 'pastoral.care'), false) or not exists (select 1 from app.pastoral_appointments x
       join app.pastoral_agendas g on g.id = x.agenda_id where x.church_id = p_church_id and x.person_id = v_pes and g.person_id = v_me) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem atendeu imprime as anotacoes'); end if;
  if v_tipo = 'atendimento' then
    v_ap := nullif(p->>'atendimentoId', '')::uuid;
    select * into a from app.pastoral_appointments where id = v_ap and church_id = p_church_id;
    if a.id is null or a.person_id is distinct from v_pes or not private.v39_gab_owner(p_church_id, a.agenda_id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem atendeu imprime as anotacoes'); end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('v39gabprint:' || p_church_id::text || v_pes::text));
  select count(*) into v_n from app.pastoral_access_log l
   where l.church_id = p_church_id and l.person_id = v_pes and l.action = 'print_' || v_tipo
     and case when v_tipo = 'atendimento' then l.appointment_id = v_ap
              else exists (select 1 from app.user_accounts u where u.id = l.user_account_id and u.person_id = v_me) end;
  insert into app.pastoral_access_log (church_id, user_account_id, appointment_id, person_id, action)
  values (p_church_id, app.current_user_account_id(), v_ap, v_pes, 'print_' || v_tipo);
  return jsonb_build_object('ok', true, 'via', v_n + 1, 'impressoPor', (select full_name from app.people where id = v_me));
end $f$;
--#
-- Altera só o ponto indicado da definição que está no banco.
-- 1 a 3: quem atende (care) e não é o dono passa a só ler a agenda alheia (schedule sem care segue igual).
-- 4: cadastro básico grava bairro e cidade. 5: a foto do cadastro novo do Gabinete pode ser registrada.
do $f$
declare r record; v text;
begin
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
    if position(r.b in v) > 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_2B: % mudou no banco; revisar o ponto de insercao antes de aplicar', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$;
--#
revoke all on function private.v39_gab_ve_pessoa(uuid,uuid), private.v39_gab_photo_new(uuid,uuid), app.v39_gab_photo_name_ok(text,boolean),
  app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) from public, anon, authenticated;
--#
grant execute on function app.v39_gab_photo_name_ok(text,boolean), app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) to authenticated;
--#
drop policy if exists p_gab_photos_select on storage.objects;
--#
create policy p_gab_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, false));
--#
drop policy if exists p_gab_photos_insert on storage.objects;
--#
create policy p_gab_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, true));
