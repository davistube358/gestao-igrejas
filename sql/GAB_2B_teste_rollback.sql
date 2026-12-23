-- GAB_2B · teste com rollback (gerado do aplicar e do reverter). Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  acc uuid[]; au uuid[]; pe uuid[]; cua uuid[]; r jsonb; ok text := ''; f0 jsonb; p0 text; s text; n int; i int;
  d date; ag1 uuid; ag2 uuid; a1 uuid; a2 uuid; pac uuid; novo uuid; path text; path_pac text; antes uuid;
  fq text := $q$select jsonb_object_agg(p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid))) from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname in ('app','private') and (p.proname like 'v39\_gab\_%' or p.proname like 'v39\_inst\_%' or p.proname = 'v39_privacy_anonymize_execute')$q$;
  pq text := $q$select md5(coalesce(string_agg(policyname || cmd || coalesce(qual, '') || coalesce(with_check, ''), '|' order by policyname), '')) from pg_policies where schemaname = 'storage'$q$;
begin
  set local lock_timeout = '3s';
  execute $c$create function pg_temp.gab_as(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', a::text, true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.gab_err(q text) returns text language plpgsql as $x$ begin execute q; return 'OK'; exception when others then return sqlerrm; end $x$$c$;
  execute $c$create function pg_temp.gab_chk(cond boolean, m text) returns void language plpgsql as $x$ begin if cond is not true then raise exception 'FALHOU %', m; end if; end $x$$c$;
  execute fq into f0; execute pq into p0;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create table if not exists app.pastoral_access_log (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  user_account_id uuid references app.user_accounts(id),
  appointment_id uuid references app.pastoral_appointments(id),
  person_id uuid references app.people(id),
  action text not null check (action in ('ficha','print_atendimento','print_historico')),
  occurred_at timestamptz not null default now()
)
$cmd$;
execute $cmd$
create index if not exists pastoral_access_log_idx on app.pastoral_access_log (church_id, person_id, action)
$cmd$;
execute $cmd$
alter table app.pastoral_access_log enable row level security
$cmd$;
execute $cmd$
revoke all on app.pastoral_access_log from public, anon, authenticated
$cmd$;
execute $cmd$
create or replace function private.v39_gab_ve_pessoa(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and exists (select 1 from app.people p where p.id = p_person and p.status not in ('merged','restricted') and p.anonymized_at is null)
     and exists (select 1 from app.church_people cp where cp.church_id = p_church and cp.person_id = p_person and cp.ended_at is null and cp.status <> 'closed')
     and exists (select 1 from app.pastoral_appointments a where a.church_id = p_church and a.person_id = p_person and a.status not in ('cancelled','rescheduled')
                    and (private.v39_gab_ver_nomes(p_church) or private.v39_gab_owner(p_church, a.agenda_id)))
$f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_photo_new(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and (coalesce(private.v39_pode(p_church, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church, 'pastoral.care'), false))
     and exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null and cp.source = 'instituto'
                  where p.id = p_person and p.photo_file_id is null and p.status not in ('merged','restricted') and p.anonymized_at is null
                    and p.created_by = app.current_user_account_id() and p.created_at > now() - interval '1 day')
$f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_ve_pessoa(uuid,uuid), private.v39_gab_photo_new(uuid,uuid), app.v39_gab_photo_name_ok(text,boolean),
  app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) from public, anon, authenticated
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_photo_name_ok(text,boolean), app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) to authenticated
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_select on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, false))
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_insert on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, true))
$cmd$;
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create table if not exists app.pastoral_access_log (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  user_account_id uuid references app.user_accounts(id),
  appointment_id uuid references app.pastoral_appointments(id),
  person_id uuid references app.people(id),
  action text not null check (action in ('ficha','print_atendimento','print_historico')),
  occurred_at timestamptz not null default now()
)
$cmd$;
execute $cmd$
create index if not exists pastoral_access_log_idx on app.pastoral_access_log (church_id, person_id, action)
$cmd$;
execute $cmd$
alter table app.pastoral_access_log enable row level security
$cmd$;
execute $cmd$
revoke all on app.pastoral_access_log from public, anon, authenticated
$cmd$;
execute $cmd$
create or replace function private.v39_gab_ve_pessoa(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and exists (select 1 from app.people p where p.id = p_person and p.status not in ('merged','restricted') and p.anonymized_at is null)
     and exists (select 1 from app.church_people cp where cp.church_id = p_church and cp.person_id = p_person and cp.ended_at is null and cp.status <> 'closed')
     and exists (select 1 from app.pastoral_appointments a where a.church_id = p_church and a.person_id = p_person and a.status not in ('cancelled','rescheduled')
                    and (private.v39_gab_ver_nomes(p_church) or private.v39_gab_owner(p_church, a.agenda_id)))
$f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_photo_new(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and (coalesce(private.v39_pode(p_church, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church, 'pastoral.care'), false))
     and exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null and cp.source = 'instituto'
                  where p.id = p_person and p.photo_file_id is null and p.status not in ('merged','restricted') and p.anonymized_at is null
                    and p.created_by = app.current_user_account_id() and p.created_at > now() - interval '1 day')
$f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_ve_pessoa(uuid,uuid), private.v39_gab_photo_new(uuid,uuid), app.v39_gab_photo_name_ok(text,boolean),
  app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) from public, anon, authenticated
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_photo_name_ok(text,boolean), app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) to authenticated
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_select on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, false))
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_insert on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, true))
$cmd$;
  ok := ok || 'aplicar-2x,';
  -- 1 pastor, 2 outro pastor, 3 master, 4 secretaria, 5 discipulo, 6 sem acesso (revogado)
  select array_agg(z.id), array_agg(z.auth_user_id), array_agg(z.person_id), array_agg(z.cua) into acc, au, pe, cua from (
    select ua.id, ua.auth_user_id, ua.person_id, a.id as cua from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
     where ua.status = 'active' and a.ended_at is null order by ua.id limit 6) z;
  perform pg_temp.gab_chk(array_length(acc, 1) = 6 and (select count(distinct x) from unnest(pe) x) = 6, '6 contas');
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id = any (cua) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[1], revocation_reason = 'teste' where church_user_access_id = any (cua) and revoked_at is null;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select cua[v.i], p.id, now() - interval '1 second', 'teste' from (values (1,'pastor'),(2,'pastor'),(3,'master'),(4,'secretary'),(5,'disciple'),(6,'pastor')) v(i, code)
    join app.access_profiles p on p.code = v.code and p.church_id is null;
  update app.church_user_access set status = 'revoked', ended_at = now() - interval '1 second' where id = cua[6];
  insert into app.pastoral_church_state (church_id) values (c) on conflict (church_id) do nothing;
  update app.pastoral_agendas set active = false where church_id = c and person_id = any (pe) and active;
  insert into app.pastoral_agendas (church_id, person_id, title, slot_minutes, weekly) values (c, pe[1], 'Zz Teste 2B um', 60,
    (select jsonb_agg(jsonb_build_object('dow', x, 'ini', '08:00', 'fim', '18:00')) from generate_series(0, 6) x)) returning id into ag1;
  insert into app.pastoral_agendas (church_id, person_id, title, slot_minutes, weekly) select c, pe[2], 'Zz Teste 2B dois', 60, weekly from app.pastoral_agendas where id = ag1 returning id into ag2;
  d := (now() at time zone 'America/Sao_Paulo')::date + 9;
  insert into app.people (full_name, birth_date, sex) values ('Zz Pessoa Ficticia DoisB', current_date - 12000, 'F') returning id into pac;
  insert into app.church_people (church_id, person_id, status, started_at) values (c, pac, 'active', current_date);
  insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary) values (pac, 'whatsapp', '(16) 99999-0001', '16999990001', true);
  insert into app.person_addresses (person_id, district, city, is_primary) values (pac, 'Bairro Ficticio', 'Matao', true);

  perform pg_temp.gab_as(au[4]);
  a1 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d, 'hora', '09:00', 'pessoaId', pac, 'autorizou', true, 'responsavel', 'x'))->>'id')::uuid;
  a2 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag2, 'data', d, 'hora', '10:00', 'pessoaId', pac))->>'id')::uuid;
  perform pg_temp.gab_chk(a1 is not null and a2 is not null, 'secretaria marca nas duas');

  -- agenda alheia: somente leitura para quem atende (outro pastor e Master)
  for i in 2..3 loop
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', a1, 'status', 'confirmed'))) = 'PERMISSION_DENIED', 'confirmar alheia ' || i);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', a1, 'status', 'cancelled', 'motivo', 'teste'))) = 'PERMISSION_DENIED', 'cancelar alheia ' || i);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_reschedule(%L,%L)', c, jsonb_build_object('id', a1, 'data', d + 1, 'hora', '09:00'))) = 'PERMISSION_DENIED', 'remarcar alheia ' || i);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, jsonb_build_object('agendaId', ag1, 'data', d, 'hora', '11:00', 'pessoaId', pac))) = 'PERMISSION_DENIED', 'marcar alheia ' || i);
    perform pg_temp.gab_chk(exists (select 1 from jsonb_array_elements(app.v39_gab_agenda(c, d, d)->'agendas') x where x->>'id' = ag1::text), 'continua lendo ' || i);
  end loop;
  perform pg_temp.gab_as(au[2]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_reschedule(%L,%L)', c, jsonb_build_object('id', a2, 'agendaId', ag1, 'data', d + 1, 'hora', '09:00'))) = 'PERMISSION_DENIED', 'mover propria para alheia');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', a2, 'status', 'confirmed'))) = 'OK', 'dono confirma');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_schedule(%L,%L)', c, jsonb_build_object('agendaId', ag2, 'data', d, 'hora', '14:00', 'pessoaId', pac))) = 'OK', 'dono marca');
  perform pg_temp.gab_as(au[4]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_set_status(%L,%L)', c, jsonb_build_object('id', a1, 'status', 'confirmed'))) = 'OK', 'secretaria confirma');
  a1 := (app.v39_gab_reschedule(c, jsonb_build_object('id', a1, 'data', d + 1, 'hora', '09:00'))->>'id')::uuid;
  perform pg_temp.gab_chk(a1 is not null, 'secretaria remarca');
  ok := ok || 'somente-leitura,';

  -- ficha
  for i in 1..4 loop
    perform pg_temp.gab_as(au[case i when 1 then 1 when 2 then 4 when 3 then 1 else 4 end]);
    r := app.v39_gab_ficha(c, a1);
    perform pg_temp.gab_chk(r->>'fone' = '(16) 99999-0001' and r->>'bairro' = 'Bairro Ficticio' and r->>'sexo' = 'F' and (r->>'idade')::int between 32 and 33 and (r->>'membro')::boolean, 'ficha ' || i);
  end loop;
  foreach i in array array[2,3,5] loop
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_ficha(%L,%L)', c, a1)) = 'PERMISSION_DENIED', 'ficha negada ' || i);
  end loop;
  perform pg_temp.gab_as(au[6]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_ficha(%L,%L)', c, a1)) = 'ACCESS_DENIED', 'ficha sem acesso');
  begin
    update app.people set status = 'restricted' where id = pac;
  perform pg_temp.gab_as(au[1]);
  r := app.v39_gab_ficha(c, a1);
  perform pg_temp.gab_chk((r->>'restrito')::boolean and r->>'fone' is null, 'ficha de pessoa restrita');
    raise exception 'GAB_DESFAZ';
  exception when others then if sqlerrm <> 'GAB_DESFAZ' then raise; end if;
  end;
  perform pg_temp.gab_as(au[1]);
  perform pg_temp.gab_chk(exists (select 1 from app.pastoral_access_log where appointment_id = a1 and action = 'ficha'), 'ficha registrada');
  ok := ok || 'ficha,';

  -- impressão
  s := format('select app.v39_gab_print_log(%L,%L)', c, jsonb_build_object('tipo', 'atendimento', 'pessoaId', pac, 'atendimentoId', a1));
  r := app.v39_gab_print_log(c, jsonb_build_object('tipo', 'atendimento', 'pessoaId', pac, 'atendimentoId', a1));
  perform pg_temp.gab_chk((r->>'via')::int = 1 and length(r->>'impressoPor') > 0, '1a via');
  perform pg_temp.gab_chk((app.v39_gab_print_log(c, jsonb_build_object('tipo', 'atendimento', 'pessoaId', pac, 'atendimentoId', a1))->>'via')::int = 2, '2a via');
  perform pg_temp.gab_chk((app.v39_gab_print_log(c, jsonb_build_object('tipo', 'historico', 'pessoaId', pac))->>'via')::int = 1, 'historico 1a');
  perform pg_temp.gab_chk((app.v39_gab_print_log(c, jsonb_build_object('tipo', 'historico', 'pessoaId', pac))->>'via')::int = 2, 'historico 2a');
  foreach i in array array[2,3,4,5] loop
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(pg_temp.gab_err(s) = 'PERMISSION_DENIED', 'imprimir negado ' || i);
  end loop;
  ok := ok || 'impressao,';

  -- cadastro com bairro e cidade + primeira foto (policies do Storage de verdade, como authenticated)
  perform pg_temp.gab_as(au[4]);
  r := app.v39_gab_people_create(c, jsonb_build_object('nome', 'Zz Cadastro Ficticio DoisB', 'fone', '16999990002', 'bairro', 'Centro Ficticio', 'cidade', 'Matao', 'autorizou', 'Sim'));
  novo := (r->'pessoa'->>'id')::uuid;
  perform pg_temp.gab_chk(exists (select 1 from app.person_addresses where person_id = novo and district = 'Centro Ficticio' and city = 'Matao'), 'bairro e cidade');
  path := c::text || '/people/' || novo::text || '/' || gen_random_uuid()::text || '.jpg';
  path_pac := c::text || '/people/' || pac::text || '/' || gen_random_uuid()::text || '.jpg';
  perform pg_temp.gab_chk(app.v39_gab_photo_name_ok(path, true) and not app.v39_gab_photo_name_ok(path_pac, true), 'foto: so cadastro novo');
  perform pg_temp.gab_chk(not app.v39_gab_photo_name_ok(replace(path, '.jpg', '.pdf'), true) and not app.v39_gab_photo_name_ok(c::text || '/people/' || novo::text || '/foto.jpg', true), 'foto: nome invalido');
  for i in 1..5 loop
    if i = 4 then continue; end if;
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(not app.v39_gab_photo_name_ok(path, true), 'foto: nao criou ' || i);
  end loop;
  perform pg_temp.gab_as(au[4]);
  execute 'set local role authenticated';
  -- sem pg_temp aqui dentro: o papel authenticated não enxerga o schema temporário
  begin insert into storage.objects (bucket_id, name, metadata) values ('person-photos', path, '{"size":1000,"mimetype":"image/jpeg"}'); s := 'OK'; exception when others then s := sqlerrm; end;
  execute 'reset role';
  perform pg_temp.gab_chk(s = 'OK', 'upload pela policy: ' || s);
  execute 'set local role authenticated';
  begin perform app.v39_inst_register_photo(c, novo, path); s := 'OK'; exception when others then s := sqlerrm; end;
  execute 'reset role';
  perform pg_temp.gab_chk(s = 'OK', 'registrar foto: ' || s);
  perform pg_temp.gab_chk(not app.v39_gab_photo_name_ok(path, true), 'foto: nao troca depois');
  a2 := (app.v39_gab_schedule(c, jsonb_build_object('agendaId', ag1, 'data', d + 2, 'hora', '09:00', 'pessoaId', novo))->>'id')::uuid;
  foreach i in array array[1,4] loop
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(app.v39_gab_photo(c, novo)->>'path' = path, 'foto rpc ' || i);
    execute 'set local role authenticated';
    select count(*) into n from storage.objects where bucket_id = 'person-photos' and name = path;
    execute 'reset role';
    perform pg_temp.gab_chk(n = 1, 'foto storage ' || i);
  end loop;
  foreach i in array array[2,3,5] loop
    perform pg_temp.gab_as(au[i]);
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_photo(%L,%L)', c, novo)) = 'PERMISSION_DENIED' and not app.v39_gab_photo_name_ok(path, false), 'foto negada ' || i);
  end loop;
  perform pg_temp.gab_as(au[4]);
  -- pessoa sem vínculo ativo com a igreja: nem ficha nem foto (desfeito em seguida)
  begin
    update app.church_people set ended_at = current_date, status = 'closed' where church_id = c and person_id = novo;
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_ficha(%L,%L)', c, a2)) = 'PERSON_NOT_FOUND', 'sem vinculo: ficha');
    perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_gab_photo(%L,%L)', c, novo)) = 'PERMISSION_DENIED' and not app.v39_gab_photo_name_ok(path, false), 'sem vinculo: foto');
    raise exception 'GAB_DESFAZ';
  exception when others then if sqlerrm <> 'GAB_DESFAZ' then raise; end if;
  end;
  perform pg_temp.gab_as(au[4]);
  perform app.v39_gab_set_status(c, jsonb_build_object('id', a2, 'status', 'cancelled', 'motivo', 'teste'));
  perform pg_temp.gab_chk(not app.v39_gab_photo_name_ok(path, false), 'cancelado nao da foto');
  ok := ok || 'cadastro,foto,';

  foreach s in array array['app.v39_gab_photo(uuid,uuid)','app.v39_gab_ficha(uuid,uuid)','app.v39_gab_print_log(uuid,jsonb)','app.v39_gab_photo_name_ok(text,boolean)'] loop
    perform pg_temp.gab_chk(not has_function_privilege('anon', s, 'execute') and has_function_privilege('authenticated', s, 'execute'), 'grant ' || s);
  end loop;
  perform pg_temp.gab_chk(not has_table_privilege('authenticated', 'app.pastoral_access_log', 'select'), 'tabela fechada');
  ok := ok || 'grants,';
execute $rv$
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
end $r$
$rv$;
execute $rv$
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
end $r$
$rv$;
  execute fq into r;
  perform pg_temp.gab_chk(r = f0, 'reverter: funcoes diferentes: ' || coalesce((select string_agg(k, ',') from (select key k from jsonb_each(r) x where f0->x.key is distinct from x.value union select key from jsonb_each(f0) y where not r ? y.key) z), ''));
  execute pq into s;
  perform pg_temp.gab_chk(s = p0, 'reverter: policies');
  perform pg_temp.gab_chk(exists (select 1 from app.pastoral_access_log), 'reverter: registro preservado');
execute $cmd$
set local lock_timeout = '3s'
$cmd$;
execute $cmd$
create table if not exists app.pastoral_access_log (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  user_account_id uuid references app.user_accounts(id),
  appointment_id uuid references app.pastoral_appointments(id),
  person_id uuid references app.people(id),
  action text not null check (action in ('ficha','print_atendimento','print_historico')),
  occurred_at timestamptz not null default now()
)
$cmd$;
execute $cmd$
create index if not exists pastoral_access_log_idx on app.pastoral_access_log (church_id, person_id, action)
$cmd$;
execute $cmd$
alter table app.pastoral_access_log enable row level security
$cmd$;
execute $cmd$
revoke all on app.pastoral_access_log from public, anon, authenticated
$cmd$;
execute $cmd$
create or replace function private.v39_gab_ve_pessoa(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and exists (select 1 from app.people p where p.id = p_person and p.status not in ('merged','restricted') and p.anonymized_at is null)
     and exists (select 1 from app.church_people cp where cp.church_id = p_church and cp.person_id = p_person and cp.ended_at is null and cp.status <> 'closed')
     and exists (select 1 from app.pastoral_appointments a where a.church_id = p_church and a.person_id = p_person and a.status not in ('cancelled','rescheduled')
                    and (private.v39_gab_ver_nomes(p_church) or private.v39_gab_owner(p_church, a.agenda_id)))
$f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_photo_new(p_church uuid, p_person uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select app.current_user_account_id() is not null and coalesce(app.v39_has_church_access(p_church), false) and private.v39_gab_live(p_church)
     and (coalesce(private.v39_pode(p_church, 'pastoral.schedule'), false) or coalesce(private.v39_pode(p_church, 'pastoral.care'), false))
     and exists (select 1 from app.people p join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church and cp.ended_at is null and cp.source = 'instituto'
                  where p.id = p_person and p.photo_file_id is null and p.status not in ('merged','restricted') and p.anonymized_at is null
                    and p.created_by = app.current_user_account_id() and p.created_at > now() - interval '1 day')
$f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_ve_pessoa(uuid,uuid), private.v39_gab_photo_new(uuid,uuid), app.v39_gab_photo_name_ok(text,boolean),
  app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) from public, anon, authenticated
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_photo_name_ok(text,boolean), app.v39_gab_photo(uuid,uuid), app.v39_gab_ficha(uuid,uuid), app.v39_gab_print_log(uuid,jsonb) to authenticated
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_select on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, false))
$cmd$;
execute $cmd$
drop policy if exists p_gab_photos_insert on storage.objects
$cmd$;
execute $cmd$
create policy p_gab_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'person-photos' and app.v39_gab_photo_name_ok(name, true))
$cmd$;
  ok := ok || 'reverter,reaplicar';
  raise exception 'TESTE GAB_2B CONCLUIDO (nada foi gravado): %', ok;
end $t$;
