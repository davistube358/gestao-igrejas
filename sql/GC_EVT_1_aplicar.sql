-- =====================================================================
-- GC_EVT_1 · APLICAR — Agenda do GC: encontros (com chamada) e eventos (sem chamada)
-- Pedido do Diogo (12/12/2026): "o evento decide". A Agenda do GC funciona como a da igreja; tocar num item abre
-- a tela do encontro, com escala, recados, tema e valores arrecadados. Evento do GC (evangelismo, confraternização)
-- é um ENCONTRO DO TIPO "evento" na mesma tabela (growth_group_meetings): ganha escala, recados, tema e valores
-- sem duplicar nada; não tem chamada nem conta falta. O visitante cadastrado dentro dele fica no GC e a visita
-- fica registrada no evento. Evento da igreja continua mandando o visitante para a igreja.
--
--  1) growth_group_meetings: meeting_kind ('encontro' | 'evento'), title, event_type e a janela de cadastro de
--     visitantes (visitor_reg_before_min / visitor_reg_after_min, padrão 60 / 120 min, como os eventos da igreja).
--  2) app.save_gc_meeting grava e edita esses campos (o tipo não muda depois de criado);
--     app.v39_save_gc_meeting não junta evento novo com o encontro do mesmo dia.
--  3) private.v39_gc_pode_encontro: além da liderança do GC, quem administra eventos da igreja (worship.create:
--     secretaria) cria e edita EVENTOS do GC. Master e pastor já passavam.
--  4) app.save_gc_attendance recusa chamada em evento (GC_EVENT_NO_ROLL_CALL).
--  5) private.v39_gc_visita_janela: encontro do GC no horário da chamada OU evento do GC dentro da janela
--     (e o envio offline feito dentro da janela, até 72 h depois).
--  6) app.v39_save_person: visitante NOVO do GC só dentro dessa janela. Fora da trava: master, pastor,
--     supervisor (v39_visita_livre) e a liderança do GC (gcs.manage_memberships), como já era.
--  7) private.v39_cad_vis_origem: visitante cadastrado no evento do GC fica presente no evento (visitor).
--  8) Só ENCONTRO conta como presença no GC (faltas, "voltou ao GC"; a promoção a Ativo é no front).
--  9) app.v39_gc_evento_presenca: registra a visita de quem já tem cadastro dentro de um evento do GC.
-- Nada é apagado. Rodar ANTES o GC_EVT_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- Reverter: GC_EVT_1_reverter.sql
-- =====================================================================
create or replace function pg_temp.gce_troca(p_fn regprocedure, p_marca text, p_anc text, p_new text, p_qtd int) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_marca in d) > 0 then return p_fn::text || ': já tinha ' || p_marca; end if;
  n := (length(d) - length(replace(d, p_anc, ''))) / length(p_anc);
  if n <> p_qtd then raise exception 'GC_EVT_1: âncora de % (%) encontrada % vez(es), esperado %', p_fn, p_marca, n, p_qtd; end if;
  execute replace(d, p_anc, p_new);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception 'GC_EVT_1: % sem a marca %', p_fn, p_marca; end if;
  return p_fn::text || ': ok';
end $tr$;

do $gce$
declare v_out text := '';
begin
  -- 1) estrutura ---------------------------------------------------------------------------------------
  alter table app.growth_group_meetings add column if not exists meeting_kind text not null default 'encontro';
  alter table app.growth_group_meetings add column if not exists title text;
  alter table app.growth_group_meetings add column if not exists event_type text;
  alter table app.growth_group_meetings add column if not exists visitor_reg_before_min integer;
  alter table app.growth_group_meetings add column if not exists visitor_reg_after_min integer;
  comment on column app.growth_group_meetings.meeting_kind is 'GC_EVT_1: encontro (com chamada) ou evento do GC (sem chamada, ex.: evangelismo)';
  alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_kind_chk;
  alter table app.growth_group_meetings add constraint growth_group_meetings_kind_chk check (meeting_kind in ('encontro', 'evento'));
  alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_evento_titulo;
  alter table app.growth_group_meetings add constraint growth_group_meetings_evento_titulo
    check (meeting_kind <> 'evento' or length(btrim(coalesce(title, ''))) > 0);
  alter table app.growth_group_meetings drop constraint if exists growth_group_meetings_visitor_reg_chk;
  alter table app.growth_group_meetings add constraint growth_group_meetings_visitor_reg_chk
    check ((visitor_reg_before_min is null or visitor_reg_before_min between 0 and 1440)
       and (visitor_reg_after_min is null or visitor_reg_after_min between 0 and 1440));

  -- 5a) faixa de cadastro de visitantes de um evento do GC ------------------------------------------------
  execute $f$
  create or replace function private.v39_gc_evt_faixa(p_date date, p_start time, p_end time, p_antes integer, p_depois integer)
   returns tstzrange language sql stable set search_path to 'pg_catalog'
  as $q$
    select /* GC_EVT_1 */ case when p_date is null then null else tstzrange(
      ((p_date + coalesce(p_start, time '00:00')) at time zone 'America/Sao_Paulo') - make_interval(mins => case when p_start is null then 0 else coalesce(p_antes, 60) end),
      (case when p_start is null and p_end is null then (p_date + 1)::timestamp
            when p_end is not null then p_date + p_end + case when p_start is not null and p_end < p_start then interval '1 day' else interval '0' end
            else p_date + p_start + interval '120 minutes' end at time zone 'America/Sao_Paulo')   -- passa da meia-noite sem inverter
        + make_interval(mins => coalesce(p_depois, 120)), '[]') end
  $q$;
  $f$;
  revoke all on function private.v39_gc_evt_faixa(date, time, time, integer, integer) from public, anon, authenticated;

  -- 5b) janela do visitante do GC ------------------------------------------------------------------------
  execute $f$
  create or replace function private.v39_gc_visita_janela(p_church_id uuid, p_gc uuid, p_evento_id text, p_cadastrado_em text)
   returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_ts timestamptz;
  begin
    /* GC_EVT_1: encontro do GC no horário da chamada ou evento do GC dentro da janela de cadastro */
    if p_gc is null then return false; end if;
    if exists (select 1 from app.growth_group_meetings m
                where m.church_id = p_church_id and m.growth_group_id = p_gc and m.status <> 'cancelled'
                  and (p_evento_id is null or m.id::text = p_evento_id)
                  and case when m.meeting_kind = 'evento'
                           then now() <@ private.v39_gc_evt_faixa(m.meeting_date, m.starts_at, m.ends_at, m.visitor_reg_before_min, m.visitor_reg_after_min)
                           else private.v39_gc_janela(m.meeting_date, m.starts_at) end) then return true; end if;
    if p_evento_id is null or nullif(btrim(coalesce(p_cadastrado_em, '')), '') is null then return false; end if;   -- envio offline
    begin v_ts := p_cadastrado_em::timestamptz; exception when others then return false; end;
    if v_ts > now() + interval '10 minutes' then return false; end if;
    return exists (select 1 from app.growth_group_meetings m
                    where m.church_id = p_church_id and m.growth_group_id = p_gc and m.status <> 'cancelled'
                      and m.meeting_kind = 'evento' and m.id::text = p_evento_id
                      and v_ts <@ private.v39_gc_evt_faixa(m.meeting_date, m.starts_at, m.ends_at, m.visitor_reg_before_min, m.visitor_reg_after_min)
                      and now() <= upper(private.v39_gc_evt_faixa(m.meeting_date, m.starts_at, m.ends_at, m.visitor_reg_before_min, m.visitor_reg_after_min)) + interval '72 hours');
  end $q$;
  $f$;
  revoke all on function private.v39_gc_visita_janela(uuid, uuid, text, text) from public, anon, authenticated;

  -- 2) salvar encontro/evento ----------------------------------------------------------------------------
  v_out := v_out || pg_temp.gce_troca('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1 ',
    'notes,status,created_by_user_account_id,updated_by_user_account_id)',
    'notes,status,created_by_user_account_id,updated_by_user_account_id,meeting_kind,title,event_type,visitor_reg_before_min,visitor_reg_after_min) /* GC_EVT_1 */', 1) || '; ';
  v_out := v_out || pg_temp.gce_troca('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1v',
    'nullif(p_payload->>''notes'',''''),v_status,v_actor,v_actor)',
    'nullif(p_payload->>''notes'',''''),v_status,v_actor,v_actor,' ||
    ' case when lower(coalesce(p_payload->>''meeting_kind'',''''))=''evento'' then ''evento'' else ''encontro'' end,' ||
    ' nullif(left(btrim(coalesce(p_payload->>''title'','''')),120),''''), nullif(left(btrim(coalesce(p_payload->>''event_type'','''')),60),''''),' ||
    ' nullif(p_payload->>''visitor_reg_before_min'','''')::int, nullif(p_payload->>''visitor_reg_after_min'','''')::int) /* GC_EVT_1v */', 1) || '; ';
  v_out := v_out || pg_temp.gce_troca('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1u',
    'notes=case when p_payload?''notes'' then p_payload->>''notes'' else notes end,status=v_status,',
    'notes=case when p_payload?''notes'' then p_payload->>''notes'' else notes end,status=v_status,' ||
    ' title=case when p_payload?''title'' then nullif(left(btrim(coalesce(p_payload->>''title'','''')),120),'''') else title end,' ||
    ' event_type=case when p_payload?''event_type'' then nullif(left(btrim(coalesce(p_payload->>''event_type'','''')),60),'''') else event_type end,' ||
    ' visitor_reg_before_min=case when p_payload?''visitor_reg_before_min'' then nullif(p_payload->>''visitor_reg_before_min'','''')::int else visitor_reg_before_min end,' ||
    ' visitor_reg_after_min=case when p_payload?''visitor_reg_after_min'' then nullif(p_payload->>''visitor_reg_after_min'','''')::int else visitor_reg_after_min end, /* GC_EVT_1u */', 1) || '; ';
  -- evento novo nunca é "o encontro do dia"
  v_out := v_out || pg_temp.gce_troca('app.v39_save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1',
    'and meeting_date    = v_date',
    'and meeting_date    = v_date and meeting_kind = ''encontro'' and lower(coalesce(v_payload->>''meeting_kind'', '''')) <> ''evento'' /* GC_EVT_1 */', 1) || '; ';

  -- 3) secretaria cria e edita eventos do GC ----------------------------------------------------------------
  v_out := v_out || pg_temp.gce_troca('private.v39_gc_pode_encontro(uuid, uuid, jsonb)', 'GC_EVT_1',
    'then return true; end if;   -- abre e lança fora do horário',
    'then return true; end if;   -- abre e lança fora do horário' || chr(10) ||
    '    if (lower(coalesce(p_payload->>''meeting_kind'', '''')) = ''evento''' || chr(10) ||
    '        or exists (select 1 from app.growth_group_meetings x where x.id = p_meeting_id and x.growth_group_id = p_growth_group_id and x.meeting_kind = ''evento''))' || chr(10) ||
    '       and private.v39_pode((select g.church_id from app.growth_groups g where g.id = p_growth_group_id), ''worship.create'') then return true; end if;   /* GC_EVT_1: secretaria nos eventos do GC */', 1) || '; ';

  -- 4) evento do GC não tem chamada -------------------------------------------------------------------------
  v_out := v_out || pg_temp.gce_troca('app.save_gc_attendance(uuid, jsonb, text)', 'GC_EVT_1',
    'select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;',
    'select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;' || chr(10) ||
    '  if found and v_m.meeting_kind = ''evento'' then perform app.raise_domain_error(''GC_EVENT_NO_ROLL_CALL'', ''Evento do GC nao tem chamada''); end if;   /* GC_EVT_1 */', 1) || '; ';

  -- 6) v39_save_person: visitante novo do GC só na janela do GC ---------------------------------------------
  v_out := v_out || pg_temp.gce_troca('app.v39_save_person(uuid, jsonb)', 'GC_EVT_1b',
    '  /* VISITA_JANELA_1 fim */',
    '  /* VISITA_JANELA_1 fim */' || chr(10) ||
    '  /* GC_EVT_1b: visitante NOVO do GC só no horário do encontro ou dentro de um evento do GC; master, pastor, supervisor e a liderança do GC fora da trava */' || chr(10) ||
    '  if not v_del' || chr(10) ||
    '     and coalesce(p_person->>''id'', '''') !~* ''^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$''' || chr(10) ||
    '     and lower(btrim(coalesce(p_person->>''origem'', ''''))) = ''visita gc'' and v_gc is not null' || chr(10) ||
    '     and not private.v39_visita_livre(p_church_id) and not private.v39_gc_pode(v_gc, ''gcs.manage_memberships'')' || chr(10) ||
    '     and not private.v39_gc_visita_janela(p_church_id, v_gc, nullif(btrim(coalesce(p_person->>''eventoId'', '''')), ''''), p_person->>''cadastradoEm'') then' || chr(10) ||
    '    perform app.raise_domain_error(''VISITOR_REGISTRATION_CLOSED_GC'', ''Visitante novo do GC so no horario do encontro ou dentro de um evento do GC'');' || chr(10) ||
    '  end if;', 1) || '; ';

  -- 7) v39_cad_vis_origem: visita registrada no evento do GC --------------------------------------------------
  v_out := v_out || pg_temp.gce_troca('private.v39_cad_vis_origem(uuid, uuid, jsonb)', 'GC_EVT_1d',
    '    update app.church_people' || chr(10) || '       set registration_origin',
    '    /* GC_EVT_1d: visitante cadastrado dentro de um evento do GC fica presente no evento (sem chamada) */' || chr(10) ||
    '    if v_gc is not null and lower(coalesce(v_orig, '''')) = ''visita gc'' then' || chr(10) ||
    '      declare v_gev uuid; v_gdia date;' || chr(10) ||
    '      begin' || chr(10) ||
    '        select m.id, m.meeting_date into v_gev, v_gdia from app.growth_group_meetings m' || chr(10) ||
    '         where m.church_id = p_church_id and m.growth_group_id = v_gc and m.meeting_kind = ''evento'' and m.status <> ''cancelled''' || chr(10) ||
    '           and m.id::text = btrim(coalesce(p->>''eventoId'', ''''));' || chr(10) ||
    '        if v_gev is not null then' || chr(10) ||
    '          v_ev := coalesce(v_ev, v_gdia);' || chr(10) ||
    '          insert into app.growth_group_attendance (meeting_id, person_id, attendance_status, participant_type, was_added_during_roll_call, notes,' || chr(10) ||
    '                                                   recorded_at, recorded_by_user_account_id, updated_by_user_account_id)' || chr(10) ||
    '          values (v_gev, p_person_id, ''present'', ''visitor'', false, ''GC_EVT_1: cadastrado no evento'', now(), app.current_user_account_id(), app.current_user_account_id())' || chr(10) ||
    '          on conflict (meeting_id, person_id) do nothing;' || chr(10) ||
    '        end if;' || chr(10) ||
    '      end;' || chr(10) ||
    '    end if;' || chr(10) ||
    '    update app.church_people' || chr(10) || '       set registration_origin', 1) || '; ';

  -- 8) só ENCONTRO conta como presença no GC (faltas, "voltou ao GC", referência de presença) -----------------
  v_out := v_out || pg_temp.gce_troca('private.v39_gc_falta_avaliar(uuid)', 'GC_EVT_1e',
    'and a.attendance_status = ''present'' and m.meeting_date >= v_f.first_contact_at::date;',
    'and a.attendance_status = ''present'' and m.meeting_date >= v_f.first_contact_at::date and m.meeting_kind = ''encontro'' /* GC_EVT_1e */;', 1) || '; ';
  v_out := v_out || pg_temp.gce_troca('private.v39_gc_ref_presenca(uuid, uuid)', 'GC_EVT_1f',
    'and a.attendance_status in (''present'',''justified'')',
    'and a.attendance_status in (''present'',''justified'') and m.meeting_kind = ''encontro'' /* GC_EVT_1f */', 1) || '; ';

  -- 9) presença de quem JÁ tem cadastro num evento do GC (o "Já participa / É esta pessoa" registra a visita) ----
  execute $f$
  create or replace function app.v39_gc_evento_presenca(p_meeting_id uuid, p_person_id uuid, p_cadastrado_em text default null)
   returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id(); v_m app.growth_group_meetings%rowtype; v_tipo text; v_novo boolean := false;
  begin
    /* GC_EVT_1: registra a visita de uma pessoa já cadastrada dentro de um evento do GC (evento não tem chamada) */
    if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
    select * into v_m from app.growth_group_meetings where id = p_meeting_id;
    if not found or not private.has_active_church_access(v_m.church_id)
       or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.view')) then
      perform app.raise_domain_error('GC_MEETING_NOT_FOUND', 'Evento nao encontrado');
    end if;
    if v_m.meeting_kind <> 'evento' then perform app.raise_domain_error('GC_NOT_EVENT', 'Use a chamada do encontro'); end if;
    if v_m.status = 'cancelled' then perform app.raise_domain_error('GC_MEETING_CLOSED', 'Evento cancelado'); end if;
    if not (private.v39_visita_livre(v_m.church_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.manage_memberships')
            or (private.v39_gc_pode(v_m.growth_group_id, 'gcs.attendance.manage')
                and private.v39_gc_visita_janela(v_m.church_id, v_m.growth_group_id, v_m.id::text, p_cadastrado_em))) then
      perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED_GC', 'Fora do horario de cadastro deste evento');
    end if;
    if not exists (select 1 from app.church_people cp join app.people p on p.id = cp.person_id
                    where cp.church_id = v_m.church_id and cp.person_id = p_person_id and p.status <> 'merged') then
      perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada');
    end if;
    v_tipo := case when exists (select 1 from app.growth_group_memberships gm where gm.growth_group_id = v_m.growth_group_id
                                 and gm.person_id = p_person_id and gm.ended_at is null) then 'member' else 'visitor' end;
    insert into app.growth_group_attendance (meeting_id, person_id, attendance_status, participant_type, was_added_during_roll_call, notes,
                                             recorded_at, recorded_by_user_account_id, updated_by_user_account_id)
    values (v_m.id, p_person_id, 'present', v_tipo, false, 'GC_EVT_1: visita no evento', now(), v_actor, v_actor)
    on conflict (meeting_id, person_id) do nothing
    returning true into v_novo;
    return jsonb_build_object('ok', true, 'meetingId', v_m.id, 'personId', p_person_id, 'novo', coalesce(v_novo, false), 'tipo', v_tipo);
  end $q$;
  $f$;
  revoke all on function app.v39_gc_evento_presenca(uuid, uuid, text) from public, anon;
  grant execute on function app.v39_gc_evento_presenca(uuid, uuid, text) to authenticated;

  -- verificação ----------------------------------------------------------------------------------------------
  if has_function_privilege('authenticated', 'private.v39_gc_visita_janela(uuid, uuid, text, text)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_gc_evt_faixa(date, time, time, integer, integer)', 'execute') then
    raise exception 'GC_EVT_1: funções private expostas a authenticated';
  end if;
  if exists (select 1 from app.growth_group_meetings where meeting_kind <> 'encontro') then
    raise exception 'GC_EVT_1: encontros existentes deveriam ficar como encontro';
  end if;
  raise notice 'GC_EVT_1 aplicado: %', v_out;
end $gce$;
