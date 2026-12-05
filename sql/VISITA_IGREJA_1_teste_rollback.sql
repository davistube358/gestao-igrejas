-- =====================================================================
-- VISITA_IGREJA_1 · TESTE COM ROLLBACK
-- GERADO a partir dos _aplicar e _reverter do VISITA_JANELA_1 e do VISITA_IGREJA_1 (corpos idênticos).
-- Não editar à mão: rodar sql/gerar_visita_igreja1.py.
-- ULTIMA EXECUCAO (05/12/2026, Supabase): CONCLUIDO G1-G10 + G8b (G4: 1 líder avisado); depois, nada ficou no banco.
-- Usa a Igreja Demonstração 2Gather (discípulo, supervisor e master reais da demo). NAO GRAVA NADA: o raise final desfaz tudo.
-- Aplica o VISITA_JANELA_1 e depois o VISITA_IGREJA_1 (a ordem de produção).
-- Casos:
--   G1  discípulo, sem culto liberado: registrar visita de pessoa já cadastrada é recusado (VISITOR_REGISTRATION_CLOSED)
--   G2  culto liberado agora: visitante antigo (entrou há 10 dias, sem presença em culto) passa a 2 visitas; sem GC, ninguém avisado
--   G3  de novo no mesmo culto: jaHoje, continua 2
--   G4  pessoa num GC: o líder do GC recebe a notificação visita_igreja (se a demo tiver GC com líder com conta)
--   G5  a lista de pessoas (v39_person_legacy) traz visitasIgreja 2 e as 2 datas
--   G6  cadastro NOVO de visitante no culto: presença de visitante no culto (church_event_participants) e visitasIgreja 1
--   G7  pessoa de fora da igreja: PERSON_NOT_FOUND
--   G8  supervisor, sem culto aberto, com o culto de ontem: registra com a data de ontem (fora da trava)
--   G8b supervisor sem culto de hoje e sem informar culto: EVENT_NOT_FOUND (não há onde registrar)
--   G9  o navegador não chama mais a app.v39_record_church_visit (sem trava)
--   G10 REVERTER do VISITA_IGREJA_1: corpos voltam ao md5 de depois do VISITA_JANELA_1, funções somem, permissão antiga volta;
--       REVERTER do VISITA_JANELA_1: v39_save_person volta ao md5 original
-- =====================================================================
do $t$
declare
  v_ch     uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_disc   uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';   -- auth do discípulo da demo
  v_sup    uuid := '93d0a138-871e-46d2-ba10-aca286851114';   -- auth do supervisor da demo
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do master
  v_md5_p text; v_md5_l text; v_md5_p_vj1 text; v_ev uuid; v_ev2 uuid; v_x uuid; v_g uuid; v_gc uuid;
  r jsonb; j jsonb; v_res text := ''; v_err text; v_txt text;
begin
  select md5(prosrc) into v_md5_p from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  select md5(prosrc) into v_md5_l from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure;

  -- ajudantes do teste
  execute $h$ create or replace function pg_temp.vj1_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.vig1_visita(p_ch uuid, p_pessoa uuid, p_ev uuid) returns text language plpgsql as $x$ begin
    set local role authenticated; perform app.v39_registrar_visita_igreja(p_ch, p_pessoa, p_ev); reset role; return null;
  exception when others then reset role; return sqlerrm; end $x$ $h$;

  -- APLICAR e REVERTER das duas etapas (corpos idênticos aos arquivos)
  execute $defJA$create or replace function pg_temp.vj1_aplicar() returns text language plpgsql as $vj1$
declare
  d text; n int; k int; v_out text := '';
  -- app.v39_save_person
  p_anc text[] := array[
    'if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then'];
  p_new text[] := array[
    $blk$/* VISITA_JANELA_1 inicio: visitante do culto só com culto/evento liberado e dentro da janela; master, pastor e supervisor fora da trava (regra da v38) */
  if not v_del
     and coalesce(p_person->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja'
     and not private.v39_visita_livre(p_church_id)
     and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then
    perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
      'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
  end if;
  /* VISITA_JANELA_1 fim */
  if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then$blk$];
  -- app.v39_save_church_event
  e_anc text[] := array[
    'v_released boolean := false;',
    $a$if p_payload ? 'starts_at' then$a$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id',
    'v_notes,v_actor,v_actor',
    'notes=v_notes,updated_by_user_account_id=v_actor'];
  e_new text[] := array[
    'v_released boolean := false; v_antes integer; v_depois integer; /* VISITA_JANELA_1 */',
    $b$/* VISITA_JANELA_1 inicio: minutos da janela de cadastro de visitantes (Abre/Fecha); vazio = padrão 60/120 */
  v_antes := nullif(btrim(coalesce(p_payload->>'visitor_reg_before_min', '')), '')::integer;
  v_depois := nullif(btrim(coalesce(p_payload->>'visitor_reg_after_min', '')), '')::integer;
  if (v_antes is not null and (v_antes < 0 or v_antes > 1440)) or (v_depois is not null and (v_depois < 0 or v_depois > 1440)) then
    raise exception 'EVENT_WINDOW_INVALID';
  end if;
  /* VISITA_JANELA_1 fim */
  if p_payload ? 'starts_at' then$b$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min',
    'v_notes,v_actor,v_actor,v_antes,v_depois',
    $c$notes=v_notes,updated_by_user_account_id=v_actor,visitor_reg_before_min=case when p_payload ? 'visitor_reg_before_min' then v_antes else visitor_reg_before_min end,visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end$c$];
begin
  -- 1) colunas da janela no culto/evento
  alter table app.church_events
    add column if not exists visitor_reg_before_min integer,
    add column if not exists visitor_reg_after_min integer;
  if not exists (select 1 from pg_constraint where conname = 'church_events_visitor_reg_min_chk' and conrelid = 'app.church_events'::regclass) then
    alter table app.church_events add constraint church_events_visitor_reg_min_chk
      check ((visitor_reg_before_min is null or visitor_reg_before_min between 0 and 1440)
         and (visitor_reg_after_min is null or visitor_reg_after_min between 0 and 1440));
  end if;
  comment on column app.church_events.visitor_reg_before_min is 'VISITA_JANELA_1: cadastro de visitantes abre N min antes do início (vazio = 60).';
  comment on column app.church_events.visitor_reg_after_min is 'VISITA_JANELA_1: cadastro de visitantes fecha N min após o término (vazio = 120).';

  -- 2) janela aberta agora?
  execute $f$
  create or replace function private.v39_visita_janela_aberta(p_church_id uuid, p_evento_id text default null)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    with ev as (
      select e.id::text as id,
             e.starts_at - make_interval(mins => coalesce(e.visitor_reg_before_min, 60)) as abre,
             coalesce(e.ends_at, e.starts_at + interval '120 minutes') + make_interval(mins => coalesce(e.visitor_reg_after_min, 120)) as fecha
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.status in ('open', 'completed')
      union all
      select w.id::text,
             coalesce(w.attendance_opens_at,
                      ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') - interval '60 minutes'),
             coalesce(w.attendance_closes_at,
                      case when w.ends_at is not null
                           then ((w.service_date + w.ends_at) at time zone 'America/Sao_Paulo')
                           else ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') + interval '120 minutes' end
                      + interval '120 minutes')
        from app.worship_services w
       where w.church_id = p_church_id and w.status in ('open', 'completed')
    )
    select exists (select 1 from ev where now() between ev.abre and ev.fecha)
        or (p_evento_id is not null
            and exists (select 1 from ev where ev.id = p_evento_id and now() between ev.abre and ev.fecha + interval '6 hours'));
  $q$ $f$;
  revoke all on function private.v39_visita_janela_aberta(uuid, text) from public, anon, authenticated;
  comment on function private.v39_visita_janela_aberta(uuid, text) is
    'VISITA_JANELA_1: há culto/evento liberado com a janela de cadastro de visitantes aberta agora (Abre/Fecha do evento, padrão 60/120; eventoId informado: até 6 h a mais para envio feito sem sinal).';

  -- 2b) quem fica fora da trava: regra ÚNICA, usada pela trava e consultada pelo app (app.v39_visita_livre)
  execute $f$
  create or replace function private.v39_visita_livre(p_church_id uuid)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$ select private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) $q$ $f$;
  revoke all on function private.v39_visita_livre(uuid) from public, anon, authenticated;
  comment on function private.v39_visita_livre(uuid) is
    'VISITA_JANELA_1: quem cadastra visitante do culto fora da janela (regra da v38: master, pastor e supervisor).';
  execute $f$
  create or replace function app.v39_visita_livre(p_church_id uuid)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$ select case when app.current_user_account_id() is null or app.current_church_user_access_id(p_church_id) is null then false
                     else private.v39_visita_livre(p_church_id) end $q$ $f$;
  revoke all on function app.v39_visita_livre(uuid) from public, anon;
  grant execute on function app.v39_visita_livre(uuid) to authenticated;
  comment on function app.v39_visita_livre(uuid) is
    'VISITA_JANELA_1: o app pergunta ao banco se o usuário logado fica fora da trava do cadastro de visitantes (mesma regra da trava).';

  -- 3) trava no app.v39_save_person
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) > 0 then
    v_out := v_out || 'v39_save_person ja tinha a trava; ';
  else
    for k in 1 .. array_length(p_anc, 1) loop
      n := (length(d) - length(replace(d, p_anc[k], ''))) / length(p_anc[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 ABORTADO: ponto % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_anc[k], p_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_person com trava; ';
  end if;

  -- 4) Abre/Fecha gravados pelo app.v39_save_church_event
  d := pg_get_functiondef('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) > 0 then
    v_out := v_out || 'v39_save_church_event ja gravava a janela';
  else
    for k in 1 .. array_length(e_anc, 1) loop
      n := (length(d) - length(replace(d, e_anc[k], ''))) / length(e_anc[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 ABORTADO: ponto % do v39_save_church_event encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, e_anc[k], e_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_church_event grava a janela';
  end if;
  return v_out;
end $vj1$;$defJA$;
  execute $defJR$create or replace function pg_temp.vj1_reverter() returns text language plpgsql as $vj1r$
declare
  d text; n int; k int; v_out text := '';
  p_anc text[] := array[
    'if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then'];
  p_new text[] := array[
    $blk$/* VISITA_JANELA_1 inicio: visitante do culto só com culto/evento liberado e dentro da janela; master, pastor e supervisor fora da trava (regra da v38) */
  if not v_del
     and coalesce(p_person->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja'
     and not private.v39_visita_livre(p_church_id)
     and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then
    perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
      'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
  end if;
  /* VISITA_JANELA_1 fim */
  if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then$blk$];
  e_anc text[] := array[
    'v_released boolean := false;',
    $a$if p_payload ? 'starts_at' then$a$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id',
    'v_notes,v_actor,v_actor',
    'notes=v_notes,updated_by_user_account_id=v_actor'];
  e_new text[] := array[
    'v_released boolean := false; v_antes integer; v_depois integer; /* VISITA_JANELA_1 */',
    $b$/* VISITA_JANELA_1 inicio: minutos da janela de cadastro de visitantes (Abre/Fecha); vazio = padrão 60/120 */
  v_antes := nullif(btrim(coalesce(p_payload->>'visitor_reg_before_min', '')), '')::integer;
  v_depois := nullif(btrim(coalesce(p_payload->>'visitor_reg_after_min', '')), '')::integer;
  if (v_antes is not null and (v_antes < 0 or v_antes > 1440)) or (v_depois is not null and (v_depois < 0 or v_depois > 1440)) then
    raise exception 'EVENT_WINDOW_INVALID';
  end if;
  /* VISITA_JANELA_1 fim */
  if p_payload ? 'starts_at' then$b$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min',
    'v_notes,v_actor,v_actor,v_antes,v_depois',
    $c$notes=v_notes,updated_by_user_account_id=v_actor,visitor_reg_before_min=case when p_payload ? 'visitor_reg_before_min' then v_antes else visitor_reg_before_min end,visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end$c$];
begin
  d := pg_get_functiondef('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) = 0 then
    v_out := v_out || 'v39_save_church_event ja estava sem a janela; ';
  else
    for k in reverse array_length(e_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, e_new[k], ''))) / length(e_new[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: trecho % do v39_save_church_event encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, e_new[k], e_anc[k]);
    end loop;
    if position('VISITA_JANELA_1' in d) > 0 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: sobrou trecho no v39_save_church_event. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_church_event revertido; ';
  end if;

  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) = 0 then
    v_out := v_out || 'v39_save_person ja estava sem a trava';
  else
    for k in reverse array_length(p_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, p_new[k], ''))) / length(p_new[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: trecho % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_new[k], p_anc[k]);
    end loop;
    if position('VISITA_JANELA_1' in d) > 0 then raise exception 'VISITA_JANELA_1 REVERTER ABORTADO: sobrou trecho no v39_save_person. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_person revertido';
  end if;

  drop function if exists private.v39_visita_janela_aberta(uuid, text);
  drop function if exists app.v39_visita_livre(uuid);
  drop function if exists private.v39_visita_livre(uuid);
  return v_out;
end $vj1r$;$defJR$;
  execute $defIA$create or replace function pg_temp.vig1_aplicar() returns text language plpgsql as $vig1$
declare
  d text; n int; k int; v_out text := '';
  -- app.v39_save_person: presença do visitante novo no culto
  p_anc text[] := array['v_novo := true;'];
  p_new text[] := array[$p$v_novo := true;
    /* VISITA_IGREJA_1 inicio: a 1ª visita fica como presença do visitante no culto (conta as visitas) */
    if lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja' then
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      select e.id, v_id, 'visitante', 'confirmed', 'present', now(), 'cadastro_visitante', v_actor, v_actor
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.id::text = btrim(coalesce(p_person->>'eventoId', ''))
      on conflict (event_id, person_id) do nothing;
    end if;
    /* VISITA_IGREJA_1 fim */$p$];
  -- app.v39_person_legacy: campos das visitas
  l_anc text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id);'];
  l_new text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id); if v is not null then v := v || private.v39_visitas_igreja_json(p_church_id, p_person_id); end if;   /* VISITA_IGREJA_1 */'];
begin
  if to_regprocedure('private.v39_visita_janela_aberta(uuid,text)') is null or to_regprocedure('private.v39_visita_livre(uuid)') is null then
    raise exception 'VISITA_IGREJA_1 ABORTADO: aplique antes o VISITA_JANELA_1. Nada foi alterado.';
  end if;

  -- 1) contagem das visitas ao culto
  execute $f$
  create or replace function private.v39_visitas_igreja_json(p_church_id uuid, p_person_id uuid)
  returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    with v as (
      select distinct on ((e.starts_at at time zone 'America/Sao_Paulo')::date)
             (e.starts_at at time zone 'America/Sao_Paulo')::date as d, e.id::text as ev
        from app.church_event_participants p
        join app.church_events e on e.id = p.event_id and e.church_id = p_church_id and e.ministry_id is null
       where p.person_id = p_person_id and p.participation_role = 'visitante' and p.attendance_status = 'present'
         and p.registration_status <> 'cancelled'
       order by (e.starts_at at time zone 'America/Sao_Paulo')::date, e.starts_at
    ), cp as (
      select c.status, c.started_at from app.church_people c
       where c.church_id = p_church_id and c.person_id = p_person_id
       order by (c.ended_at is null) desc, c.started_at desc nulls last limit 1
    ), datas as (
      select v.d, v.ev from v
      union all
      select cp.started_at, null from cp
       where cp.status = 'visiting' and cp.started_at is not null
         and not exists (select 1 from v where v.d = cp.started_at)
    )
    select jsonb_build_object(
             'visitasIgreja', count(*),
             'visitaIgrejaEm', coalesce(min(datas.d)::text, ''),
             'visitasIgrejaDatas', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('d', datas.d, 'ev', datas.ev)) order by datas.d), '[]'::jsonb))
      from datas;
  $q$ $f$;
  revoke all on function private.v39_visitas_igreja_json(uuid, uuid) from public, anon, authenticated;
  comment on function private.v39_visitas_igreja_json(uuid, uuid) is
    'VISITA_IGREJA_1: visitas ao culto da pessoa (dias com presença de visitante no culto; quem está visitando conta a entrada na igreja).';

  -- 2) registrar a visita de quem já está cadastrado
  execute $f$
  create or replace function app.v39_registrar_visita_igreja(p_church_id uuid, p_person_id uuid, p_event_id uuid default null)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare
    v_me uuid := app.current_user_account_id();
    v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
    v_dia date; v_ev uuid; v_gc uuid; v_gcnome text; v_nome text; v_ja boolean; v_n int := 0; v_vis jsonb; l record;
  begin
    if v_me is null or app.current_church_user_access_id(p_church_id) is null then
      perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
    end if;
    if not (private.v39_pode(p_church_id, 'worship.attendance.manage') or private.v39_visita_livre(p_church_id)) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para registrar visita ao culto');
    end if;
    if not exists (select 1 from app.church_people where church_id = p_church_id and person_id = p_person_id) then
      perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada nesta igreja');
    end if;
    select coalesce(nullif(btrim(p.preferred_name), ''), p.full_name) into v_nome
      from app.people p where p.id = p_person_id and p.anonymized_at is null and p.status <> 'merged';
    if not found then perform app.raise_domain_error('PERSON_ANONYMIZED', 'Pessoa anonimizada (LGPD): nao recebe registro'); end if;
    if not private.v39_visita_livre(p_church_id) and not private.v39_visita_janela_aberta(p_church_id, p_event_id::text) then
      perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
        'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
    end if;

    select e.id, (e.starts_at at time zone 'America/Sao_Paulo')::date into v_ev, v_dia
      from app.church_events e
     where e.church_id = p_church_id and e.ministry_id is null and e.status in ('open', 'completed')
       and (e.id = p_event_id or (p_event_id is null and (e.starts_at at time zone 'America/Sao_Paulo')::date = v_hoje))
     order by abs(extract(epoch from (e.starts_at - now()))) limit 1;
    if v_ev is null then
      perform app.raise_domain_error('EVENT_NOT_FOUND', 'Sem culto ou evento liberado para registrar a visita');
    end if;

    v_ja := exists (select 1 from app.church_event_participants p
                      join app.church_events e on e.id = p.event_id and e.church_id = p_church_id and e.ministry_id is null
                     where p.person_id = p_person_id and p.participation_role = 'visitante' and p.attendance_status = 'present'
                       and p.registration_status <> 'cancelled'
                       and (e.id = v_ev or (e.starts_at at time zone 'America/Sao_Paulo')::date = v_dia));
    if not v_ja then
      update app.church_people
         set status = case when status = 'inactive' then 'visiting' else status end,
             started_at = coalesce(started_at, v_dia), updated_at = now(), updated_by = v_me
       where church_id = p_church_id and person_id = p_person_id and ended_at is null;
      if not found then
        insert into app.church_people (church_id, person_id, status, source, started_at, created_by, updated_by)
        values (p_church_id, p_person_id, 'visiting', 'visita_igreja', v_dia, v_me, v_me);
      end if;
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      values (v_ev, p_person_id, 'visitante', 'confirmed', 'present', now(), 'visita_igreja', v_me, v_me)
      on conflict (event_id, person_id) do update
        set attendance_status = 'present', checked_in_at = coalesce(app.church_event_participants.checked_in_at, now()),
            updated_by_user_account_id = v_me
        where app.church_event_participants.participation_role = 'visitante';
    end if;

    select gm.growth_group_id, g.name into v_gc, v_gcnome
      from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
     where gm.person_id = p_person_id and gm.role_type = 'participant' and gm.status = 'active' and gm.ended_at is null
       and g.church_id = p_church_id
     order by gm.started_at desc nulls last limit 1;
    if not v_ja and v_gc is not null then
      for l in select distinct gm.person_id from app.growth_group_memberships gm
                where gm.growth_group_id = v_gc and gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null loop
        v_n := v_n + private.v39_notify(p_church_id, l.person_id, 'visita_igreja', 'Visitou a igreja',
                 v_nome || ' esteve no culto em ' || to_char(v_dia, 'DD/MM/YYYY') || '.', 'person', p_person_id,
                 jsonb_build_object('event_id', v_ev, 'visit_date', v_dia, 'gc_id', v_gc));
      end loop;
    end if;

    v_vis := private.v39_visitas_igreja_json(p_church_id, p_person_id);
    return v_vis || jsonb_build_object('ok', true, 'jaHoje', v_ja, 'visitas', (v_vis->>'visitasIgreja')::int,
             'semGC', v_gc is null, 'gc', coalesce(v_gcnome, ''), 'primeira', v_n > 0, 'avisados', v_n,
             'eventoId', v_ev, 'data', v_dia);
  end $q$ $f$;
  revoke all on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) from public, anon;
  grant execute on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) to authenticated;
  comment on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) is
    'VISITA_IGREJA_1: registra a visita ao culto de pessoa já cadastrada (presença de visitante no culto; mesma janela/permissão do cadastro de visitante; avisa o líder do GC).';

  -- 3) a antiga v39_record_church_visit (sem trava, quebrada e sem uso no app) sai do navegador
  revoke execute on function app.v39_record_church_visit(uuid, uuid, date, text) from public, anon, authenticated;

  -- 4) presença no culto ao cadastrar visitante novo
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) > 0 then
    v_out := v_out || 'v39_save_person ja gravava a 1a visita; ';
  else
    for k in 1 .. array_length(p_anc, 1) loop
      n := (length(d) - length(replace(d, p_anc[k], ''))) / length(p_anc[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 ABORTADO: ponto % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_anc[k], p_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_person grava a 1a visita; ';
  end if;

  -- 5) visitas na lista de pessoas
  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) > 0 then
    v_out := v_out || 'v39_person_legacy ja trazia as visitas';
  else
    for k in 1 .. array_length(l_anc, 1) loop
      n := (length(d) - length(replace(d, l_anc[k], ''))) / length(l_anc[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 ABORTADO: ponto % do v39_person_legacy encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, l_anc[k], l_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_person_legacy traz as visitas';
  end if;
  return v_out;
end $vig1$;$defIA$;
  execute $defIR$create or replace function pg_temp.vig1_reverter() returns text language plpgsql as $vig1r$
declare
  d text; n int; k int; v_out text := '';
  p_anc text[] := array['v_novo := true;'];
  p_new text[] := array[$p$v_novo := true;
    /* VISITA_IGREJA_1 inicio: a 1ª visita fica como presença do visitante no culto (conta as visitas) */
    if lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja' then
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      select e.id, v_id, 'visitante', 'confirmed', 'present', now(), 'cadastro_visitante', v_actor, v_actor
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.id::text = btrim(coalesce(p_person->>'eventoId', ''))
      on conflict (event_id, person_id) do nothing;
    end if;
    /* VISITA_IGREJA_1 fim */$p$];
  l_anc text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id);'];
  l_new text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id); if v is not null then v := v || private.v39_visitas_igreja_json(p_church_id, p_person_id); end if;   /* VISITA_IGREJA_1 */'];
begin
  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) = 0 then
    v_out := v_out || 'v39_person_legacy ja estava sem as visitas; ';
  else
    for k in reverse array_length(l_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, l_new[k], ''))) / length(l_new[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: trecho % do v39_person_legacy encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, l_new[k], l_anc[k]);
    end loop;
    if position('VISITA_IGREJA_1' in d) > 0 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: sobrou trecho no v39_person_legacy. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_person_legacy revertido; ';
  end if;

  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) = 0 then
    v_out := v_out || 'v39_save_person ja estava sem a 1a visita';
  else
    for k in reverse array_length(p_new, 1) .. 1 loop
      n := (length(d) - length(replace(d, p_new[k], ''))) / length(p_new[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: trecho % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_new[k], p_anc[k]);
    end loop;
    if position('VISITA_IGREJA_1' in d) > 0 then raise exception 'VISITA_IGREJA_1 REVERTER ABORTADO: sobrou trecho no v39_save_person. Nada foi alterado.'; end if;
    execute d;
    v_out := v_out || 'v39_save_person revertido';
  end if;

  drop function if exists app.v39_registrar_visita_igreja(uuid, uuid, uuid);
  drop function if exists private.v39_visitas_igreja_json(uuid, uuid);
  grant execute on function app.v39_record_church_visit(uuid, uuid, date, text) to authenticated;
  return v_out;
end $vig1r$;$defIR$;

  v_txt := pg_temp.vj1_aplicar();
  select md5(prosrc) into v_md5_p_vj1 from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  v_txt := v_txt || ' / ' || pg_temp.vig1_aplicar();
  v_res := 'APLICAR: ' || v_txt || ' | ';

  update app.church_events set status = 'planned'
   where church_id = v_ch and ministry_id is null and status in ('open', 'completed')
     and now() between starts_at - interval '24 hours' and coalesce(ends_at, starts_at) + interval '24 hours';
  if private.v39_visita_janela_aberta(v_ch) then raise exception 'FALHOU PREPARO: ainda ha culto com janela aberta na demo'; end if;

  -- visitante antigo, sem GC: cadastrado pelo master (sem origem de culto) e com a entrada na igreja há 10 dias
  perform pg_temp.vj1_como(v_master);
  set local role authenticated;
  r := app.v39_save_person(v_ch, jsonb_build_object('nome', 'Teste VIG1 antigo ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'sexo', 'F', 'bairro', 'Centro'));
  reset role;
  v_x := (r->>'id')::uuid;
  update app.church_people set started_at = current_date - 10 where church_id = v_ch and person_id = v_x;
  if (private.v39_visitas_igreja_json(v_ch, v_x)->>'visitasIgreja')::int <> 1 then raise exception 'FALHOU PREPARO: visitante antigo deveria contar 1'; end if;

  -- G1
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vig1_visita(v_ch, v_x, null);
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU G1: %', coalesce(v_err, 'registrou sem culto'); end if;
  v_res := v_res || 'G1 ok; ';

  -- G2
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'Culto teste VIG1', 'Culto', now() - interval '30 minutes', now() + interval '60 minutes', 'open') returning id into v_ev;
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, v_ev); reset role;
  if (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 2 or not (j->>'semGC')::boolean or (j->>'avisados')::int <> 0 or j->>'eventoId' <> v_ev::text then
    raise exception 'FALHOU G2: %', j; end if;
  v_res := v_res || 'G2 ok; ';

  -- G3
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, null); reset role;
  if not (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 2 then raise exception 'FALHOU G3: %', j; end if;
  v_res := v_res || 'G3 ok; ';

  -- G4
  select gm.person_id, gm.growth_group_id into v_g, v_gc
    from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.church_id = v_ch
    join app.people p on p.id = gm.person_id and p.anonymized_at is null
   where gm.role_type = 'participant' and gm.status = 'active' and gm.ended_at is null
     and exists (select 1 from app.growth_group_memberships l join app.user_accounts ua on ua.person_id = l.person_id and ua.status = 'active'
                   join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_ch and c.status = 'active'
                  where l.growth_group_id = gm.growth_group_id and l.role_type = 'leader' and l.status = 'active' and l.ended_at is null)
   limit 1;
  if v_g is not null then
    set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_g, v_ev); reset role;
    if (j->>'semGC')::boolean or (j->>'avisados')::int < 1 or not (j->>'primeira')::boolean then raise exception 'FALHOU G4: %', j; end if;
    if not exists (select 1 from app.notifications where church_id = v_ch and notification_type = 'visita_igreja' and source_id = v_g) then
      raise exception 'FALHOU G4: notificacao nao gravada'; end if;
    v_res := v_res || 'G4 ok (' || (j->>'avisados') || ' avisado(s)); ';
  else
    v_res := v_res || 'G4 pulado (demo sem GC com lider com conta); ';
  end if;

  -- G5
  j := app.v39_person_legacy(v_ch, v_x);
  if (j->>'visitasIgreja')::int <> 2 or jsonb_array_length(j->'visitasIgrejaDatas') <> 2 or j->>'visitaIgrejaEm' <> (current_date - 10)::text then
    raise exception 'FALHOU G5: % / % / %', j->>'visitasIgreja', j->'visitasIgrejaDatas', j->>'visitaIgrejaEm'; end if;
  v_res := v_res || 'G5 ok; ';

  -- G6
  set local role authenticated;
  j := app.v39_save_person(v_ch, jsonb_build_object('nome', 'Teste VIG1 novo ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev));
  reset role;
  if (j->>'visitasIgreja')::int <> 1 or not exists (select 1 from app.church_event_participants where person_id = (j->>'id')::uuid and event_id = v_ev
        and participation_role = 'visitante' and attendance_status = 'present' and notes = 'cadastro_visitante') then raise exception 'FALHOU G6: %', j; end if;
  v_res := v_res || 'G6 ok; ';

  -- G7
  v_err := pg_temp.vig1_visita(v_ch, gen_random_uuid(), v_ev);
  if v_err is distinct from 'PERSON_NOT_FOUND' then raise exception 'FALHOU G7: %', coalesce(v_err, 'registrou'); end if;
  v_res := v_res || 'G7 ok; ';

  -- G8 supervisor, culto de hoje fechado, culto de ontem
  update app.church_events set status = 'planned' where id = v_ev;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, completed_at)
  values (v_ch, 'Culto ontem VIG1', 'Culto', now() - interval '1 day', now() - interval '1 day' + interval '90 minutes', 'completed', now() - interval '1 day' + interval '90 minutes') returning id into v_ev2;
  perform pg_temp.vj1_como(v_sup);
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, v_ev2); reset role;
  if (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 3 or (j->>'data')::date <> ((now() - interval '1 day') at time zone 'America/Sao_Paulo')::date then
    raise exception 'FALHOU G8: %', j; end if;
  v_res := v_res || 'G8 ok; ';
  v_err := pg_temp.vig1_visita(v_ch, v_x, null);
  if v_err is distinct from 'EVENT_NOT_FOUND' then raise exception 'FALHOU G8b: %', coalesce(v_err, 'registrou sem culto'); end if;
  v_res := v_res || 'G8b ok; ';

  -- G9
  if has_function_privilege('authenticated', 'app.v39_record_church_visit(uuid,uuid,date,text)', 'execute') then raise exception 'FALHOU G9: authenticated ainda executa'; end if;
  v_res := v_res || 'G9 ok; ';

  -- G10
  v_txt := pg_temp.vig1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p_vj1 then raise exception 'FALHOU G10: v39_save_person diferente do VISITA_JANELA_1'; end if;
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure) is distinct from v_md5_l then raise exception 'FALHOU G10: v39_person_legacy diferente'; end if;
  if to_regprocedure('app.v39_registrar_visita_igreja(uuid,uuid,uuid)') is not null or to_regprocedure('private.v39_visitas_igreja_json(uuid,uuid)') is not null then raise exception 'FALHOU G10: funcao ficou'; end if;
  if not has_function_privilege('authenticated', 'app.v39_record_church_visit(uuid,uuid,date,text)', 'execute') then raise exception 'FALHOU G10: permissao antiga nao voltou'; end if;
  v_txt := v_txt || ' / ' || pg_temp.vj1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p then raise exception 'FALHOU G10: v39_save_person diferente do original'; end if;
  v_res := v_res || 'G10 ok (REVERTER: ' || v_txt || ')';

  raise exception 'TESTE VISITA_IGREJA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
