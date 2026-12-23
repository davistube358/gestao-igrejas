-- GAB_2 · reverter a virada. Aborta se ja houver algo feito no Gabinete. Rodar o arquivo inteiro de uma vez.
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
end $r$;
