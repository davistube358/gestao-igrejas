-- GAB_2 · virada: a agenda pastoral passa do Instituto para o Gabinete. A agenda de saude nao muda.
-- Exige GAB_1 aplicada. Publicar o front da GAB-2 antes. Testar com GAB_2_virada_teste_rollback.sql.
-- Reversao: GAB_2_virada_reverter.sql. Rodar o arquivo inteiro de uma vez (transacao unica).
set local lock_timeout = '3s';

-- ninguém grava na agenda antiga enquanto a virada acontece
lock table app.institute_agendas, app.institute_appointments, app.v39_inst_records in share row exclusive mode;

alter table app.pastoral_church_state add column if not exists legacy_active_agenda_ids uuid[] not null default '{}';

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
end $f$;

create or replace function private.v39_gab_oculta(p_church uuid, p_tipo text)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select coalesce(p_tipo, '') = 'pastoral' and private.v39_gab_live(p_church)
$f$;

-- igreja criada depois da virada já nasce no Gabinete
create or replace function private.v39_gab_nova_igreja()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app' as $f$
begin
  insert into app.pastoral_church_state (church_id) values (new.id) on conflict (church_id) do nothing;
  return new;
end $f$;

revoke all on function private.v39_gab_bloqueia(uuid,uuid,text,uuid), private.v39_gab_oculta(uuid,text), private.v39_gab_nova_igreja() from public, anon, authenticated;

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
end $f$;

drop trigger if exists trg_v39_gab_nova_igreja on app.churches;

create trigger trg_v39_gab_nova_igreja after insert on app.churches for each row execute function private.v39_gab_nova_igreja();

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
end $f$;
