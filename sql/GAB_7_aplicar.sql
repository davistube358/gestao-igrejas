-- GAB_7: exclusao de agenda com confirmacao da Secretaria e lista de reagendamento.
begin;
set local lock_timeout = '3s';
alter table app.pastoral_agendas add column if not exists exclusion_requested_at timestamptz, add column if not exists exclusion_requested_by uuid, add column if not exists exclusion_was_active boolean;
alter table app.pastoral_appointments add column if not exists reschedule_pending boolean not null default false;
create or replace function private.v39_gab_master(p_church uuid)
returns boolean language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  perform private.v39_perfis_need_master(p_church); return true;
exception when others then return false;
end $f$;
-- quem exclui agenda: Master ou Pastor Presidente (regra unica do PRES_1: Pastor + marca senior_pastor)
create or replace function private.v39_gab_pode_excluir(p_church uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select private.v39_gab_master(p_church) or coalesce(private.v39_pastor_presidente(app.current_user_account_id(), p_church), false)
$f$;
-- quem confirma a exclusao e reagenda: Secretaria ou Master
create or replace function private.v39_gab_cuida(p_church uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select private.v39_gab_ver_nomes(p_church) or private.v39_gab_master(p_church)
$f$;
create or replace function private.v39_gab_avisar_sec(p_church uuid, p_ator uuid, p_tipo text, p_titulo text, p_texto text, p_src uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v uuid[]; x uuid;
begin
  select array_agg(distinct u.person_id) into v from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
   where c.church_id = p_church and c.status = 'active' and u.person_id is not null
     and private.v39_pode_conta(p_church, u.id, 'pastoral.schedule') and not private.v39_pode_conta(p_church, u.id, 'pastoral.care');
  if v is null then
    select array_agg(distinct u.person_id) into v from app.church_user_access c join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
      join app.user_profile_assignments upa on upa.church_user_access_id = c.id join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' and ap.is_active
     where c.church_id = p_church and c.status = 'active' and u.person_id is not null
       and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now());
  end if;
  foreach x in array coalesce(v, '{}') loop
    begin
      perform private.v39_gab_avisar(p_church, x, p_ator, p_tipo, p_titulo, p_texto, 'pastoral_agenda', p_src, now()::text, jsonb_build_object('agendaId', p_src, 'aba', 'reagendar'));
    exception when others then raise warning 'GAB_7: aviso nao enviado: %', sqlerrm;
    end;
  end loop;
end $f$;
create or replace function app.v39_gab_agenda_delete(p_church_id uuid, p_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_motivo text := btrim(coalesce(p_motivo, '')); v_me uuid; v_nome text;
begin
  v_me := private.v39_gab_write(p_church_id);
  select * into g from app.pastoral_agendas where id = p_id and church_id = p_church_id and excluded_at is null for update;
  if not private.v39_gab_pode_excluir(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o Pastor Presidente ou o Master'); end if;   -- excluir agenda inteira
  if g.id is null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda nao encontrada'); end if;
  if g.exclusion_requested_at is not null then perform app.raise_domain_error('GAB_EXCLUSION_PENDING', 'Exclusao ja pedida'); end if;
  if length(v_motivo) < 3 then perform app.raise_domain_error('GAB_REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.pastoral_agendas set active = false, exclusion_requested_at = now(), exclusion_requested_by = app.current_user_account_id(),
         exclusion_was_active = g.active, excluded_reason = left(v_motivo, 300), updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = g.id;
  perform private.v39_gab_log(p_church_id, 'agenda', g.id, 'exclusion_requested', jsonb_build_object('motivo', left(v_motivo, 300)));
  select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = g.person_id;
  perform private.v39_gab_avisar_sec(p_church_id, v_me, 'gab_exclusao_pedida', 'Confirmar exclusão de agenda',
    'Foi pedida a exclusão da agenda de ' || coalesce(v_nome, 'um pastor') || '. Abra o Gabinete para confirmar.', g.id);
  return jsonb_build_object('ok', true, 'solicitada', true);
end $f$;
create or replace function app.v39_gab_agenda_confirm(p_church_id uuid, p_id uuid, p_confirmar boolean)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_me uuid; v_nome text; v_n integer;
begin
  v_me := private.v39_gab_write(p_church_id);
  if not private.v39_gab_cuida(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a Secretaria ou o Master'); end if;
  perform pg_advisory_xact_lock(hashtext('v39gab:' || p_church_id::text));
  select * into g from app.pastoral_agendas where id = p_id and church_id = p_church_id and excluded_at is null and exclusion_requested_at is not null for update;
  if g.id is null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Pedido nao encontrado'); end if;
  select coalesce(nullif(btrim(preferred_name), ''), full_name) into v_nome from app.people where id = g.person_id;
  if not coalesce(p_confirmar, false) then
    update app.pastoral_agendas set active = coalesce(g.exclusion_was_active, true) and not exists (select 1 from app.pastoral_agendas o where o.church_id = g.church_id and o.person_id = g.person_id and o.active and o.id <> g.id),
           exclusion_requested_at = null, exclusion_requested_by = null, exclusion_was_active = null, excluded_reason = null, updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = g.id;
    perform private.v39_gab_log(p_church_id, 'agenda', g.id, 'exclusion_refused', '{}'::jsonb);
    begin
      perform private.v39_gab_avisar(p_church_id, g.person_id, v_me, 'gab_exclusao_recusada', 'Exclusão de agenda não confirmada', 'Sua agenda pastoral continua ativa.', 'pastoral_agenda', g.id, now()::text, jsonb_build_object('agendaId', g.id));
    exception when others then raise warning 'GAB_7: aviso nao enviado: %', sqlerrm;
    end;
    return jsonb_build_object('ok', true, 'excluida', false);
  end if;
  update app.pastoral_appointments set status = 'cancelled', cancel_reason = 'Agenda excluída', reschedule_pending = true, updated_at = now(), updated_by_user_account_id = app.current_user_account_id()
   where agenda_id = g.id and status in ('scheduled','confirmed') and (appointment_date + start_time) > (now() at time zone private.v39_cal_tz(p_church_id));   -- o que ja comecou hoje nao se reagenda
  get diagnostics v_n = row_count;
  update app.pastoral_agendas set active = false, removed = true, excluded_at = now(), excluded_by = app.current_user_account_id(), updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = g.id;
  perform private.v39_gab_log(p_church_id, 'agenda', g.id, 'excluded', jsonb_build_object('cancelados', v_n));
  if v_n > 0 then perform private.v39_gab_avisar_sec(p_church_id, null, 'gab_reagendar', 'Reagendar atendimentos',
    v_n || ' atendimento(s) da agenda de ' || coalesce(v_nome, 'um pastor') || ' precisam ser reagendados. Abra o Gabinete e fale com cada pessoa.', g.id); end if;
  return jsonb_build_object('ok', true, 'excluida', true, 'reagendar', v_n);
end $f$;
create or replace function app.v39_gab_reagendar_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  perform private.v39_gab_me(p_church_id);
  if not private.v39_gab_cuida(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a Secretaria ou o Master'); end if;
  return jsonb_build_object(
    'solicitacoes', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'pastor', coalesce(nullif(p.preferred_name, ''), p.full_name), 'motivo', coalesce(g.excluded_reason, ''),
        'pendentes', (select count(*) from app.pastoral_appointments a where a.agenda_id = g.id and a.status in ('scheduled','confirmed') and (a.appointment_date + a.start_time) > (now() at time zone private.v39_cal_tz(p_church_id)))) order by g.exclusion_requested_at)
      from app.pastoral_agendas g join app.people p on p.id = g.person_id where g.church_id = p_church_id and g.excluded_at is null and g.exclusion_requested_at is not null), '[]'::jsonb),
    'reagendar', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'pessoaId', a.person_id, 'pessoaNome', coalesce(pe.full_name, a.person_name, ''), 'pessoaCodigo', coalesce(pe.person_code::text, ''),
        'fone', coalesce((select c.contact_value from app.person_contacts c where c.person_id = pe.id and c.contact_type in ('whatsapp','phone') and c.valid_until is null and coalesce(c.contact_allowed, true)
                           order by c.is_primary desc, (c.contact_type = 'whatsapp') desc, c.created_at desc limit 1), ''),
        'data', a.appointment_date, 'inicio', to_char(a.start_time, 'HH24:MI'), 'pastor', coalesce(nullif(p.preferred_name, ''), p.full_name)) order by a.appointment_date, a.start_time)
      from app.pastoral_appointments a join app.pastoral_agendas g on g.id = a.agenda_id join app.people p on p.id = g.person_id
      left join app.people pe on pe.id = a.person_id and pe.anonymized_at is null and pe.status not in ('merged','restricted')
     where a.church_id = p_church_id and a.reschedule_pending
       and not exists (select 1 from app.pastoral_appointments b where b.church_id = a.church_id and b.person_id = a.person_id and b.id <> a.id
             and b.created_at >= g.excluded_at and b.status not in ('cancelled','rescheduled'))), '[]'::jsonb));
end $f$;
create or replace function app.v39_gab_reagendar_feito(p_church_id uuid, p_appointment_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  perform private.v39_gab_write(p_church_id);
  if not private.v39_gab_cuida(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a Secretaria ou o Master'); end if;
  update app.pastoral_appointments set reschedule_pending = false where id = p_appointment_id and church_id = p_church_id and reschedule_pending;
  if not found then perform app.raise_domain_error('APPOINTMENT_NOT_FOUND', 'Atendimento nao encontrado'); end if;
  perform private.v39_gab_log(p_church_id, 'appointment', p_appointment_id, 'reschedule_done', '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_access(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'pessoaId', v_me,$o$, $n$'pessoaId', v_me, 'excluir', private.v39_gab_pode_excluir(p_church_id), 'cuidar', private.v39_gab_cuida(p_church_id),$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_access'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_list(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$perform private.v39_perfis_need_master(p_church_id);$o$, $n$if not private.v39_gab_pode_excluir(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o Pastor Presidente ou o Master'); end if;$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_list'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$if g.excluded_at is not null then$o$, $n$if g.excluded_at is not null or g.exclusion_requested_at is not null then$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$if length(v_tit) < 2 then$o$, $n$if v_id is null and exists (select 1 from app.pastoral_agendas x where x.church_id = p_church_id and x.person_id = v_me and x.excluded_at is null and x.exclusion_requested_at is not null) then
    perform app.raise_domain_error('GAB_EXCLUSION_PENDING', 'Exclusao ja pedida'); end if;
  if length(v_tit) < 2 then$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda(uuid,date,date)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'minha', g.id = any (v_mine),$o$, $n$'minha', g.id = any (v_mine), 'exclusaoPedida', g.exclusion_requested_at is not null,$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_list(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'ativa', g.active,$o$, $n$'ativa', g.active, 'pedida', g.exclusion_requested_at is not null,$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_list'; end if;
  execute d;
end $x$;
revoke all on function app.v39_gab_agenda_confirm(uuid,uuid,boolean), app.v39_gab_reagendar_list(uuid), app.v39_gab_reagendar_feito(uuid,uuid), app.v39_gab_agenda_delete(uuid,uuid,text) from public, anon;
grant execute on function app.v39_gab_agenda_confirm(uuid,uuid,boolean), app.v39_gab_reagendar_list(uuid), app.v39_gab_reagendar_feito(uuid,uuid), app.v39_gab_agenda_delete(uuid,uuid,text) to authenticated;
revoke all on function private.v39_gab_master(uuid), private.v39_gab_pode_excluir(uuid), private.v39_gab_cuida(uuid), private.v39_gab_avisar_sec(uuid,uuid,text,text,text,uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
commit;
