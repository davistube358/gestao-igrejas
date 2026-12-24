-- GAB_6: cada pastor ve so a propria agenda; excluir agenda (nada e apagado: fica marcada, com motivo).
begin;
set local lock_timeout = '3s';
alter table app.pastoral_agendas add column if not exists excluded_at timestamptz, add column if not exists excluded_by uuid, add column if not exists excluded_reason text;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda(uuid,date,date)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$and (v_sched or id = any (v_mine))$o$, $n$and excluded_at is null and ((v_sched and not v_care) or id = any (v_mine))$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_access(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$person_id = v_me and not removed order by$o$, $n$person_id = v_me and not removed and excluded_at is null order by$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_access'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'Somente o dono altera a agenda'); end if;$o$, $n$'Somente o dono altera a agenda'); end if;
    if g.excluded_at is not null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda excluida'); end if;$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_panel(uuid,text)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me$o$, $n$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_panel'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_pending(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me$o$, $n$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_pending'; end if;
  execute d;
end $x$;
create or replace function app.v39_gab_agenda_delete(p_church_id uuid, p_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_motivo text := btrim(coalesce(p_motivo, '')); v_hoje date;
begin
  perform private.v39_gab_write(p_church_id);
  select * into g from app.pastoral_agendas where id = p_id and church_id = p_church_id and excluded_at is null for update;
  if not private.v39_gab_owner(p_church_id, p_id) then perform private.v39_perfis_need_master(p_church_id); end if;   -- dono ou Master
  if g.id is null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda nao encontrada'); end if;
  if length(v_motivo) < 3 then perform app.raise_domain_error('GAB_REASON_REQUIRED', 'Informe o motivo'); end if;
  v_hoje := (now() at time zone private.v39_cal_tz(p_church_id))::date;
  if exists (select 1 from app.pastoral_appointments where agenda_id = g.id and status in ('scheduled','confirmed') and appointment_date >= v_hoje) then
    perform app.raise_domain_error('GAB_AGENDA_HAS_APPOINTMENTS', 'Cancele ou remarque os atendimentos pendentes antes'); end if;
  update app.pastoral_agendas set active = false, removed = true, excluded_at = now(), excluded_by = app.current_user_account_id(),
         excluded_reason = left(v_motivo, 300), updated_at = now(), updated_by_user_account_id = app.current_user_account_id() where id = g.id;
  perform private.v39_gab_log(p_church_id, 'agenda', g.id, 'excluded', jsonb_build_object('motivo', left(v_motivo, 300)));
  return jsonb_build_object('ok', true);
end $f$;
create or replace function app.v39_gab_agenda_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_hoje date;
begin
  perform private.v39_gab_me(p_church_id);
  perform private.v39_perfis_need_master(p_church_id);   -- so o Master; nome e contagem, nunca o conteudo
  v_hoje := (now() at time zone private.v39_cal_tz(p_church_id))::date;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'pastor', coalesce(nullif(p.preferred_name, ''), p.full_name), 'ativa', g.active,
      'pendentes', (select count(*) from app.pastoral_appointments a where a.agenda_id = g.id and a.status in ('scheduled','confirmed') and a.appointment_date >= v_hoje)) order by p.full_name)
    from app.pastoral_agendas g join app.people p on p.id = g.person_id where g.church_id = p_church_id and g.excluded_at is null), '[]'::jsonb);
end $f$;
revoke all on function app.v39_gab_agenda_delete(uuid,uuid,text), app.v39_gab_agenda_list(uuid) from public, anon;
grant execute on function app.v39_gab_agenda_delete(uuid,uuid,text), app.v39_gab_agenda_list(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
