-- Reverte GAB_7 (volta a exclusao direta da GAB_6, com a regra do PRES_2). As colunas ficam: guardam o historico.
begin;
set local lock_timeout = '3s';
do $x$ declare d text := pg_get_functiondef('app.v39_gab_access(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'pessoaId', v_me, 'excluir', private.v39_gab_pode_excluir(p_church_id), 'cuidar', private.v39_gab_cuida(p_church_id),$o$, $n$'pessoaId', v_me,$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_access'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_list(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$if not private.v39_gab_pode_excluir(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o Pastor Presidente ou o Master'); end if;$o$, $n$perform private.v39_perfis_need_master(p_church_id);$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_list'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$if g.excluded_at is not null or g.exclusion_requested_at is not null then$o$, $n$if g.excluded_at is not null then$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$if v_id is null and exists (select 1 from app.pastoral_agendas x where x.church_id = p_church_id and x.person_id = v_me and x.excluded_at is null and x.exclusion_requested_at is not null) then
    perform app.raise_domain_error('GAB_EXCLUSION_PENDING', 'Exclusao ja pedida'); end if;
  if length(v_tit) < 2 then$o$, $n$if length(v_tit) < 2 then$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda(uuid,date,date)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'minha', g.id = any (v_mine), 'exclusaoPedida', g.exclusion_requested_at is not null,$o$, $n$'minha', g.id = any (v_mine),$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_list(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'ativa', g.active, 'pedida', g.exclusion_requested_at is not null,$o$, $n$'ativa', g.active,$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_list'; end if;
  execute d;
end $x$;
create or replace function app.v39_gab_agenda_delete(p_church_id uuid, p_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare g app.pastoral_agendas; v_motivo text := btrim(coalesce(p_motivo, '')); v_hoje date;
begin
  perform private.v39_gab_write(p_church_id);
  select * into g from app.pastoral_agendas where id = p_id and church_id = p_church_id and excluded_at is null for update;
  if not private.v39_gab_owner(p_church_id, p_id) and not private.v39_pastor_presidente(app.current_user_account_id(), p_church_id) then perform private.v39_perfis_need_master(p_church_id); end if;   -- dono ou Master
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
drop function if exists app.v39_gab_agenda_confirm(uuid,uuid,boolean), app.v39_gab_reagendar_list(uuid), app.v39_gab_reagendar_feito(uuid,uuid), private.v39_gab_avisar_sec(uuid,uuid,text,text,text,uuid), private.v39_gab_master(uuid), private.v39_gab_pode_excluir(uuid), private.v39_gab_cuida(uuid);
notify pgrst, 'reload schema';
commit;
