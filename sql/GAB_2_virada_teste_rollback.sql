-- GAB_2 · teste com rollback (gerado do aplicar e do reverter). Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  acc uuid[]; au uuid[]; pe uuid[]; cua uuid[]; r jsonb; d0 jsonb; d1 jsonb; j jsonb; ok text := ''; h0 text; f0 jsonb; f1 jsonb; s text; n int; nova uuid; ids0 text;
  d date; prof uuid; hprof uuid; ag uuid; hag uuid; a1 uuid; a2 uuid; ha uuid; pac uuid; key text; i int; gag uuid; gap uuid;
  hq text := $q$select md5(coalesce((select string_agg((to_jsonb(g) - 'migrated_at')::text, '' order by g.id) from app.institute_agendas g where g.agenda_type <> 'pastoral'), '')
     || coalesce((select string_agg((to_jsonb(a) - 'migrated_at')::text, '' order by a.id) from app.institute_appointments a join app.institute_agendas g on g.id = a.agenda_id where g.agenda_type <> 'pastoral'), '')
     || coalesce((select string_agg(to_jsonb(x)::text, '' order by x.id) from app.v39_inst_records x), '')
     || coalesce((select string_agg(to_jsonb(y)::text, '' order by y.id) from app.institute_professionals y), ''))$q$;
  fq text := $q$select jsonb_object_agg(oid::regprocedure::text, md5(prosrc)) from pg_proc where proname = any (array['v39_inst_agenda_hours','v39_inst_dados','v39_inst_record_save','v39_inst_reschedule','v39_inst_save_agenda','v39_inst_schedule','v39_inst_set_status','v39_save_institute_agenda','v39_save_institute_appointment','v39_set_institute_appointment_status'])$q$;
begin
  set local lock_timeout = '3s';
  execute $c$create function pg_temp.gab_as(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', a::text, true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.gab_err(q text) returns text language plpgsql as $x$ begin execute q; return 'OK'; exception when others then return sqlerrm; end $x$$c$;
  execute $c$create function pg_temp.gab_chk(cond boolean, m text) returns void language plpgsql as $x$ begin if cond is not true then raise exception 'FALHOU %', m; end if; end $x$$c$;
  -- 1 pastor (agenda pastoral), 2 master, 3 profissional de saude
  select array_agg(z.id), array_agg(z.auth_user_id), array_agg(z.person_id), array_agg(z.cua) into acc, au, pe, cua from (
    select ua.id, ua.auth_user_id, ua.person_id, a.id as cua from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active'
     where ua.status = 'active' and a.ended_at is null
       and not exists (select 1 from app.institute_professionals ip where ip.church_id = c and ip.person_id = ua.person_id) order by ua.id limit 3) z;
  perform pg_temp.gab_chk(array_length(acc, 1) = 3 and (select count(distinct x) from unnest(pe) x) = 3, '3 contas');
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id = any (cua) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = acc[2], revocation_reason = 'teste' where church_user_access_id = any (cua) and revoked_at is null;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select cua[v.i], p.id, now() - interval '1 second', 'teste' from (values (1,'pastor'),(2,'master'),(3,'disciple')) v(i, code) join app.access_profiles p on p.code = v.code and p.church_id is null;
  insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification)
  select cua[v.i], p.id, 'allow', 'church', c, 'teste' from (values (1,'institute.care.pastoral'),(1,'pastoral.care'),(3,'institute.care.health'),(2,'institute.staff.manage'),(2,'institute.sessions.manage')) v(i, code) join app.permissions p on p.code = v.code;
  d := (now() at time zone 'America/Sao_Paulo')::date + 9; key := private.v39_inst_rec_key();
  insert into app.people (full_name) values ('Zz Paciente Ficticio Virada') returning id into pac;
  insert into app.church_people (church_id, person_id, status, started_at) values (c, pac, 'visiting', current_date);
  insert into app.institute_professionals (church_id, person_id, name, specialty, active) values (c, pe[1], 'Teste Pastor', 'Pastor', true) returning id into prof;
  insert into app.institute_professionals (church_id, person_id, name, specialty, active) values (c, pe[3], 'Teste Saude', 'Clinica', true) returning id into hprof;
  insert into app.institute_agendas (church_id, professional_id, agenda_type, title, active, settings) values (c, prof, 'pastoral', 'Teste virada', true, '{"duracao":60}') returning id into ag;
  insert into app.institute_agendas (church_id, professional_id, agenda_type, title, active, settings) values (c, hprof, 'saude', 'Teste saude', true, '{"duracao":30}') returning id into hag;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status, notes) values (c, ag, pac, 'AT90001', d, '09:00', '10:00', 'scheduled', 'assunto') returning id into a1;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status) values (c, ag, pac, 'AT90002', d - 30, '09:00', '10:00', 'completed') returning id into a2;
  insert into app.institute_appointments (church_id, agenda_id, patient_person_id, patient_key, appointment_date, start_time, end_time, status) values (c, hag, pac, 'AT90003', d, '14:00', '14:30', 'scheduled') returning id into ha;
  j := jsonb_build_object('v', 2, 'appointment_id', a2, 'patient_person_id', pac, 'professional_id', prof, 'queixa', 'NOTA-ANTIGA', 'retorno', null);
  insert into app.v39_inst_records (church_id, appointment_id, patient_person_id, professional_id, reserved, encrypted_payload, content_hash)
  values (c, a2, pac, prof, true, encode(extensions.pgp_sym_encrypt(j::text, key, 'cipher-algo=aes256'), 'base64'), encode(extensions.digest(j::text, 'sha256'), 'hex'));
  execute hq into h0; execute fq into f0;
  select string_agg(id::text, ',' order by id) into ids0 from app.institute_agendas where agenda_type = 'pastoral' and active;
  perform pg_temp.gab_as(au[2]); d0 := app.v39_inst_dados(c, null, null);
  perform pg_temp.gab_chk(not (app.v39_gab_access(c)->>'virada')::boolean and position(ag::text in (d0->'agendas')::text) > 0, 'antes');
execute $cmd$
-- ninguém grava na agenda antiga enquanto a virada acontece
lock table app.institute_agendas, app.institute_appointments, app.v39_inst_records in share row exclusive mode
$cmd$;
execute $cmd$
alter table app.pastoral_church_state add column if not exists legacy_active_agenda_ids uuid[] not null default '{}'
$cmd$;
execute $cmd$
-- recusa gravação na agenda pastoral antiga (só em igreja que já virou)
create or replace function private.v39_gab_bloqueia(p_church uuid, p_agenda uuid, p_tipo text default null, p_appointment uuid default null)
returns void language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if not private.v39_gab_live(p_church) then return; end if;
  if coalesce(p_tipo, '') = 'pastoral'
     or exists (select 1 from app.institute_agendas g where g.id = p_agenda and g.church_id = p_church and g.agenda_type = 'pastoral')
     or exists (select 1 from app.institute_appointments a join app.institute_agendas g on g.id = a.agenda_id
                 where a.id = p_appointment and a.church_id = p_church and g.agenda_type = 'pastoral') then
    perform app.raise_domain_error('GAB_MOVED', 'A agenda pastoral agora fica no Gabinete');
  end if;
end $f$
$cmd$;
execute $cmd$
create or replace function private.v39_gab_oculta(p_church uuid, p_tipo text)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select coalesce(p_tipo, '') = 'pastoral' and private.v39_gab_live(p_church)
$f$
$cmd$;
execute $cmd$
-- igreja criada depois da virada já nasce no Gabinete
create or replace function private.v39_gab_nova_igreja()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app' as $f$
begin
  insert into app.pastoral_church_state (church_id) values (new.id) on conflict (church_id) do nothing;
  return new;
end $f$
$cmd$;
execute $cmd$
revoke all on function private.v39_gab_bloqueia(uuid,uuid,text,uuid), private.v39_gab_oculta(uuid,text), private.v39_gab_nova_igreja() from public, anon, authenticated
$cmd$;
execute $cmd$
-- virada: copia o que falta, liga a marca e inativa as agendas pastorais antigas
do $f$
declare r record; j jsonb;
begin
  for r in select id from app.churches order by id loop
    if private.v39_gab_live(r.id) then continue; end if;
    j := private.v39_gab_migrate(r.id);
    if not coalesce((j->>'ok')::boolean, false) then raise exception 'GAB_2: a copia falhou na igreja %', r.id; end if;
    insert into app.pastoral_church_state (church_id, legacy_active_agenda_ids)
    select r.id, coalesce(array_agg(g.id), '{}') from app.institute_agendas g where g.church_id = r.id and g.agenda_type = 'pastoral' and g.active;
    update app.institute_appointments a set migrated_at = now() from app.institute_agendas g
     where g.id = a.agenda_id and g.church_id = r.id and g.agenda_type = 'pastoral';
    update app.institute_agendas set active = false, migrated_at = now() where church_id = r.id and agenda_type = 'pastoral';
  end loop;
end $f$
$cmd$;
execute $cmd$
drop trigger if exists trg_v39_gab_nova_igreja on app.churches
$cmd$;
execute $cmd$
create trigger trg_v39_gab_nova_igreja after insert on app.churches for each row execute function private.v39_gab_nova_igreja()
$cmd$;
execute $cmd$
-- recusas e leitura do Instituto: altera só o ponto indicado da definição que está no banco
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('app.v39_inst_save_agenda(uuid,jsonb)', $a$if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$, $a$perform private.v39_gab_bloqueia(p_church_id, v_id, v_tipo); if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$),
    ('app.v39_save_institute_agenda(uuid,uuid,jsonb)', $a$if coalesce(trim(p_payload->>'titulo'),'')='' then$a$, $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda_id, p_payload->>'tipo'); if coalesce(trim(p_payload->>'titulo'),'')='' then$a$),
    ('app.v39_save_institute_appointment(uuid,uuid,jsonb)', $a$v_agenda_id:=(p_payload->>'agendaId')::uuid;$a$, $a$v_agenda_id:=(p_payload->>'agendaId')::uuid; perform private.v39_gab_bloqueia(p_church_id, v_agenda_id, null, p_appointment_id);$a$),
    ('app.v39_set_institute_appointment_status(uuid,uuid,text)', $a$update app.institute_appointments$a$, $a$perform private.v39_gab_bloqueia(p_church_id, null, null, p_appointment_id); update app.institute_appointments$a$),
    ('app.v39_inst_schedule(uuid,jsonb)', $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if;$a$, $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if; perform private.v39_gab_bloqueia(p_church_id, nullif(p->>'agendaId', '')::uuid);$a$),
    ('app.v39_inst_reschedule(uuid,jsonb)', $a$update app.institute_appointments set status = 'rescheduled'$a$, $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); update app.institute_appointments set status = 'rescheduled'$a$),
    ('app.v39_inst_set_status(uuid,jsonb)', $a$if v_st not in ('scheduled'$a$, $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); if v_st not in ('scheduled'$a$),
    ('app.v39_inst_agenda_hours(uuid,uuid,jsonb)', $a$if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$, $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda); if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$),
    ('app.v39_inst_record_save(uuid,jsonb)', $a$if a.status in ('cancelled', 'rescheduled') then$a$, $a$perform private.v39_gab_bloqueia(p_church_id, null, null, a.id); if a.status in ('cancelled', 'rescheduled') then$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$left join app.institute_professionals ip on ip.id = g.professional_id where g.church_id = p_church_id$a$, $a$left join app.institute_professionals ip on ip.id = g.professional_id where not private.v39_gab_oculta(p_church_id, g.agenda_type) and g.church_id = p_church_id$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$, $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where v_prof is not null and a.church_id = p_church_id$a$, $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and v_prof is not null and a.church_id = p_church_id$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$case when z.past then 'pastoral' end$a$, $a$case when z.past and not private.v39_gab_oculta(p_church_id, 'pastoral') then 'pastoral' end$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where z.saude or z.past)$a$, $a$where z.saude or (z.past and not private.v39_gab_oculta(p_church_id, 'pastoral')))$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.b in v) > 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_2: % mudou no banco; revisar o ponto de insercao antes de aplicar', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
$cmd$;
  -- marca, agendas antigas e saúde
  perform pg_temp.gab_chk(not exists (select 1 from app.churches x where not private.v39_gab_live(x.id)), 'todas as igrejas viraram');
  perform pg_temp.gab_chk(not exists (select 1 from app.institute_agendas where agenda_type = 'pastoral' and (active or migrated_at is null)), 'antigas inativas');
  perform pg_temp.gab_chk((select count(*) from app.pastoral_appointments where migrated_from in (a1, a2)) = 2, 'copiados');
  execute hq into s; perform pg_temp.gab_chk(s = h0, 'saude identica no banco');
  perform pg_temp.gab_as(au[2]); d1 := app.v39_inst_dados(c, null, null);
  perform pg_temp.gab_chk(d1->'agendas' = (select coalesce(jsonb_agg(x order by o), '[]') from jsonb_array_elements(d0->'agendas') with ordinality t(x, o) where x->>'tipo' <> 'pastoral'), 'dados: agendas');
  perform pg_temp.gab_chk(d1->'atendimentos' = (select coalesce(jsonb_agg(x order by o), '[]') from jsonb_array_elements(d0->'atendimentos') with ordinality t(x, o)
      where exists (select 1 from jsonb_array_elements(d0->'agendas') g where g->>'id' = x->>'agendaId' and g->>'tipo' <> 'pastoral')), 'dados: atendimentos');
  perform pg_temp.gab_chk(d1->'profissionais' = d0->'profissionais' and d1->'perm' = d0->'perm', 'dados: profissionais');
  perform pg_temp.gab_chk(not exists (select 1 from jsonb_array_elements(d1->'elegiveis') x where x->'tipos' ? 'pastoral')
      and (select count(*) from jsonb_array_elements(d1->'elegiveis') x where x->'tipos' ? 'saude') = (select count(*) from jsonb_array_elements(d0->'elegiveis') x where x->'tipos' ? 'saude'), 'dados: elegiveis');
  perform pg_temp.gab_as(au[1]); r := app.v39_inst_dados(c, null, null);
  perform pg_temp.gab_chk(position(a1::text in r::text) = 0 and not (r->'pacientes' ? pac::text), 'pastor nao recebe pastoral');
  ok := ok || 'virada,saude-dados ';
  -- recusas
  perform pg_temp.gab_as(au[2]);
  foreach s in array array[
    format('select app.v39_inst_save_agenda(%L,%L)', c, jsonb_build_object('titulo', 'Zz nova', 'tipo', 'pastoral', 'pessoaId', pe[1])),
    format('select app.v39_inst_save_agenda(%L,%L)', c, jsonb_build_object('id', ag, 'titulo', 'Zz', 'tipo', 'saude', 'ativa', true)),
    format('select app.v39_save_institute_agenda(%L,null,%L)', c, '{"titulo":"Zz","tipo":"pastoral"}'),
    format('select app.v39_save_institute_agenda(%L,%L,%L)', c, ag, '{"titulo":"Zz","tipo":"saude"}'),
    format('select app.v39_save_institute_appointment(%L,null,%L)', c, jsonb_build_object('agendaId', ag, 'data', d, 'inicio', '11:00')),
    format('select app.v39_save_institute_appointment(%L,%L,%L)', c, a1, jsonb_build_object('agendaId', hag, 'data', d, 'inicio', '11:00')),
    format('select app.v39_set_institute_appointment_status(%L,%L,%L)', c, a1, 'cancelled'),
    format('select app.v39_inst_schedule(%L,%L)', c, jsonb_build_object('agendaId', ag, 'data', d, 'hora', '11:00', 'pessoaId', pac, 'autorizou', true)),
    format('select app.v39_inst_reschedule(%L,%L)', c, jsonb_build_object('id', a1, 'data', d + 7, 'hora', '09:00')),
    format('select app.v39_inst_reschedule(%L,%L)', c, jsonb_build_object('id', ha, 'agendaId', ag, 'data', d + 7, 'hora', '09:00')),
    format('select app.v39_inst_set_status(%L,%L)', c, jsonb_build_object('id', a1, 'status', 'confirmed')),
    format('select app.v39_inst_agenda_hours(%L,%L,%L)', c, ag, '{}')]
  loop
    n := coalesce(n, 0) + 1;
    s := pg_temp.gab_err(s);
    perform pg_temp.gab_chk(s = 'GAB_MOVED', 'recusa ' || n || ': ' || s);
  end loop;
  perform pg_temp.gab_as(au[1]);
  s := pg_temp.gab_err(format('select app.v39_inst_record_save(%L,%L)', c, jsonb_build_object('agendamentoId', a1, 'queixa', 'x')));
  perform pg_temp.gab_chk(s = 'GAB_MOVED', 'recusa prontuario: ' || s);
  s := pg_temp.gab_err(format('select app.save_my_health_record(%L,%L,%L,1::smallint,null,true)', c, a1, 'x'));
  perform pg_temp.gab_chk(s <> 'OK' and (select status = 'scheduled' from app.institute_appointments where id = a1), 'ficha legada: ' || s);
  ok := ok || 'recusas ';
  -- histórico continua legível pelo Instituto
  r := app.v39_inst_record_list(c, pac);
  perform pg_temp.gab_chk(position('NOTA-ANTIGA' in r::text) > 0, 'prontuario antigo');
  perform pg_temp.gab_chk(position(pac::text in app.v39_inst_my_patients(c, null)::text) > 0, 'meus pacientes');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_inst_patient_contact(%L,%L)', c, pac)) = 'OK', 'contato');
  -- Gabinete
  r := app.v39_gab_agenda(c);
  perform pg_temp.gab_chk((app.v39_gab_access(c)->>'virada')::boolean and (r->>'virada')::boolean and position('assunto' in r::text) > 0, 'gabinete');
  select id into gag from app.pastoral_agendas where migrated_from = ag;
  select id into gap from app.pastoral_appointments where migrated_from = a1;
  perform pg_temp.gab_chk(gag is not null and (select active from app.pastoral_agendas where id = gag), 'agenda nova ativa');
  ok := ok || 'historico,gabinete ';
  -- igreja nova e repetição
  insert into app.churches (name, slug) values ('Zz Igreja Ficticia', 'zz-igreja-ficticia-gab2') returning id into nova;
  perform pg_temp.gab_chk(private.v39_gab_live(nova), 'igreja nova');
  select md5(string_agg(to_jsonb(x)::text, '' order by church_id)) into s from app.pastoral_church_state x;
execute $cmd$
-- virada: copia o que falta, liga a marca e inativa as agendas pastorais antigas
do $f$
declare r record; j jsonb;
begin
  for r in select id from app.churches order by id loop
    if private.v39_gab_live(r.id) then continue; end if;
    j := private.v39_gab_migrate(r.id);
    if not coalesce((j->>'ok')::boolean, false) then raise exception 'GAB_2: a copia falhou na igreja %', r.id; end if;
    insert into app.pastoral_church_state (church_id, legacy_active_agenda_ids)
    select r.id, coalesce(array_agg(g.id), '{}') from app.institute_agendas g where g.church_id = r.id and g.agenda_type = 'pastoral' and g.active;
    update app.institute_appointments a set migrated_at = now() from app.institute_agendas g
     where g.id = a.agenda_id and g.church_id = r.id and g.agenda_type = 'pastoral';
    update app.institute_agendas set active = false, migrated_at = now() where church_id = r.id and agenda_type = 'pastoral';
  end loop;
end $f$
$cmd$;
  perform pg_temp.gab_chk((select md5(string_agg(to_jsonb(x)::text, '' order by church_id)) from app.pastoral_church_state x) = s, 'virar 2x');
  ok := ok || 'igreja-nova,repetir ';
  -- reverter com uso do Gabinete: aborta
  begin
    perform app.v39_gab_set_status(c, jsonb_build_object('id', gap, 'status', 'confirmed'));
    s := 'OK';
    begin
execute $rv$
do $r$
begin
  set local lock_timeout = '3s';
  lock table app.institute_agendas, app.institute_appointments in share row exclusive mode;
  lock table app.pastoral_agendas, app.pastoral_appointments, app.pastoral_availability in share row exclusive mode;
  if exists (select 1 from app.pastoral_history)
     or exists (select 1 from app.pastoral_agendas where migrated_from is null)
     or exists (select 1 from app.pastoral_appointments where migrated_from is null)
     or exists (select 1 from app.pastoral_availability where not migrated)
     or exists (select 1 from app.pastoral_note_log where action = 'save') then
    raise exception 'GAB_2 reverter: ja ha agenda, atendimento ou anotacao feitos no Gabinete; nao reverter para nao perder';
  end if;

  execute $p$
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('app.v39_inst_dados(uuid,date,date)', $a$where z.saude or (z.past and not private.v39_gab_oculta(p_church_id, 'pastoral')))$a$, $a$where z.saude or z.past)$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$case when z.past and not private.v39_gab_oculta(p_church_id, 'pastoral') then 'pastoral' end$a$, $a$case when z.past then 'pastoral' end$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and v_prof is not null and a.church_id = p_church_id$a$, $a$where v_prof is not null and a.church_id = p_church_id$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$, $a$where a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$left join app.institute_professionals ip on ip.id = g.professional_id where not private.v39_gab_oculta(p_church_id, g.agenda_type) and g.church_id = p_church_id$a$, $a$left join app.institute_professionals ip on ip.id = g.professional_id where g.church_id = p_church_id$a$),
    ('app.v39_inst_record_save(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, null, null, a.id); if a.status in ('cancelled', 'rescheduled') then$a$, $a$if a.status in ('cancelled', 'rescheduled') then$a$),
    ('app.v39_inst_agenda_hours(uuid,uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda); if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$, $a$if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$),
    ('app.v39_inst_set_status(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); if v_st not in ('scheduled'$a$, $a$if v_st not in ('scheduled'$a$),
    ('app.v39_inst_reschedule(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); update app.institute_appointments set status = 'rescheduled'$a$, $a$update app.institute_appointments set status = 'rescheduled'$a$),
    ('app.v39_inst_schedule(uuid,jsonb)', $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if; perform private.v39_gab_bloqueia(p_church_id, nullif(p->>'agendaId', '')::uuid);$a$, $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if;$a$),
    ('app.v39_set_institute_appointment_status(uuid,uuid,text)', $a$perform private.v39_gab_bloqueia(p_church_id, null, null, p_appointment_id); update app.institute_appointments$a$, $a$update app.institute_appointments$a$),
    ('app.v39_save_institute_appointment(uuid,uuid,jsonb)', $a$v_agenda_id:=(p_payload->>'agendaId')::uuid; perform private.v39_gab_bloqueia(p_church_id, v_agenda_id, null, p_appointment_id);$a$, $a$v_agenda_id:=(p_payload->>'agendaId')::uuid;$a$),
    ('app.v39_save_institute_agenda(uuid,uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda_id, p_payload->>'tipo'); if coalesce(trim(p_payload->>'titulo'),'')='' then$a$, $a$if coalesce(trim(p_payload->>'titulo'),'')='' then$a$),
    ('app.v39_inst_save_agenda(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, v_id, v_tipo); if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$, $a$if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.a in v) = 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_2 reverter: nao foi possivel restaurar %', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
  $p$;
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'app' and p.prosrc ~ 'v39_gab_(bloqueia|oculta)') then
    raise exception 'GAB_2 reverter: ficou alguma funcao do Instituto sem restaurar';
  end if;

  update app.institute_agendas g set active = true
    from app.pastoral_church_state s where s.church_id = g.church_id and g.id = any (s.legacy_active_agenda_ids);
  update app.institute_agendas set migrated_at = null where agenda_type = 'pastoral';
  update app.institute_appointments a set migrated_at = null from app.institute_agendas g where g.id = a.agenda_id and g.agenda_type = 'pastoral';

  drop trigger if exists trg_v39_gab_nova_igreja on app.churches;
  delete from app.pastoral_church_state;   -- é a marca da virada; as cópias ficam e são atualizadas na próxima virada
  alter table app.pastoral_church_state drop column if exists legacy_active_agenda_ids;
  drop function private.v39_gab_bloqueia(uuid,uuid,text,uuid);
  drop function private.v39_gab_oculta(uuid,text);
  drop function private.v39_gab_nova_igreja();
end $r$
$rv$;
    exception when others then s := sqlerrm; end;
    perform pg_temp.gab_chk(s like 'GAB_2 reverter: ja ha%', 'reverter com uso: ' || s);
    raise exception 'SUB';
  exception when others then if sqlerrm <> 'SUB' then raise; end if; end;
  -- saúde continua funcionando
  perform pg_temp.gab_as(au[2]);
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_inst_schedule(%L,%L)', c, jsonb_build_object('agendaId', hag, 'data', d, 'hora', '15:00', 'pessoaId', pac, 'autorizou', true))) = 'OK', 'saude: marcar');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_inst_set_status(%L,%L)', c, jsonb_build_object('id', ha, 'status', 'confirmed'))) = 'OK', 'saude: situacao');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_inst_reschedule(%L,%L)', c, jsonb_build_object('id', ha, 'data', d + 7, 'hora', '14:00'))) = 'OK', 'saude: remarcar');
  perform pg_temp.gab_chk(pg_temp.gab_err(format('select app.v39_inst_save_agenda(%L,%L)', c, jsonb_build_object('id', hag, 'titulo', 'Teste saude 2', 'tipo', 'saude', 'profissionalId', hprof))) = 'OK', 'saude: agenda');
  ok := ok || 'reverter-aborta,saude ';
  -- reverter limpo
execute $rv$
do $r$
begin
  set local lock_timeout = '3s';
  lock table app.institute_agendas, app.institute_appointments in share row exclusive mode;
  lock table app.pastoral_agendas, app.pastoral_appointments, app.pastoral_availability in share row exclusive mode;
  if exists (select 1 from app.pastoral_history)
     or exists (select 1 from app.pastoral_agendas where migrated_from is null)
     or exists (select 1 from app.pastoral_appointments where migrated_from is null)
     or exists (select 1 from app.pastoral_availability where not migrated)
     or exists (select 1 from app.pastoral_note_log where action = 'save') then
    raise exception 'GAB_2 reverter: ja ha agenda, atendimento ou anotacao feitos no Gabinete; nao reverter para nao perder';
  end if;

  execute $p$
do $f$
declare r record; v text;
begin
  for r in select * from (values
    ('app.v39_inst_dados(uuid,date,date)', $a$where z.saude or (z.past and not private.v39_gab_oculta(p_church_id, 'pastoral')))$a$, $a$where z.saude or z.past)$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$case when z.past and not private.v39_gab_oculta(p_church_id, 'pastoral') then 'pastoral' end$a$, $a$case when z.past then 'pastoral' end$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and v_prof is not null and a.church_id = p_church_id$a$, $a$where v_prof is not null and a.church_id = p_church_id$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$where not private.v39_gab_oculta(p_church_id, g.agenda_type) and a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$, $a$where a.church_id = p_church_id and a.appointment_date between v_de and v_ate$a$),
    ('app.v39_inst_dados(uuid,date,date)', $a$left join app.institute_professionals ip on ip.id = g.professional_id where not private.v39_gab_oculta(p_church_id, g.agenda_type) and g.church_id = p_church_id$a$, $a$left join app.institute_professionals ip on ip.id = g.professional_id where g.church_id = p_church_id$a$),
    ('app.v39_inst_record_save(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, null, null, a.id); if a.status in ('cancelled', 'rescheduled') then$a$, $a$if a.status in ('cancelled', 'rescheduled') then$a$),
    ('app.v39_inst_agenda_hours(uuid,uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda); if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$, $a$if not (v_ger or (v_prof is not null and g.professional_id = v_prof)) then$a$),
    ('app.v39_inst_set_status(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); if v_st not in ('scheduled'$a$, $a$if v_st not in ('scheduled'$a$),
    ('app.v39_inst_reschedule(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, a.agenda_id); update app.institute_appointments set status = 'rescheduled'$a$, $a$update app.institute_appointments set status = 'rescheduled'$a$),
    ('app.v39_inst_schedule(uuid,jsonb)', $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if; perform private.v39_gab_bloqueia(p_church_id, nullif(p->>'agendaId', '')::uuid);$a$, $a$if v_me is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Usuario nao autenticado'); end if;$a$),
    ('app.v39_set_institute_appointment_status(uuid,uuid,text)', $a$perform private.v39_gab_bloqueia(p_church_id, null, null, p_appointment_id); update app.institute_appointments$a$, $a$update app.institute_appointments$a$),
    ('app.v39_save_institute_appointment(uuid,uuid,jsonb)', $a$v_agenda_id:=(p_payload->>'agendaId')::uuid; perform private.v39_gab_bloqueia(p_church_id, v_agenda_id, null, p_appointment_id);$a$, $a$v_agenda_id:=(p_payload->>'agendaId')::uuid;$a$),
    ('app.v39_save_institute_agenda(uuid,uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, p_agenda_id, p_payload->>'tipo'); if coalesce(trim(p_payload->>'titulo'),'')='' then$a$, $a$if coalesce(trim(p_payload->>'titulo'),'')='' then$a$),
    ('app.v39_inst_save_agenda(uuid,jsonb)', $a$perform private.v39_gab_bloqueia(p_church_id, v_id, v_tipo); if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$, $a$if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED'$a$)) t(f, a, b)
  loop
    v := pg_get_functiondef(r.f::regprocedure);
    if position(r.a in v) = 0 then continue; end if;
    if length(v) - length(replace(v, r.a, '')) <> length(r.a) then
      raise exception 'GAB_2 reverter: nao foi possivel restaurar %', r.f; end if;
    execute replace(v, r.a, r.b);
  end loop;
end $f$
  $p$;
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'app' and p.prosrc ~ 'v39_gab_(bloqueia|oculta)') then
    raise exception 'GAB_2 reverter: ficou alguma funcao do Instituto sem restaurar';
  end if;

  update app.institute_agendas g set active = true
    from app.pastoral_church_state s where s.church_id = g.church_id and g.id = any (s.legacy_active_agenda_ids);
  update app.institute_agendas set migrated_at = null where agenda_type = 'pastoral';
  update app.institute_appointments a set migrated_at = null from app.institute_agendas g where g.id = a.agenda_id and g.agenda_type = 'pastoral';

  drop trigger if exists trg_v39_gab_nova_igreja on app.churches;
  delete from app.pastoral_church_state;   -- é a marca da virada; as cópias ficam e são atualizadas na próxima virada
  alter table app.pastoral_church_state drop column if exists legacy_active_agenda_ids;
  drop function private.v39_gab_bloqueia(uuid,uuid,text,uuid);
  drop function private.v39_gab_oculta(uuid,text);
  drop function private.v39_gab_nova_igreja();
end $r$
$rv$;
  execute fq into f1;
  perform pg_temp.gab_chk(f1 = f0, 'funcoes restauradas: ' || coalesce((select string_agg(k, ', ') from jsonb_object_keys(f0) k where f0->>k is distinct from f1->>k), '(lista de funcoes mudou)'));
  select string_agg(id::text, ',' order by id) into s from app.institute_agendas where agenda_type = 'pastoral' and active;
  perform pg_temp.gab_chk(s is not distinct from ids0, 'agendas reativadas');
  perform pg_temp.gab_chk(not exists (select 1 from app.institute_agendas where migrated_at is not null) and not exists (select 1 from app.pastoral_church_state)
      and not exists (select 1 from pg_trigger where tgname = 'trg_v39_gab_nova_igreja') and to_regprocedure('private.v39_gab_oculta(uuid,text)') is null, 'reverter');
  perform pg_temp.gab_chk((select count(*) from app.pastoral_appointments where migrated_from in (a1, a2)) = 2, 'copias mantidas');
  perform pg_temp.gab_chk(not (app.v39_gab_access(c)->>'virada')::boolean, 'virada desligada');
  ok := ok || 'reverter';
  raise exception 'TESTE GAB_2 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
