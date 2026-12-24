-- TESTE GAB_6 (rollback): cada pastor ve so a propria agenda; excluir agenda (nada e apagado: fica marcada, com motivo).
do $t$
declare c uuid := 'dec0de00-0000-4000-8000-000000000001'; au_m uuid; au_v uuid; pe_m uuid; pe_o uuid; outra uuid; minha uuid; ap_o uuid; r jsonb; s text; ok text := '';
begin
  set local lock_timeout = '3s';
execute $cmd$
alter table app.pastoral_agendas add column if not exists excluded_at timestamptz, add column if not exists excluded_by uuid, add column if not exists excluded_reason text
$cmd$;
execute $cmd$
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda(uuid,date,date)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$and (v_sched or id = any (v_mine))$o$, $n$and excluded_at is null and ((v_sched and not v_care) or id = any (v_mine))$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda'; end if;
  execute d;
end $x$
$cmd$;
execute $cmd$
do $x$ declare d text := pg_get_functiondef('app.v39_gab_access(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$person_id = v_me and not removed order by$o$, $n$person_id = v_me and not removed and excluded_at is null order by$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_access'; end if;
  execute d;
end $x$
$cmd$;
execute $cmd$
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'Somente o dono altera a agenda'); end if;$o$, $n$'Somente o dono altera a agenda'); end if;
    if g.excluded_at is not null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda excluida'); end if;$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$
$cmd$;
execute $cmd$
do $x$ declare d text := pg_get_functiondef('app.v39_gab_panel(uuid,text)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me$o$, $n$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_panel'; end if;
  execute d;
end $x$
$cmd$;
execute $cmd$
do $x$ declare d text := pg_get_functiondef('app.v39_gab_pending(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me$o$, $n$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_pending'; end if;
  execute d;
end $x$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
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
end $f$
$cmd$;
execute $cmd$
revoke all on function app.v39_gab_agenda_delete(uuid,uuid,text), app.v39_gab_agenda_list(uuid) from public, anon
$cmd$;
execute $cmd$
grant execute on function app.v39_gab_agenda_delete(uuid,uuid,text), app.v39_gab_agenda_list(uuid) to authenticated
$cmd$;

  execute $c$create function pg_temp.as_(a uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claim.sub', coalesce(a::text, ''), true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true); end $x$$c$;
  execute $c$create function pg_temp.err(q text) returns text language plpgsql as $x$ begin execute q; return 'OK'; exception when others then return sqlerrm; end $x$$c$;
  -- contas da Demo: Master e um voluntario sem ser Master
  select ua.auth_user_id, ua.person_id into au_m, pe_m from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = c and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master'
    join app.pastoral_agendas g on g.church_id = c and g.person_id = ua.person_id and g.excluded_at is null limit 1;
  if au_m is null then raise exception 'FALHOU sem Master com agenda na Demo'; end if;
  select ua.auth_user_id into au_v from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = c and cua.status = 'active'
   where ua.auth_user_id is not null and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
         where upa.church_user_access_id = cua.id and ap.code in ('master','pastor','secretaria','secretary')) limit 1;
  select cp.person_id into pe_o from app.church_people cp where cp.church_id = c and cp.ended_at is null and cp.person_id <> pe_m
     and not exists (select 1 from app.pastoral_agendas g where g.church_id = c and g.person_id = cp.person_id) limit 1;
  insert into app.pastoral_agendas (church_id, person_id, title, slot_minutes, weekly, active) values (c, pe_o, 'Outro pastor (teste)', 30, '[]', true) returning id into outra;
  insert into app.pastoral_appointments (church_id, agenda_id, person_id, protocol, appointment_date, start_time, end_time, status)
    values (c, outra, pe_o, 'TESTE-GAB6', current_date + 3, '10:00', '10:30', 'scheduled') returning id into ap_o;
  select id into minha from app.pastoral_agendas where church_id = c and person_id = pe_m and excluded_at is null order by active desc limit 1;

  perform pg_temp.as_(au_m);
  r := app.v39_gab_agenda(c, current_date - 30, current_date + 30);
  if exists (select 1 from jsonb_array_elements(r->'agendas') x where not (x->>'minha')::boolean)
     or exists (select 1 from jsonb_array_elements(r->'atendimentos') x where x->>'agendaId' = outra::text) then raise exception 'FALHOU pastor ve agenda de outro'; end if;
  ok := ok || 'so a propria agenda; ';
  r := app.v39_gab_agenda_list(c);
  if not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = outra::text and (x->>'pendentes')::int = 1) then raise exception 'FALHOU lista do Master: %', r; end if;
  ok := ok || 'Master lista; ';
  s := pg_temp.err(format('select app.v39_gab_agenda_delete(%L, %L, %L)', c, outra, 'teste'));
  if s = 'OK' or s not ilike '%HAS_APPOINTMENTS%' then raise exception 'FALHOU excluiu com pendente: %', s; end if;
  s := pg_temp.err(format('select app.v39_gab_agenda_delete(%L, %L, %L)', c, minha, ''));
  if s = 'OK' then raise exception 'FALHOU excluiu sem motivo'; end if;
  ok := ok || 'trava pendente e motivo; ';
  if au_v is not null then
    perform pg_temp.as_(au_v);
    s := pg_temp.err(format('select app.v39_gab_agenda_delete(%L, %L, %L)', c, outra, 'teste'));
    if s = 'OK' then raise exception 'FALHOU voluntario excluiu'; end if;
    s := pg_temp.err(format('select app.v39_gab_agenda_list(%L)', c));
    if s = 'OK' then raise exception 'FALHOU voluntario listou'; end if;
    ok := ok || 'voluntario negado; ';
  end if;
  perform pg_temp.as_(au_m);
  update app.pastoral_appointments set status = 'cancelled' where id = ap_o;
  perform app.v39_gab_agenda_delete(c, outra, 'teste');
  perform app.v39_gab_agenda_delete(c, minha, 'agenda de teste');
  r := app.v39_gab_agenda(c, current_date - 30, current_date + 30);
  if jsonb_array_length(r->'agendas') <> 0 or jsonb_array_length(r->'atendimentos') <> 0 then raise exception 'FALHOU excluida ainda aparece: %', r; end if;
  if (app.v39_gab_access(c)->>'minhaAgendaId') is not null then raise exception 'FALHOU access'; end if;
  if exists (select 1 from jsonb_array_elements(app.v39_gab_panel(c, 'mes')->'agenda') x where x->>'tipo' = 'atendimento') then raise exception 'FALHOU painel'; end if;
  perform app.v39_gab_pending(c);
  if exists (select 1 from jsonb_array_elements(app.v39_gab_agenda_list(c)) x where x->>'id' in (outra::text, minha::text)) then raise exception 'FALHOU lista apos excluir'; end if;
  s := pg_temp.err(format('select app.v39_gab_agenda_save(%L, %L::jsonb)', c, json_build_object('id', minha, 'titulo', 'xx', 'ativa', true)));
  if s = 'OK' then raise exception 'FALHOU reativou excluida'; end if;
  perform app.v39_gab_agenda_save(c, '{"titulo":"Nova agenda","horarios":[]}'::jsonb);
  if jsonb_array_length(app.v39_gab_agenda(c, current_date - 30, current_date + 30)->'agendas') <> 1 then raise exception 'FALHOU nova agenda'; end if;
  if (select count(*) from app.pastoral_agendas where id in (outra, minha) and excluded_at is not null) <> 2 then raise exception 'FALHOU registro apagado'; end if;
  ok := ok || 'excluir esconde sem apagar; nova agenda ok';
  raise exception 'TESTE GAB_6 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
