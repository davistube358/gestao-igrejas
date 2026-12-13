-- =====================================================================
-- GC_EVT_1 · REVERTER — desfaz as mudanças de função do GC_EVT_1.
-- As colunas novas de growth_group_meetings (meeting_kind, title, event_type, visitor_reg_*) FICAM: nada é apagado.
-- Eventos do GC já criados passam a se comportar como encontros comuns (com chamada) até nova decisão.
-- =====================================================================
create or replace function pg_temp.gce_desfaz(p_fn regprocedure, p_marca text, p_novo text, p_velho text) returns text
language plpgsql as $tr$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_marca in d) = 0 then return p_fn::text || ': sem ' || p_marca || ' (nada a desfazer)'; end if;
  if position(p_novo in d) = 0 then raise exception 'GC_EVT_1 reverter: trecho de % (%) não encontrado', p_fn, p_marca; end if;
  execute replace(d, p_novo, p_velho);
  return p_fn::text || ': desfeito ' || p_marca;
end $tr$;

do $rv$
declare v_out text := '';
begin
  drop function if exists app.v39_gc_evento_presenca(uuid, uuid, text);
  v_out := v_out || pg_temp.gce_desfaz('private.v39_gc_ref_presenca(uuid, uuid)', 'GC_EVT_1f',
    'and a.attendance_status in (''present'',''justified'') and m.meeting_kind = ''encontro'' /* GC_EVT_1f */',
    'and a.attendance_status in (''present'',''justified'')') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('private.v39_gc_falta_avaliar(uuid)', 'GC_EVT_1e',
    'and a.attendance_status = ''present'' and m.meeting_date >= v_f.first_contact_at::date and m.meeting_kind = ''encontro'' /* GC_EVT_1e */;',
    'and a.attendance_status = ''present'' and m.meeting_date >= v_f.first_contact_at::date;') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('private.v39_cad_vis_origem(uuid, uuid, jsonb)', 'GC_EVT_1d',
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
    '    update app.church_people' || chr(10) || '       set registration_origin',
    '    update app.church_people' || chr(10) || '       set registration_origin') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.v39_save_person(uuid, jsonb)', 'GC_EVT_1b',
    '  /* VISITA_JANELA_1 fim */' || chr(10) ||
    '  /* GC_EVT_1b: visitante NOVO do GC só no horário do encontro ou dentro de um evento do GC; master, pastor, supervisor e a liderança do GC fora da trava */' || chr(10) ||
    '  if not v_del' || chr(10) ||
    '     and coalesce(p_person->>''id'', '''') !~* ''^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$''' || chr(10) ||
    '     and lower(btrim(coalesce(p_person->>''origem'', ''''))) = ''visita gc'' and v_gc is not null' || chr(10) ||
    '     and not private.v39_visita_livre(p_church_id) and not private.v39_gc_pode(v_gc, ''gcs.manage_memberships'')' || chr(10) ||
    '     and not private.v39_gc_visita_janela(p_church_id, v_gc, nullif(btrim(coalesce(p_person->>''eventoId'', '''')), ''''), p_person->>''cadastradoEm'') then' || chr(10) ||
    '    perform app.raise_domain_error(''VISITOR_REGISTRATION_CLOSED_GC'', ''Visitante novo do GC so no horario do encontro ou dentro de um evento do GC'');' || chr(10) ||
    '  end if;',
    '  /* VISITA_JANELA_1 fim */') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.save_gc_attendance(uuid, jsonb, text)', 'GC_EVT_1',
    'select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;' || chr(10) ||
    '  if found and v_m.meeting_kind = ''evento'' then perform app.raise_domain_error(''GC_EVENT_NO_ROLL_CALL'', ''Evento do GC nao tem chamada''); end if;   /* GC_EVT_1 */',
    'select * into v_m from app.growth_group_meetings where id=p_meeting_id for update;') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('private.v39_gc_pode_encontro(uuid, uuid, jsonb)', 'GC_EVT_1',
    'then return true; end if;   -- abre e lança fora do horário' || chr(10) ||
    '    if (lower(coalesce(p_payload->>''meeting_kind'', '''')) = ''evento''' || chr(10) ||
    '        or exists (select 1 from app.growth_group_meetings x where x.id = p_meeting_id and x.growth_group_id = p_growth_group_id and x.meeting_kind = ''evento''))' || chr(10) ||
    '       and private.v39_pode((select g.church_id from app.growth_groups g where g.id = p_growth_group_id), ''worship.create'') then return true; end if;   /* GC_EVT_1: secretaria nos eventos do GC */',
    'then return true; end if;   -- abre e lança fora do horário') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.v39_save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1',
    'and meeting_date    = v_date and meeting_kind = ''encontro'' and lower(coalesce(v_payload->>''meeting_kind'', '''')) <> ''evento'' /* GC_EVT_1 */',
    'and meeting_date    = v_date') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1u',
    'notes=case when p_payload?''notes'' then p_payload->>''notes'' else notes end,status=v_status,' ||
    ' title=case when p_payload?''title'' then nullif(left(btrim(coalesce(p_payload->>''title'','''')),120),'''') else title end,' ||
    ' event_type=case when p_payload?''event_type'' then nullif(left(btrim(coalesce(p_payload->>''event_type'','''')),60),'''') else event_type end,' ||
    ' visitor_reg_before_min=case when p_payload?''visitor_reg_before_min'' then nullif(p_payload->>''visitor_reg_before_min'','''')::int else visitor_reg_before_min end,' ||
    ' visitor_reg_after_min=case when p_payload?''visitor_reg_after_min'' then nullif(p_payload->>''visitor_reg_after_min'','''')::int else visitor_reg_after_min end, /* GC_EVT_1u */',
    'notes=case when p_payload?''notes'' then p_payload->>''notes'' else notes end,status=v_status,') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1v',
    'nullif(p_payload->>''notes'',''''),v_status,v_actor,v_actor,' ||
    ' case when lower(coalesce(p_payload->>''meeting_kind'',''''))=''evento'' then ''evento'' else ''encontro'' end,' ||
    ' nullif(left(btrim(coalesce(p_payload->>''title'','''')),120),''''), nullif(left(btrim(coalesce(p_payload->>''event_type'','''')),60),''''),' ||
    ' nullif(p_payload->>''visitor_reg_before_min'','''')::int, nullif(p_payload->>''visitor_reg_after_min'','''')::int) /* GC_EVT_1v */',
    'nullif(p_payload->>''notes'',''''),v_status,v_actor,v_actor)') || '; ';
  v_out := v_out || pg_temp.gce_desfaz('app.save_gc_meeting(uuid, uuid, jsonb, text)', 'GC_EVT_1 ',
    'notes,status,created_by_user_account_id,updated_by_user_account_id,meeting_kind,title,event_type,visitor_reg_before_min,visitor_reg_after_min) /* GC_EVT_1 */',
    'notes,status,created_by_user_account_id,updated_by_user_account_id)') || '; ';
  drop function if exists private.v39_gc_visita_janela(uuid, uuid, text, text);
  drop function if exists private.v39_gc_evt_faixa(date, time, time, integer, integer);
  raise notice 'GC_EVT_1 revertido: %', v_out;
end $rv$;
