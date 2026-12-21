-- =====================================================================
-- AGENDA_ACOES_1 · TESTE COM ROLLBACK (aplica, testa e desfaz) — agenda da Igreja e dos GCs: cor, ações (tipo "Outro") com conclusão e lembretes no sino
-- Colunas novas: color, reminder_minutes, done_at, done_by_user_account_id (church_events e growth_group_meetings).
-- Novas RPCs: app.v39_agenda_extra_save e app.v39_agenda_concluir. Cron v39-agenda-lembretes (1 min) -> app.notifications.
-- Nada é apagado. Rodar ANTES o AGENDA_ACOES_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- =====================================================================
do $t$
declare
  v_ch uuid := 'dec0de00-0000-4000-8000-000000000001'; v_outra uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_m text; v_vol text; v_lid text; v_disc text; v_uid_m uuid; v_uid_l uuid; v_gc uuid; v_ev uuid; v_culto uuid; v_gm uuid; v_old uuid;
  v_r text; v_res text := ''; v_n int; v_antigos int; v_loc timestamp;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 110); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  select auth_user_id::text, id into v_m, v_uid_m from app.user_accounts where username = 'treino.master';
  select auth_user_id::text into v_vol from app.user_accounts where username = 'treino.voluntaria';
  select auth_user_id::text, id into v_lid, v_uid_l from app.user_accounts where username = 'treino.lider';
  select auth_user_id::text into v_disc from app.user_accounts where username = 'treino.discipulo1';
  select gm.growth_group_id into v_gc from app.growth_group_memberships gm join app.user_accounts u on u.person_id = gm.person_id
   where u.id = v_uid_l and gm.ended_at is null and gm.role_type = 'leader' limit 1;
  if v_m is null or v_vol is null or v_lid is null or v_disc is null or v_gc is null then raise exception 'TESTE AGENDA_ACOES_1: falta usuário/GC de treino'; end if;

  execute $corpo$
-- ===== AGENDA_ACOES_1 (corpo) =====
-- Colunas novas (nulas nos registros antigos: aparência e comportamento de antes)
alter table app.church_events
  add column if not exists color text,
  add column if not exists reminder_minutes integer[],
  add column if not exists done_at timestamptz,
  add column if not exists done_by_user_account_id uuid references app.user_accounts(id);
alter table app.growth_group_meetings
  add column if not exists color text,
  add column if not exists reminder_minutes integer[],
  add column if not exists done_at timestamptz,
  add column if not exists done_by_user_account_id uuid references app.user_accounts(id);

alter table app.church_events drop constraint if exists church_events_color_chk;
alter table app.church_events add constraint church_events_color_chk
  check (color is null or color in ('#3B82F6','#14B8A6','#F59E0B','#EF4444','#8B5CF6','#64748B'));  -- ds-exception: paleta gravada pela igreja
alter table app.church_events drop constraint if exists church_events_reminder_chk;
alter table app.church_events add constraint church_events_reminder_chk
  check (reminder_minutes is null or reminder_minutes <@ array[0,60,1440,10080]);
alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_color_chk;
alter table app.growth_group_meetings add constraint growth_group_meetings_color_chk
  check (color is null or color in ('#3B82F6','#14B8A6','#F59E0B','#EF4444','#8B5CF6','#64748B'));  -- ds-exception: paleta gravada pela igreja
alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_reminder_chk;
alter table app.growth_group_meetings add constraint growth_group_meetings_reminder_chk
  check (reminder_minutes is null or reminder_minutes <@ array[0,60,1440,10080]);

create index if not exists church_events_reminder_idx on app.church_events (starts_at) where reminder_minutes is not null;
create index if not exists gc_meetings_reminder_idx on app.growth_group_meetings (meeting_date) where reminder_minutes is not null;

-- Conclusão só em ação (tipo Outro da agenda da igreja, ou evento "Outro" do GC): mudou o tipo, perde a marca
create or replace function private.v39_agenda_acao_guard() returns trigger
 language plpgsql set search_path to 'pg_catalog' as $f$
begin
  if tg_table_name = 'church_events' then
    if new.done_at is not null and (new.event_type is distinct from 'Outro' or new.ministry_id is not null) then
      new.done_at := null; new.done_by_user_account_id := null;
    end if;
  elsif new.done_at is not null and (new.meeting_kind is distinct from 'evento' or new.event_type is distinct from 'Outro') then
    new.done_at := null; new.done_by_user_account_id := null;
  end if;
  return new;
end $f$;
drop trigger if exists trg_v39_acao_guard on app.church_events;
create trigger trg_v39_acao_guard before insert or update on app.church_events for each row execute function private.v39_agenda_acao_guard();
drop trigger if exists trg_v39_acao_guard on app.growth_group_meetings;
create trigger trg_v39_acao_guard before insert or update on app.growth_group_meetings for each row execute function private.v39_agenda_acao_guard();

-- Trava de 24h: marcar/desmarcar a conclusão (e só isso) continua permitido numa ação antiga
do $p$
declare fn text; anc text; d text;
begin
  foreach fn in array array['private.v39_trava_guard_evento()','private.v39_trava_guard_gc_meeting()'] loop
    d := pg_get_functiondef(fn::regprocedure);
    continue when position('AGENDA_ACOES_1' in d) > 0;
    anc := case when fn like '%evento%' then 'if now() > private.v39_trava_evento(old)' else 'if now() > private.v39_trava_gc(old)' end;
    if position(anc in d) = 0 then raise exception 'AGENDA_ACOES_1: âncora não encontrada em %', fn; end if;
    d := replace(d, anc,
      '/* AGENDA_ACOES_1: só a conclusão mudou */' || chr(10) ||
      '  if tg_op = ''UPDATE'' and new.done_at is distinct from old.done_at' || chr(10) ||
      '     and (to_jsonb(new) - array[''done_at'',''done_by_user_account_id'',''updated_at'',''updated_by_user_account_id''])' || chr(10) ||
      '       = (to_jsonb(old) - array[''done_at'',''done_by_user_account_id'',''updated_at'',''updated_by_user_account_id'']) then return new; end if;' || chr(10) ||
      '  ' || anc);
    execute d;
  end loop;
end $p$;

-- Quem pode editar o item da agenda (mesmas regras do salvar de hoje)
-- ===== Quem vê: nulo = todos (como hoje); lista = só quem criou, Pastor, Master, os escolhidos (e, no GC, a liderança) =====
alter table app.church_events add column if not exists view_person_ids uuid[];
alter table app.growth_group_meetings add column if not exists view_person_ids uuid[];
alter table app.church_events drop constraint if exists church_events_view_chk;
alter table app.church_events add constraint church_events_view_chk check (view_person_ids is null or ministry_id is null);
alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_view_chk;
alter table app.growth_group_meetings add constraint growth_group_meetings_view_chk check (view_person_ids is null or meeting_kind = 'evento');

create or replace function private.v39_agenda_ve(p_church_id uuid, p_gc uuid, p_source text, p_id uuid, p_ids uuid[], p_criador uuid) returns boolean
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select p_ids is null or coalesce((
    select u.id = p_criador
        or u.person_id = any(p_ids)
        or private.has_active_profile_in_church(p_church_id, array['master','pastor'])
        or (p_gc is not null and (private.has_active_gc_membership(p_gc, array['supervisor','leader']) or private.v39_supervises_gc(p_gc)
                                  or private.v39_gc_pode(p_gc, 'gcs.meetings.create')))
        or exists (select 1 from app.event_invitees i where i.source_type = p_source and i.source_id = p_id and i.person_id = u.person_id and i.status = 'active')
      from app.user_accounts u where u.id = app.current_user_account_id()), false)
$f$;
revoke all on function private.v39_agenda_ve(uuid, uuid, text, uuid, uuid[], uuid) from public, anon;
grant execute on function private.v39_agenda_ve(uuid, uuid, text, uuid, uuid[], uuid) to authenticated;

-- quem não vê também não altera (rotinas do banco, sem usuário, continuam)
create or replace function private.v39_agenda_escrita_guard() returns trigger
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_gc uuid; v_src text := 'church_event';
begin
  if old.view_person_ids is null or app.current_user_account_id() is null then return new; end if;
  if tg_table_name = 'growth_group_meetings' then v_gc := (to_jsonb(old)->>'growth_group_id')::uuid; v_src := 'growth_group_meeting'; end if;
  if not private.v39_agenda_ve(old.church_id, v_gc, v_src, old.id, old.view_person_ids, old.created_by_user_account_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste item da agenda');
  end if;
  return new;
end $f$;
revoke all on function private.v39_agenda_escrita_guard() from public, anon, authenticated;
drop trigger if exists trg_v39_agenda_escrita on app.church_events;
create trigger trg_v39_agenda_escrita before update on app.church_events for each row execute function private.v39_agenda_escrita_guard();
drop trigger if exists trg_v39_agenda_escrita on app.growth_group_meetings;
create trigger trg_v39_agenda_escrita before update on app.growth_group_meetings for each row execute function private.v39_agenda_escrita_guard();

-- leituras: tabela da Igreja (RLS), lista e tela do GC, mensagem de local ocupado e atendimento com IA
do $q$
declare v_q text; d text;
begin
  select qual into v_q from pg_policies where schemaname = 'app' and tablename = 'church_events' and policyname = 'church_events_select_by_church_access';
  if v_q is null then raise exception 'AGENDA_ACOES_1: policy de church_events não encontrada'; end if;
  if position('v39_agenda_ve' in v_q) = 0 then
    execute 'alter policy church_events_select_by_church_access on app.church_events using ((' || v_q || ') and (view_person_ids is null or private.v39_agenda_ve(church_id, null, ''church_event'', id, view_person_ids, created_by_user_account_id)))';
  end if;

  d := pg_get_functiondef('private.list_gc_meetings__d5raw(uuid,date,date)'::regprocedure);
  if position('v39_agenda_ve' in d) = 0 then
    if position('where m.growth_group_id=p_growth_group_id' in d) = 0 then raise exception 'AGENDA_ACOES_1: âncora da lista do GC'; end if;
    execute replace(d, 'where m.growth_group_id=p_growth_group_id', 'where m.growth_group_id=p_growth_group_id' || chr(10) ||
      '       and (m.view_person_ids is null or private.v39_agenda_ve(m.church_id, m.growth_group_id, ''growth_group_meeting'', m.id, m.view_person_ids, m.created_by_user_account_id))');
  end if;

  d := pg_get_functiondef('private.get_gc_meeting__d5raw(uuid)'::regprocedure);
  if position('v39_agenda_ve' in d) = 0 then
    if position('select * into v_m from app.growth_group_meetings where id=p_meeting_id;' in d) = 0 then raise exception 'AGENDA_ACOES_1: âncora da tela do GC'; end if;
    execute replace(d, 'select * into v_m from app.growth_group_meetings where id=p_meeting_id;', 'select * into v_m from app.growth_group_meetings where id=p_meeting_id;' || chr(10) ||
      '  if v_m.view_person_ids is not null and not private.v39_agenda_ve(v_m.church_id, v_m.growth_group_id, ''growth_group_meeting'', v_m.id, v_m.view_person_ids, v_m.created_by_user_account_id) then' || chr(10) ||
      '    perform app.raise_domain_error(''GC_MEETING_NOT_FOUND'',''Encontro nao encontrado'');' || chr(10) || '  end if;');
  end if;

  d := pg_get_functiondef('private.v39_cal_pode_ver(uuid,uuid)'::regprocedure);
  if position('v39_agenda_ve' in d) = 0 then
    if position('if e.ministry_id is null then return true; end if;' in d) = 0 then raise exception 'AGENDA_ACOES_1: âncora de v39_cal_pode_ver'; end if;
    execute replace(d, 'if e.ministry_id is null then return true; end if;',
      'if e.ministry_id is null then return private.v39_agenda_ve(e.church_id, null, ''church_event'', e.id, e.view_person_ids, e.created_by_user_account_id); end if;');
  end if;

  d := pg_get_functiondef('app.edge_atend_ai_context(uuid)'::regprocedure);
  if position('view_person_ids' in d) = 0 then
    if position('e.visibility <> ''leadership''' in d) = 0 then raise exception 'AGENDA_ACOES_1: âncora do atendimento'; end if;
    execute replace(d, 'e.visibility <> ''leadership''', 'e.view_person_ids is null and e.visibility <> ''leadership''');
  end if;
end $q$;

create or replace function private.v39_agenda_pode(p_church_id uuid, p_source text, p_id uuid, p_conclusao boolean) returns void
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_gc uuid; v_kind text; v_ok boolean;
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if p_source = 'church' then
    if not coalesce(private.v39_pode(p_church_id, 'worship.create'), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para administrar eventos');
    end if;
    perform 1 from app.church_events e where e.id = p_id and e.church_id = p_church_id and e.ministry_id is null;
    if not found then perform app.raise_domain_error('EVENT_NOT_FOUND', 'Evento nao encontrado'); end if;
  elsif p_source = 'gc' then
    select m.growth_group_id, m.meeting_kind into v_gc, v_kind from app.growth_group_meetings m where m.id = p_id and m.church_id = p_church_id;
    if v_gc is null or not (private.can_view_growth_group(v_gc) or private.v39_gc_pode(v_gc, 'gcs.view')) then
      perform app.raise_domain_error('GC_MEETING_NOT_FOUND', 'Item da agenda do GC nao encontrado');
    end if;
    v_ok := coalesce(private.has_active_profile_in_church(p_church_id, array['master','pastor']), false);
    if not v_ok then
      v_ok := case when p_conclusao or v_kind = 'evento'   -- evento do GC: só quem cria e edita eventos (como na tela)
        then coalesce(private.v39_gc_pode(v_gc, 'gcs.meetings.create'), false)
             or (v_kind = 'evento' and coalesce(private.v39_pode(p_church_id, 'worship.create'), false))
        else coalesce(private.v39_gc_pode_encontro(v_gc, p_id, '{}'::jsonb), false) end;
    end if;
    if not v_ok then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste GC'); end if;
  else
    perform app.raise_domain_error('AGENDA_SOURCE_INVALID', 'Agenda invalida');
  end if;
  if exists (select 1 from app.church_events e where p_source = 'church' and e.id = p_id and e.view_person_ids is not null
               and not private.v39_agenda_ve(e.church_id, null, 'church_event', e.id, e.view_person_ids, e.created_by_user_account_id))
     or exists (select 1 from app.growth_group_meetings m where p_source = 'gc' and m.id = p_id and m.view_person_ids is not null
               and not private.v39_agenda_ve(m.church_id, m.growth_group_id, 'growth_group_meeting', m.id, m.view_person_ids, m.created_by_user_account_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste item da agenda');
  end if;
end $f$;
revoke all on function private.v39_agenda_pode(uuid, text, uuid, boolean) from public, anon, authenticated;

-- Cor e lembretes (só as chaves enviadas mudam; sem mudança não grava)
create or replace function app.v39_agenda_extra_save(p_church_id uuid, p_source text, p_id uuid, p_payload jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_color text; v_rem integer[]; v_c0 text; v_r0 integer[]; v_ver uuid[]; v_v0 uuid[]; v_ig uuid;
begin
  perform private.v39_agenda_pode(p_church_id, p_source, p_id, false);
  if p_source = 'church' then
    select color, reminder_minutes into v_c0, v_r0 from app.church_events where id = p_id for update;
  else
    select color, reminder_minutes into v_c0, v_r0 from app.growth_group_meetings where id = p_id for update;
  end if;
  v_color := case when p_payload ? 'color' then nullif(upper(btrim(coalesce(p_payload->>'color', ''))), '') else v_c0 end;
  if v_color is not null and v_color not in ('#3B82F6','#14B8A6','#F59E0B','#EF4444','#8B5CF6','#64748B') then   -- ds-exception: paleta gravada
    perform app.raise_domain_error('AGENDA_COLOR_INVALID', 'Cor fora da paleta');
  end if;
  v_rem := v_r0;
  if p_payload ? 'reminders' then
    if jsonb_typeof(p_payload->'reminders') <> 'array'
       or exists (select 1 from jsonb_array_elements_text(p_payload->'reminders') x where x not in ('0','60','1440','10080')) then
      perform app.raise_domain_error('AGENDA_REMINDER_INVALID', 'Lembrete invalido');
    end if;
    select array_agg(distinct x::int order by x::int) into v_rem from jsonb_array_elements_text(p_payload->'reminders') x;
  end if;
  if p_source = 'church' then select view_person_ids, church_id into v_v0, v_ig from app.church_events where id = p_id;
  else select view_person_ids, church_id into v_v0, v_ig from app.growth_group_meetings where id = p_id; end if;
  v_ver := v_v0;
  if p_payload ? 'viewers' then
    if jsonb_typeof(p_payload->'viewers') = 'null' then v_ver := null;
    elsif jsonb_typeof(p_payload->'viewers') <> 'array' or jsonb_array_length(p_payload->'viewers') > 500 then
      perform app.raise_domain_error('AGENDA_VIEWER_INVALID', 'Lista de pessoas invalida');
    else
      select coalesce(array_agg(distinct x::uuid order by x::uuid), '{}') into v_ver from jsonb_array_elements_text(p_payload->'viewers') x;
      if exists (select 1 from unnest(v_ver) v where not exists (select 1 from app.church_people cp where cp.church_id = v_ig and cp.person_id = v and cp.ended_at is null)) then
        perform app.raise_domain_error('AGENDA_VIEWER_INVALID', 'Pessoa escolhida nao e desta igreja');
      end if;
    end if;
    if v_ver is not null and p_source = 'gc' and not exists (select 1 from app.growth_group_meetings m where m.id = p_id and m.meeting_kind = 'evento') then
      perform app.raise_domain_error('AGENDA_VIEWERS_EVENT_ONLY', 'Encontro do GC e visivel para o GC todo');
    end if;
  end if;
  if v_ver is distinct from v_v0 then
    if p_source = 'church' then update app.church_events set view_person_ids = v_ver, updated_by_user_account_id = app.current_user_account_id() where id = p_id;
    else update app.growth_group_meetings set view_person_ids = v_ver, updated_by_user_account_id = app.current_user_account_id() where id = p_id; end if;
  end if;
  if v_color is distinct from v_c0 or v_rem is distinct from v_r0 then
    if p_source = 'church' then
      update app.church_events set color = v_color, reminder_minutes = v_rem, updated_by_user_account_id = app.current_user_account_id() where id = p_id;
    else
      update app.growth_group_meetings set color = v_color, reminder_minutes = v_rem, updated_by_user_account_id = app.current_user_account_id() where id = p_id;
    end if;
  end if;
  return jsonb_build_object('id', p_id, 'color', v_color, 'reminders', coalesce(to_jsonb(v_rem), '[]'::jsonb), 'viewers', to_jsonb(v_ver));
end $f$;
revoke all on function app.v39_agenda_extra_save(uuid, text, uuid, jsonb) from public, anon;
grant execute on function app.v39_agenda_extra_save(uuid, text, uuid, jsonb) to authenticated;

-- Concluir / reabrir ação
create or replace function app.v39_agenda_concluir(p_church_id uuid, p_source text, p_id uuid, p_done boolean) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_acao boolean; v_st text; v_done timestamptz;
begin
  perform private.v39_agenda_pode(p_church_id, p_source, p_id, true);
  if p_source = 'church' then
    select event_type = 'Outro', status, done_at into v_acao, v_st, v_done from app.church_events where id = p_id for update;
  else
    select meeting_kind = 'evento' and event_type = 'Outro', status, done_at into v_acao, v_st, v_done from app.growth_group_meetings where id = p_id for update;
  end if;
  if not coalesce(v_acao, false) then perform app.raise_domain_error('AGENDA_NOT_ACTION', 'Conclusao vale so para acoes (tipo Outro)'); end if;
  if v_st = 'cancelled' then perform app.raise_domain_error('AGENDA_CANCELLED', 'Item cancelado'); end if;
  if coalesce(p_done, false) <> (v_done is not null) then
    v_done := case when p_done then now() end;
    if p_source = 'church' then
      update app.church_events set done_at = v_done, done_by_user_account_id = case when p_done then app.current_user_account_id() end,
             updated_by_user_account_id = app.current_user_account_id() where id = p_id;
    else
      update app.growth_group_meetings set done_at = v_done, done_by_user_account_id = case when p_done then app.current_user_account_id() end,
             updated_by_user_account_id = app.current_user_account_id() where id = p_id;
    end if;
  end if;
  return jsonb_build_object('id', p_id, 'done_at', v_done);
end $f$;
revoke all on function app.v39_agenda_concluir(uuid, text, uuid, boolean) from public, anon;
grant execute on function app.v39_agenda_concluir(uuid, text, uuid, boolean) to authenticated;

-- Excluiu, concluiu, remarcou ou tirou o lembrete: o aviso ainda não lido sai do sino
create or replace function private.v39_agenda_lembrete_cancelar() returns trigger
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_tudo boolean;
begin
  v_tudo := (new.status = 'cancelled' and old.status <> 'cancelled') or (new.done_at is not null and old.done_at is null);
  if tg_table_name = 'church_events' then
    v_tudo := v_tudo or new.starts_at is distinct from old.starts_at;
  else
    v_tudo := v_tudo or new.meeting_date is distinct from old.meeting_date or new.starts_at is distinct from old.starts_at;
  end if;
  if v_tudo or new.reminder_minutes is distinct from old.reminder_minutes then
    update app.notifications n set status = 'cancelled', cancelled_at = now()
     where n.source_id = new.id and n.notification_type = 'agenda_lembrete' and n.status = 'unread'
       and (v_tudo or not coalesce((n.metadata->>'m')::int = any (new.reminder_minutes), false));
  end if;
  return null;
end $f$;
revoke all on function private.v39_agenda_lembrete_cancelar() from public, anon, authenticated;
drop trigger if exists trg_v39_agenda_lembrete on app.church_events;
create trigger trg_v39_agenda_lembrete after update on app.church_events for each row execute function private.v39_agenda_lembrete_cancelar();
drop trigger if exists trg_v39_agenda_lembrete on app.growth_group_meetings;
create trigger trg_v39_agenda_lembrete after update on app.growth_group_meetings for each row execute function private.v39_agenda_lembrete_cancelar();

-- Lembretes no sino (app.notifications). Sem agendamento gravado: calcula do estado atual, então remarcar/excluir/concluir já vale.
-- Sem horário (dia inteiro) conta como 09:00. Janela de 1h de tolerância: lembrete cujo momento já passou há mais tempo não é enviado.
create or replace function private.v39_agenda_lembretes() returns integer
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_n integer := 0;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('v39_agenda_lembretes', 0)) then return 0; end if;
  with itens as (
    select 'church_event'::text src, e.id, e.church_id, null::uuid gc_id, e.name titulo, e.location_text local, e.reminder_minutes rem,
           e.created_by_user_account_id criador, e.responsible_person_id pessoa,
           private.v39_cal_tz(e.church_id) tz, e.view_person_ids vp,
           case when (e.starts_at at time zone private.v39_cal_tz(e.church_id))::time = time '00:00'
                then e.starts_at + interval '9 hours' else e.starts_at end base
      from app.church_events e
     where e.reminder_minutes is not null and e.ministry_id is null and e.done_at is null and e.status not in ('cancelled', 'completed')
       and e.starts_at > now() - interval '2 days' and e.starts_at < now() + interval '9 days'
    union all
    select 'growth_group_meeting', m.id, m.church_id, m.growth_group_id,
           coalesce(nullif(m.title, ''), nullif(m.theme, ''), 'Encontro do GC'), m.location_text, m.reminder_minutes,
           m.created_by_user_account_id, m.host_person_id, private.v39_cal_tz(m.church_id), m.view_person_ids,
           (m.meeting_date + coalesce(m.starts_at, time '09:00')) at time zone private.v39_cal_tz(m.church_id)
      from app.growth_group_meetings m
     where m.reminder_minutes is not null and m.done_at is null and m.status not in ('cancelled', 'completed')
       and m.meeting_date between current_date - 2 and current_date + 9
  ), devidos as (
    select i.*, r.m from itens i cross join lateral unnest(i.rem) r(m)
     where i.base - make_interval(mins => r.m) <= now() and i.base - make_interval(mins => r.m) > now() - interval '1 hour'
  ), destino as (
    select d.*, d.criador u from devidos d
    union
    select d.*, ua.id from devidos d join app.user_accounts ua on ua.person_id = any(d.vp)
    union
    select d.*, ua.id from devidos d join app.user_accounts ua on ua.person_id = d.pessoa
    union
    select d.*, ua.id from devidos d
      join app.event_invitees i on i.source_type = 'church_event' and i.source_id = d.id and i.status = 'active'
      join app.user_accounts ua on ua.person_id = i.person_id
     where d.src = 'church_event' and not exists (select 1 from app.event_rsvps r
           where r.source_type = 'church_event' and r.source_id = d.id and r.person_id = i.person_id and r.answer = 'no')
    union
    select d.*, ua.id from devidos d
      join app.growth_group_memberships gm on gm.growth_group_id = d.gc_id and gm.ended_at is null and gm.role_type <> 'participant'
      join app.user_accounts ua on ua.person_id = gm.person_id
  ), ins as (
    insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
    select d.church_id, d.u, 'agenda_lembrete', left('Lembrete: ' || d.titulo, 200),
           left(case d.m when 0 then 'É agora' when 60 then 'Falta 1 hora' when 1440 then 'Falta 1 dia' else 'Falta 1 semana' end
                || ' · ' || to_char(d.base at time zone d.tz, 'DD/MM "às" HH24:MI') || coalesce(' · ' || nullif(d.local, ''), ''), 1000),
           d.src, d.id, case when d.m <= 60 then 'high' else 'normal' end, 'unread',
           jsonb_build_object('m', d.m, 'inicio', extract(epoch from d.base)::bigint, 'gc_id', d.gc_id)
      from destino d
      join app.user_accounts ua on ua.id = d.u and ua.status = 'active'
      join app.church_user_access cua on cua.user_account_id = d.u and cua.church_id = d.church_id and cua.status = 'active'
     where (d.vp is null or d.u = d.criador or ua.person_id = any(d.vp)
            or exists (select 1 from app.event_invitees i where i.source_type = d.src and i.source_id = d.id and i.person_id = ua.person_id and i.status = 'active'))
       and not exists (select 1 from app.notifications n where n.source_id = d.id and n.user_account_id = d.u
             and n.notification_type = 'agenda_lembrete' and n.metadata->>'m' = d.m::text
             and n.metadata->>'inicio' = (extract(epoch from d.base)::bigint)::text)
    returning 1
  )
  select count(*) into v_n from ins;
  return v_n;
end $f$;
revoke all on function private.v39_agenda_lembretes() from public, anon, authenticated;

select cron.schedule('v39-agenda-lembretes', '* * * * *', 'select private.v39_agenda_lembretes()');

  $corpo$;

  select (select count(*) from app.church_events where color is not null or reminder_minutes is not null or done_at is not null)
       + (select count(*) from app.growth_group_meetings where color is not null or reminder_minutes is not null or done_at is not null) into v_antigos;
  v_res := v_res || ' | T0 antigos intactos(0)=' || v_antigos;

  -- Igreja: ação "Outro" daqui a 1h e um culto
  v_r := pg_temp.g_como(v_m, format('select (app.v39_save_church_event(%L, null, %L::jsonb)).id::text', v_ch,
           json_build_object('name', 'TESTE acao', 'event_type', 'Outro', 'starts_at', now() + interval '59 minutes', 'notes', 'descricao')::text));
  if v_r like 'X:%' then raise exception 'TESTE AGENDA_ACOES_1: criar ação %', v_r; end if; v_ev := v_r::uuid;
  v_culto := pg_temp.g_como(v_m, format('select (app.v39_save_church_event(%L, null, %L::jsonb)).id::text', v_ch,
           json_build_object('name', 'TESTE culto', 'event_type', 'Culto', 'starts_at', now() + interval '3 days')::text))::uuid;
  v_r := pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_ev, '{"color":"#14b8a6","reminders":[60,0]}'));
  v_res := v_res || ' | T1 cor+lembrete=' || v_r;
  v_res := v_res || ' | T2 voluntaria=' || pg_temp.g_como(v_vol, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_ev, '{"color":""}'))
       || ' / ' || pg_temp.g_como(v_vol, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'church', v_ev));
  v_res := v_res || ' | T3 cor ruim=' || pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_ev, '{"color":"#000000"}'))
       || ' / lembrete ruim=' || pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_ev, '{"reminders":[15]}'));
  v_res := v_res || ' | T4 outra igreja=' || pg_temp.g_como(v_m, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_outra, 'church', v_ev));
  v_res := v_res || ' | T5 culto concluir=' || pg_temp.g_como(v_m, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'church', v_culto));

  v_n := private.v39_agenda_lembretes();
  v_res := v_res || ' | T6 enviados(>=1)=' || v_n || ' repetiu(0)=' || private.v39_agenda_lembretes();
  select count(*) into v_n from app.notifications where source_id = v_ev and user_account_id = v_uid_m and status = 'unread';
  v_res := v_res || ' criador(1)=' || v_n;
  -- remarcar: o aviso antigo sai e sai um novo para o horário novo
  update app.church_events set starts_at = now() + interval '50 minutes' where id = v_ev;
  v_n := private.v39_agenda_lembretes();
  v_res := v_res || ' | T7 remarcado novo(>=1)=' || v_n || ' cancelados(>=1)=' || (select count(*) from app.notifications where source_id = v_ev and status = 'cancelled');
  v_r := pg_temp.g_como(v_m, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'church', v_ev));
  v_res := v_res || ' | T8 concluir=' || v_r || ' naoLidos(0)=' || (select count(*) from app.notifications where source_id = v_ev and status = 'unread')
       || ' cron(0)=' || private.v39_agenda_lembretes() || ' status=' || (select status from app.church_events where id = v_ev);
  v_res := v_res || ' | T9 reabrir=' || pg_temp.g_como(v_m, format('select app.v39_agenda_concluir(%L, %L, %L, false)::text', v_ch, 'church', v_ev));
  update app.church_events set starts_at = now() + interval '40 minutes' where id = v_ev;
  v_res := v_res || ' reavaliado(>=1)=' || private.v39_agenda_lembretes();
  update app.church_events set status = 'cancelled', cancelled_at = now(), cancellation_reason = 'teste' where id = v_ev;
  v_res := v_res || ' | T10 excluido naoLidos(0)=' || (select count(*) from app.notifications where source_id = v_ev and status = 'unread') || ' cron(0)=' || private.v39_agenda_lembretes();

  -- ação antiga e travada: concluir pode, mudar a cor não
  insert into app.church_events (church_id, name, event_type, starts_at, status, created_at, created_by_user_account_id)
  values (v_ch, 'TESTE antiga', 'Outro', now() - interval '10 days', 'planned', now() - interval '10 days', v_uid_m) returning id into v_old;
  v_res := v_res || ' | T11 travada cor=' || pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_old, '{"color":"#EF4444"}'))
       || ' concluir=' || pg_temp.g_como(v_m, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'church', v_old));

  -- GC: líder cria ação "Outro"
  v_loc := (now() at time zone 'America/Sao_Paulo') + interval '59 minutes';
  v_r := pg_temp.g_como(v_lid, format('select (app.v39_save_gc_meeting(%L, null, %L::jsonb))->>''id''', v_gc,
           json_build_object('meeting_date', v_loc::date, 'starts_at', to_char(v_loc, 'HH24:MI'), 'meeting_kind', 'evento', 'title', 'TESTE acao GC', 'event_type', 'Outro', 'notes', 'desc')::text));
  if v_r like 'X:%' then raise exception 'TESTE AGENDA_ACOES_1: criar ação GC % (%)', v_r, v_res; end if; v_gm := v_r::uuid;
  v_res := v_res || ' | T12 lider=' || pg_temp.g_como(v_lid, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'gc', v_gm, '{"color":"#8B5CF6","reminders":[60]}'));
  v_res := v_res || ' | T13 discipulo=' || pg_temp.g_como(v_disc, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'gc', v_gm, '{"color":""}'))
       || ' / ' || pg_temp.g_como(v_disc, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'gc', v_gm))
       || ' / voluntaria=' || pg_temp.g_como(v_vol, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'gc', v_gm));
  v_res := v_res || ' | T13b color do evento apos discipulo(#8B5CF6)=' || coalesce((select color from app.growth_group_meetings where id = v_gm), 'null');
  v_n := private.v39_agenda_lembretes();
  v_res := v_res || ' | T14 lembrete GC=' || v_n || ' lider(1)=' || (select count(*) from app.notifications where source_id = v_gm and user_account_id = v_uid_l);
  v_res := v_res || ' | T15 concluir=' || pg_temp.g_como(v_lid, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'gc', v_gm));
  v_res := v_res || ' leitura=' || pg_temp.g_como(v_lid, format('select concat_ws('','', app.get_gc_meeting(%L)->''meeting''->>''color'', (app.get_gc_meeting(%L)->''meeting''->>''done_at'' is not null)::text)', v_gm, v_gm));
  update app.growth_group_meetings set event_type = 'Evangelismo' where id = v_gm;
  v_res := v_res || ' | T16 virou Evangelismo done(null)=' || coalesce((select done_at::text from app.growth_group_meetings where id = v_gm), 'null');
  v_res := v_res || ' | T17 anon=' || has_function_privilege('anon', 'app.v39_agenda_concluir(uuid,text,uuid,boolean)', 'execute')::text
       || ' cron auth=' || has_function_privilege('authenticated', 'private.v39_agenda_lembretes()', 'execute')::text;

  -- Quem vê
  declare v_pd uuid; v_uid_d uuid; v_pfora uuid; v_priv uuid; v_gp uuid; v_q text;
  begin
    select person_id, id into v_pd, v_uid_d from app.user_accounts where username = 'treino.discipulo1';
    select cp.person_id into v_pfora from app.church_people cp where cp.church_id = v_outra and cp.ended_at is null
       and not exists (select 1 from app.church_people c2 where c2.church_id = v_ch and c2.person_id = cp.person_id) limit 1;
    v_priv := pg_temp.g_como(v_m, format('select (app.v39_save_church_event(%L, null, %L::jsonb)).id::text', v_ch,
              json_build_object('name', 'TESTE reservado', 'event_type', 'Outro', 'starts_at', now() + interval '55 minutes')::text))::uuid;
    v_q := format('select count(*)::text from app.church_events where id = %L', v_priv);
    v_res := v_res || ' | T18 aberto voluntaria(1)=' || pg_temp.g_como(v_vol, v_q);
    v_res := v_res || ' | T19 pessoa de outra igreja=' || pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_priv, json_build_object('viewers', json_build_array(v_pfora))::text));
    v_res := v_res || ' | T20 restringe=' || left(pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)->>%L', v_ch, 'church', v_priv,
              json_build_object('viewers', json_build_array(v_pd), 'reminders', json_build_array(60))::text, 'viewers')), 60);
    v_res := v_res || ' | T21 le: voluntaria(0)=' || pg_temp.g_como(v_vol, v_q) || ' discipulo(1)=' || pg_temp.g_como(v_disc, v_q) || ' master(1)=' || pg_temp.g_como(v_m, v_q) || ' lider(0)=' || pg_temp.g_como(v_lid, v_q);
    v_n := private.v39_agenda_lembretes();
    v_res := v_res || ' | T22 lembrete(2)=' || (select count(*) from app.notifications where source_id = v_priv)
             || ' discipulo(1)=' || (select count(*) from app.notifications where source_id = v_priv and user_account_id = v_uid_d);
    v_res := v_res || ' | T23 discipulo concluir=' || pg_temp.g_como(v_disc, format('select app.v39_agenda_concluir(%L, %L, %L, true)::text', v_ch, 'church', v_priv));
    v_res := v_res || ' | T24 volta a todos voluntaria(1)=' || left(pg_temp.g_como(v_m, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'church', v_priv, '{"viewers":null}')), 2) || pg_temp.g_como(v_vol, v_q);

    v_gp := pg_temp.g_como(v_lid, format('select (app.v39_save_gc_meeting(%L, null, %L::jsonb))->>''id''', v_gc,
            json_build_object('meeting_date', (v_loc::date + 3), 'starts_at', to_char(v_loc, 'HH24:MI'), 'meeting_kind', 'evento', 'title', 'TESTE reservado GC', 'event_type', 'Outro')::text))::uuid;
    v_q := format('select app.get_gc_meeting(%L)->''meeting''->>''title''', v_gp);
    perform pg_temp.g_como(v_lid, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'gc', v_gp, '{"viewers":[]}'));
    v_res := v_res || ' | T25 GC so lideranca: discipulo=' || pg_temp.g_como(v_disc, v_q) || ' lider=' || pg_temp.g_como(v_lid, v_q)
             || ' lista discipulo(0)=' || pg_temp.g_como(v_disc, format('select count(*)::text from jsonb_array_elements(app.list_gc_meetings(%L)->''items'') x where x->>''id'' = %L', v_gc, v_gp));
    perform pg_temp.g_como(v_lid, format('select app.v39_agenda_extra_save(%L, %L, %L, %L::jsonb)::text', v_ch, 'gc', v_gp, json_build_object('viewers', json_build_array(v_pd))::text));
    v_res := v_res || ' | T26 escolhido: discipulo=' || pg_temp.g_como(v_disc, v_q);
    v_res := v_res || ' | T27 encontro com Quem ve=' || pg_temp.g_como(v_lid, format('select app.v39_agenda_extra_save(%L, %L, (select id from app.growth_group_meetings where growth_group_id = %L and meeting_kind = ''encontro'' order by meeting_date desc limit 1), %L::jsonb)::text', v_ch, 'gc', v_gc, '{"viewers":[]}'));
  exception when others then v_res := v_res || ' | ERRO Quem ve: ' || sqlerrm;
  end;
  raise exception 'TESTE AGENDA_ACOES_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
