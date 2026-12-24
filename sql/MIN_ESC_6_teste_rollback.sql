-- MIN_ESC_6: escala em rascunho (published_at), funcao principal da pessoa, funcao so entre as cadastradas e "nunca junto com" na escala.
alter table app.ministry_event_staff add column if not exists published_at timestamptz;
update app.ministry_event_staff set published_at = created_at where published_at is null;   -- o que ja existe ja foi avisado: segue publicado
alter table app.ministry_event_staff alter column published_at set default now();
alter table app.ministry_memberships add column if not exists primary_function_id uuid references app.ministry_functions(id);

CREATE OR REPLACE FUNCTION app.v39_min_event_staff_set(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); v_min uuid := nullif(p->>'ministerioId', '')::uuid; m app.ministries; e app.church_events;
  it jsonb; v_pes uuid; v_fid uuid; v_fun text; v_lista uuid[] := '{}'; s app.ministry_event_staff; v_rot text; v_ind jsonb := '[]'::jsonb; v_tz text := private.v39_min_tz(p_church_id);
  v_pub boolean := coalesce((p->>'publicar')::boolean, true);   -- MIN_ESC_6: false = rascunho (so a lideranca ve, ninguem e avisado)
begin
  m := private.v39_min_esc_need(p_church_id, v_min, 'leader');
  if m.kind = 'kids' then perform app.raise_domain_error('MIN_USE_KIDS_ROOMS', 'No Kids a escala e montada pelas salas'); end if;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;
  e := private.v39_min_esc_event_ok(p_church_id, v_min, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  v_rot := private.v39_min_esc_label(e);
  for it in select * from jsonb_array_elements(coalesce(p->'equipe', '[]'::jsonb)) loop
    v_pes := nullif(it->>'pessoaId', '')::uuid; v_fid := nullif(it->>'funcaoId', '')::uuid; v_fun := left(nullif(btrim(it->>'funcao'), ''), 80);
    if v_pes is null then perform app.raise_domain_error('MIN_STAFF_PERSON_REQUIRED', 'Informe a pessoa'); end if;
    if v_pes = any (v_lista) then perform app.raise_domain_error('MIN_STAFF_DUPLICATE', 'Pessoa repetida na escala'); end if;
    if not private.v39_min_esc_na_equipe(v_min, v_pes) then perform app.raise_domain_error('MIN_STAFF_NOT_MEMBER', 'A pessoa precisa estar na equipe ativa do ministerio'); end if;
    if not exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                    where ua.person_id = v_pes and ua.status = 'active' and cua.church_id = p_church_id and cua.status = 'active') then
      perform app.raise_domain_error('MIN_STAFF_NO_LOGIN', 'So quem tem acesso ao app pode ser escalado');
    end if;
    if v_fid is not null then
      select name into v_fun from app.ministry_functions where id = v_fid and ministry_id = v_min and is_active;
      if v_fun is null then perform app.raise_domain_error('MIN_FUNCTION_INVALID', 'Funcao invalida para este ministerio'); end if;
    end if;
    v_fun := coalesce(v_fun, 'Voluntário');
    v_lista := v_lista || v_pes;
    select * into s from app.ministry_event_staff where event_id = e.id and person_id = v_pes and status = 'active';
    if v_fid is not null and (s.id is null or s.function_id is distinct from v_fid) and not exists (
         select 1 from app.ministry_memberships mm join app.ministry_member_functions mf on mf.membership_id = mm.id
          where mm.ministry_id = v_min and mm.person_id = v_pes and mm.status = 'active' and mf.function_id = v_fid and mf.status = 'approved') then
      perform app.raise_domain_error('MIN_FUNCTION_NOT_OF_PERSON', 'A pessoa nao tem essa funcao cadastrada');
    end if;
    if s.id is null then
      insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, function_id, staff_role, published_at, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_min, e.id, v_pes, v_fid, v_fun, case when v_pub then now() end, v_me, v_me) returning * into s;
      if v_pub then
        perform private.v39_notify(p_church_id, v_pes, 'min_escala', 'Você foi escalado(a) em ' || m.name,
                                   v_rot || ' (' || v_fun || '). Confirme pelo app em "Minhas escalas".', 'ministry_event_staff', s.id,
                                   jsonb_build_object('event_id', e.id, 'ministry_id', v_min), 'high');
      end if;
    else
      if s.staff_role <> v_fun or s.function_id is distinct from v_fid then
        update app.ministry_event_staff set staff_role = v_fun, function_id = v_fid, updated_by_user_account_id = v_me where id = s.id;
        if s.published_at is not null then
          perform private.v39_notify(p_church_id, v_pes, 'min_escala_funcao', 'Sua função mudou em ' || m.name, v_rot || ': agora você é ' || v_fun || '.', 'ministry_event_staff', s.id,
                                     jsonb_build_object('event_id', e.id, 'ministry_id', v_min));
        end if;
      end if;
      if v_pub and s.published_at is null then
        update app.ministry_event_staff set published_at = now(), updated_by_user_account_id = v_me where id = s.id;
        perform private.v39_notify(p_church_id, v_pes, 'min_escala', 'Você foi escalado(a) em ' || m.name,
                                   v_rot || ' (' || v_fun || '). Confirme pelo app em "Minhas escalas".', 'ministry_event_staff', s.id,
                                   jsonb_build_object('event_id', e.id, 'ministry_id', v_min), 'high');
      end if;
    end if;
    if exists (select 1 from app.ministry_unavailable_days u where u.ministry_id = v_min and u.person_id = v_pes and u.status = 'active'
                  and u.day = (e.starts_at at time zone v_tz)::date) then
      v_ind := v_ind || to_jsonb(v_pes);
    end if;
  end loop;
  for s in select * from app.ministry_event_staff where event_id = e.id and status = 'active' and not (person_id = any (v_lista)) loop
    update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = 'Retirado da escala pelo lider', updated_by_user_account_id = v_me where id = s.id;
    if s.published_at is not null then
    perform private.v39_notify(p_church_id, s.person_id, 'min_escala_removida', 'Você saiu da escala de ' || m.name, v_rot || ': o líder retirou você desta escala.',
                               'ministry_event_staff', s.id, jsonb_build_object('event_id', e.id, 'ministry_id', v_min));
    end if;
  end loop;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_event_staff_set', 'church_events', e.id, null, 'standard', null,
                                 jsonb_build_object('ministry_id', v_min, 'staff', to_jsonb(v_lista)));
  return jsonb_build_object('ok', true, 'eventoId', e.id, 'indisponiveis', v_ind, 'equipe', private.v39_min_staff_json(e.id, true));
end $function$;

CREATE OR REPLACE FUNCTION private.v39_min_staff_json(p_event uuid, p_leader boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
           'staffId', s.id, 'rascunho', s.published_at is null, 'pessoaId', s.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
           'funcaoId', s.function_id, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
           'respondidoEm', s.responded_at, 'whatsappEm', s.whatsapp_sent_at, 'temFoto', p.photo_file_id is not null,
           'semResposta24h', s.response_status = 'pending' and ev.starts_at - now() < interval '24 hours' and ev.starts_at > now(),
           'whatsapp', case when p_leader then private.v39_kids_whatsapp(s.person_id) end,
           'indisponivel', case when p_leader then exists (select 1 from app.ministry_unavailable_days u where u.ministry_id = s.ministry_id and u.person_id = s.person_id and u.status = 'active'
                                                              and u.day = (ev.starts_at at time zone private.v39_min_tz(s.church_id))::date) end)
         order by case s.response_status when 'confirmed' then 0 when 'pending' then 1 else 2 end, p.full_name), '[]'::jsonb)
    from app.ministry_event_staff s join app.people p on p.id = s.person_id join app.church_events ev on ev.id = s.event_id
   where s.event_id = p_event and s.status = 'active' and (p_leader or s.published_at is not null)
$function$;

CREATE OR REPLACE FUNCTION app.v39_min_schedule_summary(p_church_id uuid, p_ministry_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare m app.ministries; v_pes uuid := private.v39_min_esc_me(); v_lid boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  v_lid := coalesce(private.v39_min_role(p_church_id, m.id) in ('admin','leader'), false);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'eventoId', e.id, 'total', x.total, 'confirmados', x.conf, 'recusados', x.rec, 'pendentes', x.pend,
             'semResposta24h', x.pend > 0 and e.starts_at - now() < interval '24 hours' and e.starts_at > now(),
             'euEscalado', x.eu, 'rascunhos', x.rasc, 'trocas', (select count(*) from app.ministry_staff_transfers t join app.ministry_event_staff s2 on s2.id = t.staff_id where s2.event_id = e.id and s2.status = 'active' and t.status in ('pending_target','pending_leader')), 'escalados', x.lista) order by e.starts_at)
      from app.church_events e
      join lateral (
        select count(*) total, count(*) filter (where s.response_status = 'confirmed') conf, count(*) filter (where s.response_status = 'declined') rec,
               count(*) filter (where s.response_status = 'pending' and s.published_at is not null) pend, count(*) filter (where s.published_at is null) rasc, coalesce(bool_or(s.person_id = v_pes), false) eu,
               jsonb_agg(jsonb_build_object('pessoaId', s.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name), 'resposta', s.response_status,
                                            'funcao', s.staff_role, 'sala', s.staff_role, 'temFoto', p.photo_file_id is not null, 'eu', s.person_id = v_pes, 'rascunho', s.published_at is null)
                         order by case s.response_status when 'confirmed' then 0 when 'pending' then 1 else 2 end, p.full_name) lista
          from app.ministry_event_staff s join app.people p on p.id = s.person_id where s.event_id = e.id and s.status = 'active' and (v_lid or s.published_at is not null)
      ) x on x.total > 0
     where e.church_id = p_church_id and e.ministry_id = m.id and e.status <> 'cancelled'
       and e.starts_at > now() - interval '30 days' and e.starts_at < now() + interval '180 days'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_my_schedule(p_church_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_me uuid := app.current_user_account_id(); v_pes uuid;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  return jsonb_build_object(
    'escalas', coalesce((
      select jsonb_agg(jsonb_build_object('staffId', s.id, 'ministerioId', m.id, 'ministerio', m.name, 'eventoId', e.id, 'evento', e.name, 'inicio', e.starts_at, 'fim', e.ends_at,
                                          'local', e.location_text, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
                                          'transferencia', (select jsonb_build_object('id', t.id, 'status', t.status, 'para', private.v39_min_nome(t.to_person_id))
                                                              from app.ministry_staff_transfers t where t.staff_id = s.id and t.status in ('pending_target','pending_leader'))) order by e.starts_at)
        from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where s.church_id = p_church_id and s.person_id = v_pes and s.status = 'active' and s.published_at is not null and e.status not in ('cancelled')
         and e.starts_at > now() - interval '12 hours' and e.starts_at < now() + interval '60 days'), '[]'::jsonb),
    'paraMim', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'motivo', t.reason, 'ministerio', m.name, 'ministerioId', m.id,
                                          'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.to_person_id = v_pes and t.status = 'pending_target' and e.status not in ('completed','cancelled') and e.starts_at > now()), '[]'::jsonb),
    'autorizar', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'para', private.v39_min_nome(t.to_person_id), 'motivo', t.reason,
                                          'ministerio', m.name, 'ministerioId', m.id, 'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.status = 'pending_leader' and e.status not in ('completed','cancelled') and e.starts_at > now()
         and private.v39_min_role(p_church_id, m.id) in ('admin','leader')), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_event_remind(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare m app.ministries; e app.church_events; x record; v_n int := 0; v_sem int := 0; v_ja int := 0;
begin
  m := private.v39_min_esc_need(p_church_id, nullif(p->>'ministerioId', '')::uuid, 'leader');
  e := private.v39_min_ev(p_church_id, m.id, nullif(p->>'eventoId', '')::uuid);
  if e.status in ('completed', 'cancelled') or e.starts_at < now() then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  for x in select s.id, s.person_id, s.staff_role from app.ministry_event_staff s
            where s.event_id = e.id and s.ministry_id = m.id and s.status = 'active' and s.response_status = 'pending' and s.published_at is not null loop
    if exists (select 1 from app.notifications n where n.source_id = x.id and n.notification_type = 'min_lembrete'
                and n.metadata->>'janela' = 'manual' and n.created_at > now() - interval '6 hours') then
      v_ja := v_ja + 1; continue;
    end if;
    if private.v39_notify(p_church_id, x.person_id, 'min_lembrete', 'Responda sua escala de ' || m.name,
         private.v39_min_esc_label(e) || ' (' || coalesce(x.staff_role, 'Voluntário') || '). Confirme ou avise que não pode em "Minhas escalas".',
         'ministry_event_staff', x.id, jsonb_build_object('janela', 'manual', 'event_id', e.id, 'ministry_id', m.id), 'high') > 0
    then v_n := v_n + 1; else v_sem := v_sem + 1; end if;
  end loop;
  return jsonb_build_object('ok', true, 'avisados', v_n, 'semApp', v_sem, 'jaAvisados', v_ja);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_schedule_respond(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; s app.ministry_event_staff; e app.church_events;
  v_resp text := nullif(btrim(p->>'resposta'), ''); v_motivo text := nullif(btrim(p->>'motivo'), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into s from app.ministry_event_staff where id = nullif(p->>'staffId', '')::uuid and church_id = p_church_id and status = 'active' and published_at is not null;
  if s.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_FOUND', 'Escala nao encontrada'); end if;
  if s.person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So a propria pessoa responde a escala'); end if;
  if v_resp not in ('confirmed','declined') then perform app.raise_domain_error('MIN_STATUS_INVALID', 'Resposta invalida'); end if;
  if v_resp = 'declined' and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into e from app.church_events where id = s.event_id;
  if e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado ou cancelado'); end if;
  update app.ministry_event_staff set response_status = v_resp, responded_at = now(), decline_reason = case when v_resp = 'declined' then left(v_motivo, 500) end, updated_by_user_account_id = v_me where id = s.id;
  if v_resp = 'declined' then
    perform private.v39_kids_notify_leaders(p_church_id, s.ministry_id, 'min_escala_recusa', 'Voluntário não pode na escala',
              (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_pes) || ' não pode em ' || private.v39_min_esc_label(e) || '. Motivo: ' || v_motivo,
              'ministry_event_staff', s.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  end if;
  perform private.v39_kids_audit(p_church_id, 'status_change', 'min_schedule_' || v_resp, 'ministry_event_staff', s.id, v_pes, 'standard', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'staffId', s.id, 'resposta', v_resp);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_transfer_request(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; s app.ministry_event_staff; e app.church_events; t app.ministry_staff_transfers;
  v_para uuid := nullif(p->>'paraPessoaId', '')::uuid; v_min text;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into s from app.ministry_event_staff where id = nullif(p->>'staffId', '')::uuid and church_id = p_church_id and status = 'active' and published_at is not null for update;
  if s.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_FOUND', 'Escala nao encontrada'); end if;
  if s.person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So a propria pessoa passa a escala'); end if;
  select * into e from app.church_events where id = s.event_id;
  if e.status in ('completed','cancelled') or e.starts_at <= now() then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado, cancelado ou ja iniciado'); end if;
  if v_para is null or v_para = v_pes or not private.v39_min_esc_na_equipe(s.ministry_id, v_para) or not private.v39_min_tem_app(p_church_id, v_para) then
    perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Quem recebe precisa estar na equipe e ter acesso ao app');
  end if;
  if exists (select 1 from app.ministry_event_staff x where x.event_id = e.id and x.person_id = v_para and x.status = 'active') then
    perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Esta pessoa ja esta na escala deste evento');
  end if;
  if s.function_id is not null and not exists (select 1 from app.ministry_memberships mm join app.ministry_member_functions mf on mf.membership_id = mm.id where mm.ministry_id = s.ministry_id and mm.person_id = v_para and mm.status = 'active' and mf.function_id = s.function_id and mf.status = 'approved') then perform app.raise_domain_error('MIN_TRANSFER_NO_FUNCTION', 'Quem recebe nao tem essa funcao cadastrada'); end if;
  if exists (select 1 from app.ministry_staff_transfers where staff_id = s.id and status in ('pending_target','pending_leader')) then
    perform app.raise_domain_error('MIN_TRANSFER_PENDING', 'Ja existe uma troca em andamento para esta escala');
  end if;
  insert into app.ministry_staff_transfers (church_id, staff_id, from_person_id, to_person_id, reason, created_by_user_account_id)
  values (p_church_id, s.id, v_pes, v_para, left(nullif(btrim(p->>'motivo'), ''), 500), v_me) returning * into t;
  select name into v_min from app.ministries where id = s.ministry_id;
  perform private.v39_notify(p_church_id, v_para, 'min_transferencia', 'Pedido de troca de escala em ' || v_min,
            private.v39_min_nome(v_pes) || ' quer passar para você: ' || private.v39_min_esc_label(e) || ' (' || s.staff_role || '). Aceite ou recuse em "Minhas escalas".',
            'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id), 'high');
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_transfer_requested', 'ministry_staff_transfers', t.id, v_para, 'standard', t.reason, jsonb_build_object('staff_id', s.id));
  return jsonb_build_object('ok', true, 'id', t.id, 'status', t.status);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_unavail_set(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid := private.v39_min_esc_me(); v_min uuid := nullif(p->>'ministerioId', '')::uuid;
  m app.ministries; v_tz text := private.v39_min_tz(p_church_id); v_hoje date; it jsonb; v_dia date; v_motivo text; x record; v_conf jsonb := '[]'::jsonb; v_n integer := 0;
begin
  m := private.v39_min_esc_need(p_church_id, v_min, 'volunteer');
  v_hoje := (now() at time zone v_tz)::date;
  if m.status <> 'active' then perform app.raise_domain_error('MIN_INACTIVE', 'O ministerio nao esta ativo'); end if;
  if v_pes is null or not private.v39_min_esc_na_equipe(v_min, v_pes) then
    perform app.raise_domain_error('MIN_NOT_MEMBER', 'So quem esta na equipe do ministerio marca indisponibilidade');
  end if;
  for it in select * from jsonb_array_elements(coalesce(p->'marcar', '[]'::jsonb)) loop
    v_dia := nullif(it->>'dia', '')::date; v_motivo := left(nullif(btrim(it->>'motivo'), ''), 300);
    if v_dia is null or v_dia < v_hoje or v_dia > v_hoje + 400 then perform app.raise_domain_error('MIN_UNAVAIL_DATE_INVALID', 'Dia invalido (use de hoje ate 400 dias)'); end if;
    if exists (select 1 from app.ministry_unavailable_days where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active') then
      update app.ministry_unavailable_days set reason = v_motivo where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active';
    else
      insert into app.ministry_unavailable_days (church_id, ministry_id, person_id, day, reason, created_by_user_account_id) values (p_church_id, v_min, v_pes, v_dia, v_motivo, v_me);
      v_n := v_n + 1;
    end if;
    for x in select s.id, e.id ev, e.name, e.starts_at, s.staff_role from app.ministry_event_staff s join app.church_events e on e.id = s.event_id
              where s.ministry_id = v_min and s.person_id = v_pes and s.status = 'active' and s.published_at is not null and e.status not in ('completed','cancelled')
                and (e.starts_at at time zone v_tz)::date = v_dia loop
      v_conf := v_conf || jsonb_build_object('staffId', x.id, 'eventoId', x.ev, 'evento', x.name, 'inicio', x.starts_at, 'funcao', x.staff_role);
      perform private.v39_kids_notify_leaders(p_church_id, v_min, 'min_indisponivel_escalado', 'Escalado(a) em dia de indisponibilidade',
                (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_pes) || ' marcou que não pode em ' || to_char(v_dia, 'DD/MM') || ' e está escalado(a) em ' || x.name || '.',
                'ministry_event_staff', x.id, jsonb_build_object('event_id', x.ev, 'ministry_id', v_min));
    end loop;
  end loop;
  for it in select * from jsonb_array_elements(coalesce(p->'desmarcar', '[]'::jsonb)) loop
    v_dia := nullif(it #>> '{}', '')::date;
    update app.ministry_unavailable_days set status = 'cancelled', cancelled_at = now()
     where ministry_id = v_min and person_id = v_pes and day = v_dia and status = 'active';
  end loop;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_unavailability_set', 'ministry_unavailable_days', v_min, v_pes, 'standard', null,
                                 jsonb_build_object('novos', v_n, 'desmarcados', jsonb_array_length(coalesce(p->'desmarcar', '[]'::jsonb))));
  return jsonb_build_object('ok', true, 'conflitos', v_conf) || app.v39_min_unavail_my(p_church_id, v_min);
end $function$;

CREATE OR REPLACE FUNCTION private.v39_min_schedule_reminders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare x record; v_n integer := 0; v_falta text;
begin
  for x in
    select s.id, s.church_id, s.person_id, s.staff_role, s.response_status, s.ministry_id, m.name min_nome, e,
           case when e.starts_at - now() <= interval '2 hours' then 2 when e.starts_at - now() <= interval '12 hours' then 12 else 24 end janela
      from app.ministry_event_staff s
      join app.church_events e on e.id = s.event_id
      join app.ministries m on m.id = s.ministry_id
     where s.status = 'active' and s.published_at is not null and s.response_status in ('confirmed','pending') and m.status = 'active'
       and e.status not in ('completed','cancelled') and e.starts_at > now() and e.starts_at <= now() + interval '24 hours'
  loop
    if exists (select 1 from app.notifications n where n.source_id = x.id and n.notification_type = 'min_lembrete' and n.metadata->>'janela' = x.janela::text) then
      continue;
    end if;
    v_falta := case x.janela when 2 then 'menos de 2 h' when 12 then 'menos de 12 h' else 'menos de 24 h' end;
    perform private.v39_notify(x.church_id, x.person_id, 'min_lembrete',
              case when x.response_status = 'confirmed' then 'Lembrete: você serve em ' || x.min_nome || ' em ' || v_falta else 'Responda sua escala de ' || x.min_nome || ' (em ' || v_falta || ')' end,
              private.v39_min_esc_label(x.e) || ' (' || x.staff_role || ').' ||
              case when x.response_status = 'confirmed' then ' Até lá!' else ' Confirme ou avise que não pode em "Minhas escalas".' end,
              'ministry_event_staff', x.id, jsonb_build_object('janela', x.janela, 'event_id', (x.e).id, 'ministry_id', x.ministry_id, 'resposta', x.response_status),
              case when x.janela = 2 or x.response_status = 'pending' then 'high' else 'normal' end);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;

CREATE OR REPLACE FUNCTION private.atend_dispatch_candidates(a app.atend_automations)
 RETURNS TABLE(pessoa uuid, ref text, vars jsonb, quando timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
  #variable_conflict use_column
  declare v_tz text; v_since timestamptz; v_lead interval; v_hour integer; v_today date; v_now_local timestamp; c app.atend_automation_catalog;
  begin
    select coalesce(nullif(ch.timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches ch where ch.id = a.church_id;
    v_tz := coalesce(v_tz, 'America/Sao_Paulo');
    select * into c from app.atend_automation_catalog where code = a.action_code;
    v_since := greatest(coalesce(a.active_since, now()), now() - interval '48 hours');
    v_lead := make_interval(hours => coalesce(a.lead_hours, c.default_lead_hours, 0));
    v_hour := coalesce(a.send_hour, c.default_send_hour, 9);
    v_now_local := now() at time zone v_tz;
    v_today := v_now_local::date;

    if a.mode = 'automatic' then
      if a.action_code = 'min_escala' then   -- MIN_PADRAO_2
        return query select x.person_id, 'esc:' || x.id,
            jsonb_build_object('ministerio', x.ministerio, 'funcao', x.funcao, 'data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select s.id, s.person_id, mi.name ministerio, s.staff_role funcao, e.starts_at ts
                  from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries mi on mi.id = s.ministry_id
                 where s.church_id = a.church_id and s.status = 'active' and s.response_status = 'pending' and e.status not in ('completed','cancelled')
                   and e.starts_at > now() and s.published_at is not null and s.published_at >= v_since
                union all
                select st.id, st.person_id, mi.name, st.staff_role || ' · sala ' || r.name, e.starts_at
                  from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id
                  join app.church_events e on e.id = r.event_id join app.ministries mi on mi.id = e.ministry_id
                 where st.church_id = a.church_id and st.status = 'active' and st.response_status = 'pending' and e.status in ('planned','open')
                   and e.starts_at > now() and st.created_at >= v_since) x;
      elsif a.action_code = 'visitante_boas_vindas' then
        return query select cp.person_id, 'cp:' || cp.id, '{}'::jsonb, null::timestamptz
          from app.church_people cp
         where cp.church_id = a.church_id and cp.status = 'visiting' and cp.ended_at is null and cp.created_at >= v_since;
      elsif a.action_code = 'gc_falta_ausente' then
        return query select f.person_id, 'gcf:' || f.id,
            jsonb_build_object('gc', regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i')), null::timestamptz
          from app.gc_absence_followups f left join app.growth_groups g on g.id = f.growth_group_id
         where f.church_id = a.church_id and f.status = 'contacting' and f.created_at >= v_since;
      elsif a.action_code = 'kids_lembrete' then
        return query select k.brought_by_person_id, 'kc:' || k.id,
            jsonb_build_object('crianca', coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)),
                               'hora', to_char(k.checked_in_at at time zone v_tz, 'HH24:MI'), 'codigo', 'o da etiqueta'), null::timestamptz
          from app.kids_checkins k join app.people p on p.id = k.child_person_id
         where k.church_id = a.church_id and k.status = 'present' and k.brought_by_person_id is not null and k.checked_in_at >= v_since;
      elsif a.action_code = 'kids_retirada' then
        return query select k.brought_by_person_id, 'kr:' || k.id,
            jsonb_build_object('crianca', coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)),
                               'hora', to_char(k.picked_up_at at time zone v_tz, 'HH24:MI'),
                               'quem', coalesce(nullif(btrim(q.preferred_name), ''), split_part(q.full_name, ' ', 1))), null::timestamptz
          from app.kids_checkins k
          join app.people p on p.id = k.child_person_id
          join app.people q on q.id = k.picked_up_by_person_id
         where k.church_id = a.church_id and k.status = 'picked_up' and k.brought_by_person_id is not null and k.picked_up_at >= v_since;
      elsif a.action_code = 'lv_convite_visita' then
        return query select j.person_id, 'lvj:' || j.id, '{}'::jsonb, null::timestamptz
          from app.life_home_journeys j
         where j.church_id = a.church_id and j.status in ('waiting_assignment','assigned','in_progress') and j.accepts_home_visit and j.created_at >= v_since;
      elsif a.action_code = 'treinamento_convite' then
        return query select tp.person_id, 'trn:' || m.id || ':' || tp.person_id,
            jsonb_build_object('treinamento', m.title,
              'data', to_char(case when m.recurrence = 'semanal' and m.first_date < v_today
                                   then m.first_date + (7 * ceil((v_today - m.first_date) / 7.0))::integer else m.first_date end, 'DD/MM'),
              'hora', coalesce(to_char(m.start_time, 'HH24:MI'), '')), null::timestamptz
          from app.training_meeting_participants tp join app.training_meetings m on m.id = tp.meeting_id
         where m.church_id = a.church_id and not coalesce(m.deleted, false) and tp.person_id is not null and tp.created_at >= v_since;
      elsif a.action_code = 'inst_agendamento' then
        return query select i.patient_person_id, 'ia:' || i.id,
            jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', coalesce(to_char(i.start_time, 'HH24:MI'), '')), null::timestamptz
          from app.institute_appointments i
         where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.patient_person_id is not null
           and i.appointment_date >= v_today and i.created_at >= v_since and not exists (select 1 from app.institute_agendas g where g.id = i.agenda_id and g.agenda_type = 'pastoral'); /* GAB_3 */
      elsif a.action_code = 'gab_agendamento' then /* GAB_3 */ return query select i.person_id, 'gab:' || i.id, jsonb_build_object('data', to_char(i.appointment_date, 'DD/MM'), 'hora', to_char(i.start_time, 'HH24:MI')), null::timestamptz from app.pastoral_appointments i where i.church_id = a.church_id and i.status in ('scheduled','confirmed') and i.person_id is not null and i.migrated_from is null and i.appointment_date >= v_today and i.created_at >= v_since; elsif a.action_code = 'est_comprovante' then
        return query
          select d.beneficiary_person_id, 'sd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.solidarity_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.patient_person_id, 'pd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.pharmacy_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.beneficiary_person_id, 'md:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.market_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since;
      elsif a.action_code = 'kids_renovar' then   -- KIDS_22
        return query select k.pessoa, k.ref, k.vars, null::timestamptz from private.kids_renovar_candidatos(a.church_id, v_today, v_tz) k
         where extract(hour from v_now_local) >= v_hour;
      elsif a.action_code = 'escala_lembrete' then
        return query select s.person_id, 'gma:' || s.id,
            jsonb_build_object('gc', regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i'),
              'funcao', case s.assignment_type when 'worship' then 'louvor' when 'preacher' then 'palavra' when 'final_prayer' then 'oração final'
                          when 'tithes_offerings' then 'dízimos e ofertas' when 'announcements' then 'avisos' when 'activity' then 'atividade'
                          else coalesce(nullif(btrim(s.title), ''), 'escala') end,
              'data', to_char(m.meeting_date, 'DD/MM'), 'hora', coalesce(to_char(m.starts_at, 'HH24:MI'), '')), null::timestamptz
          from app.growth_group_meeting_assignments s join app.growth_group_meetings m on m.id = s.meeting_id
          left join app.growth_groups g on g.id = m.growth_group_id
         where m.church_id = a.church_id and s.status = 'assigned' and s.person_id is not null and m.status in ('planned','open')
           and m.meeting_date >= v_today and s.created_at >= v_since;
      elsif a.action_code = 'kids_escala' then
        return query select st.person_id, 'kes:' || st.id,
            jsonb_build_object('sala', r.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id join app.church_events e on e.id = r.event_id
         where st.church_id = a.church_id and st.status = 'active' and e.status in ('planned','open') and e.starts_at > now() and st.created_at >= v_since;
      end if;

    elsif a.mode = 'scheduled' then
      if a.action_code = 'lv_visita_combinada' then
        return query select x.person_id, 'lvc:' || x.id || ':' || x.agreed_next_date,
            jsonb_build_object('data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select j.id, j.person_id, j.agreed_next_date, ((j.agreed_next_date + coalesce(j.agreed_next_time, time '19:00')) at time zone v_tz) ts
                  from app.life_home_journeys j
                 where j.church_id = a.church_id and j.status in ('assigned','in_progress') and j.agreed_next_date is not null) x
         where x.ts > now() and x.ts - v_lead <= now();
      elsif a.action_code = 'kids_renovar' then   -- KIDS_22
        return query select k.pessoa, k.ref, k.vars, null::timestamptz from private.kids_renovar_candidatos(a.church_id, v_today, v_tz) k
         where extract(hour from v_now_local) >= v_hour;
      elsif a.action_code = 'escala_lembrete' then
        return query select x.person_id, 'gmal:' || x.id,
            jsonb_build_object('gc', x.gc, 'funcao', x.funcao, 'data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select s.id, s.person_id, regexp_replace(coalesce(g.name, ''), '^\s*GC\s+', '', 'i') gc,
                       case s.assignment_type when 'worship' then 'louvor' when 'preacher' then 'palavra' when 'final_prayer' then 'oração final'
                         when 'tithes_offerings' then 'dízimos e ofertas' when 'announcements' then 'avisos' when 'activity' then 'atividade'
                         else coalesce(nullif(btrim(s.title), ''), 'escala') end funcao,
                       ((m.meeting_date + coalesce(m.starts_at, time '19:30')) at time zone v_tz) ts
                  from app.growth_group_meeting_assignments s join app.growth_group_meetings m on m.id = s.meeting_id
                  left join app.growth_groups g on g.id = m.growth_group_id
                 where m.church_id = a.church_id and s.status = 'assigned' and s.person_id is not null and m.status in ('planned','open')
                   and m.meeting_date >= v_today) x
         where x.ts > now() and x.ts - v_lead <= now();
      elsif a.action_code = 'kids_escala' then
        return query select st.person_id, 'kesl:' || st.id,
            jsonb_build_object('sala', r.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id join app.church_events e on e.id = r.event_id
         where st.church_id = a.church_id and st.status = 'active' and e.status in ('planned','open') and e.starts_at > now() and e.starts_at - v_lead <= now();
      elsif a.action_code = 'evento_lembrete' then
        return query select p.person_id, 'cep:' || p.id,
            jsonb_build_object('evento', e.name, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI'),
                               'local', coalesce(e.location_text, '')), null::timestamptz
          from app.church_event_participants p join app.church_events e on e.id = p.event_id
         where e.church_id = a.church_id and e.status in ('planned','open') and p.registration_status in ('registered','confirmed') and p.person_id is not null
           and e.starts_at > now() and e.starts_at - v_lead <= now();
      elsif a.action_code = 'treinamento_lembrete' then
        return query select tp.person_id, 'trnl:' || o.mid || ':' || tp.person_id || ':' || o.d,
            jsonb_build_object('treinamento', o.title, 'data', to_char(o.d, 'DD/MM'), 'hora', to_char(o.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select m.id mid, m.title, gs::date d, ((gs::date + coalesce(m.start_time, time '19:30')) at time zone v_tz) ts
                  from app.training_meetings m
                  cross join lateral generate_series(m.first_date::timestamp,
                         (case when m.recurrence = 'semanal'
                               then least(coalesce(m.until_date, m.first_date + 371), m.first_date + 7 * (coalesce(nullif(m.occurrence_count, 0), 53) - 1), v_today + 15)
                               else m.first_date end)::timestamp,
                         interval '7 days') gs
                 where m.church_id = a.church_id and not coalesce(m.deleted, false) and m.first_date is not null) o
          join app.training_meeting_participants tp on tp.meeting_id = o.mid and tp.person_id is not null
         where o.ts > now() and o.ts - v_lead <= now();
      elsif a.action_code = 'aniversario' then
        if v_now_local >= v_today + make_interval(hours => v_hour) then
          return query select distinct p.id, 'aniv:' || p.id || ':' || extract(year from v_today)::integer, '{}'::jsonb, null::timestamptz
            from app.people p join app.church_people cp on cp.person_id = p.id
           where cp.church_id = a.church_id and cp.status = 'active' and cp.ended_at is null
             and p.status = 'active' and p.anonymized_at is null and p.birth_date is not null
             and extract(month from p.birth_date) = extract(month from v_today) and extract(day from p.birth_date) = extract(day from v_today);
        end if;
      elsif a.action_code = 'financeiro_compromisso' then
        return query select fc.person_id, 'fci:' || i.id,
            jsonb_build_object('data', to_char(i.due_on, 'DD/MM'),
                               'valor', replace(to_char(i.expected_amount - i.received_amount, 'FM9999999990.00'), '.', ',')), null::timestamptz
          from app.financial_commitment_installments i join app.financial_commitments fc on fc.id = i.commitment_id
         where fc.church_id = a.church_id and i.status in ('pending','due_soon') and i.due_on >= v_today
           and ((i.due_on - ceil(extract(epoch from v_lead) / 86400.0)::integer) + make_interval(hours => v_hour)) <= v_now_local;
      end if;
    end if;
    return;
  end $function$;

CREATE OR REPLACE FUNCTION private.esc_from_inbound(p_church_id uuid, p_channel_id uuid, p_conv uuid, p_contact uuid, p_contact_person uuid, p_msg uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v text := lower(btrim(regexp_replace(coalesce(p_body, ''), '[[:space:].!,✅👍🙏😊*_]+$', ''))); v_ans text; q record; v_person uuid; v_n int; v_txt text; v_lista text; r record; v_tz text;
begin
  if v ~ '^[*_ ]*(1|sim|confirmo|confirmado|confirmada)$' then v_ans := 'confirmed';
  elsif v ~ '^[*_ ]*(2|nao|não|nao posso|não posso|nao poderei|não poderei)$' then v_ans := 'declined';
  else return null; end if;
  select s.action_code, s.person_id, m.metadata into q
    from app.atend_messages m join app.atend_conversations c on c.id = m.conversation_id left join app.atend_auto_sends s on s.message_id = m.id
   where c.contact_id = p_contact and c.church_id = p_church_id and m.direction = 'out' and m.delivery_status in ('sent','delivered','read')
     and m.created_at > now() - interval '7 days' and (m.metadata ?| array['rsvp','comresp'] or s.action_code in ('kids_escala','min_escala'))
   order by m.created_at desc limit 1;
  if not found or q.action_code is null or q.action_code not in ('kids_escala','min_escala') then return null; end if;
  v_person := coalesce(q.person_id, p_contact_person);
  if v_person is null then return null; end if;
  v_tz := private.v39_min_tz(p_church_id);

  create temp table _pend on commit drop as
    select 'min'::text as tipo, s.id, s.ministry_id, e.id as ev, e.starts_at, mi.name as nome
      from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries mi on mi.id = s.ministry_id
     where s.church_id = p_church_id and s.person_id = v_person and s.status = 'active' and s.response_status = 'pending' and s.published_at is not null and e.starts_at > now() and e.status not in ('completed','cancelled')
    union all
    select 'kids', s.id, e.ministry_id, e.id, e.starts_at, 'Kids · ' || kr.name
      from app.kids_event_room_staff s join app.kids_event_rooms kr on kr.id = s.event_room_id join app.church_events e on e.id = kr.event_id
     where s.church_id = p_church_id and s.person_id = v_person and s.status = 'active' and s.response_status = 'pending' and s.published_at is not null and e.starts_at > now() and e.status not in ('completed','cancelled');
  select count(*), string_agg(to_char(starts_at at time zone v_tz, 'DD/MM HH24:MI') || ' ' || nome, E'\n' order by starts_at) into v_n, v_lista from _pend;
  if v_n = 0 then drop table _pend; return null; end if;

  if v_ans = 'declined' and v_n > 1 then
    v_txt := 'Você tem ' || v_n || ' escalas esperando resposta:' || E'\n' || v_lista || E'\nAbra o app 2Gather, em "Minhas escalas", e marque em qual não pode.';
  else
    for r in select * from _pend loop
      if r.tipo = 'min' then
        update app.ministry_event_staff set response_status = v_ans, responded_at = now(), decline_reason = case when v_ans = 'declined' then 'Informado pelo WhatsApp' end where id = r.id;
      else
        update app.kids_event_room_staff set response_status = v_ans, responded_at = now(), decline_reason = case when v_ans = 'declined' then 'Informado pelo WhatsApp' end where id = r.id;
      end if;
      if v_ans = 'declined' then
        perform private.v39_kids_notify_leaders(p_church_id, r.ministry_id, case r.tipo when 'min' then 'min_escala_recusa' else 'kids_escala_recusa' end, 'Voluntário não pode na escala',
          (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_person) || ' respondeu pelo WhatsApp que não pode em ' || to_char(r.starts_at at time zone v_tz, 'DD/MM HH24:MI') || ' (' || r.nome || ').',
          case r.tipo when 'min' then 'ministry_event_staff' else 'kids_event_room_staff' end, r.id, jsonb_build_object('event_id', r.ev, 'ministry_id', r.ministry_id));
      end if;
    end loop;
    v_txt := case when v_ans = 'confirmed' then 'Escala confirmada. Obrigado! 🙏' || E'\n' else 'Tudo bem, avisamos a liderança que você não pode:' || E'\n' end || v_lista;
  end if;
  drop table _pend;
  update app.atend_messages set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('escResposta', v_ans) where id = p_msg;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (p_church_id, p_channel_id, p_conv, 'out', 'system', 'text', v_txt, 'pending', now(), jsonb_build_object('escAviso', true));
  return jsonb_build_object('origem', 'escala', 'resposta', v_ans, 'pendentes', v_n, 'pessoaId', v_person);
end $function$;

CREATE OR REPLACE FUNCTION private.esc_notify_wa()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare e app.church_events; m app.ministries; v_tz text;
begin
  begin
    select * into e from app.church_events where id = new.event_id;
    select * into m from app.ministries where id = new.ministry_id;
    if new.status = 'active' and new.response_status = 'pending' and new.published_at is not null and e.starts_at > now() then
      v_tz := private.v39_min_tz(new.church_id);
      perform private.atend_dispatch(new.church_id, 'min_escala', new.person_id, 'esc:' || new.id,
        jsonb_build_object('ministerio', m.name, 'funcao', new.staff_role, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null);
    end if;
  exception when others then null;
  end;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION private.v39_min_staff_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_nome text := private.v39_min_nome(new.person_id); v_acao text; v_det text;
begin
  if new.published_at is null then return new;   -- MIN_ESC_6: rascunho nao aparece no historico
  elsif tg_op = 'INSERT' then v_acao := 'escalou';
  elsif old.published_at is null then v_acao := 'escalou';
  elsif new.status <> old.status then v_acao := case when new.status = 'active' then 'escalou' else 'retirou da escala' end;
  elsif new.response_status is distinct from old.response_status then
    v_acao := case new.response_status when 'confirmed' then 'confirmou' when 'declined' then 'não pode' else 'voltou a aguardar' end;
  else return new; end if;
  v_det := v_nome || coalesce(' · ' || new.staff_role, '');
  perform private.v39_min_log(new.church_id, new.ministry_id, new.event_id, v_acao, v_det);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_members(p_church_id uuid, p_ministry_id uuid, p_incluir_encerrados boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_role text := private.v39_min_need(p_church_id, p_ministry_id, 'ministries.view'); v_lead boolean;
begin
  v_lead := v_role in ('admin','leader');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', mm.id, 'pessoaId', mm.person_id, 'nome', private.v39_min_person_name(pe), 'tipo', mm.membership_type, 'status', mm.status,
             'desde', mm.approved_at, 'pausadoEm', mm.paused_at, 'motivoPausa', case when v_lead then mm.pause_reason end,
             'encerradoEm', mm.ended_at, 'motivoEncerramento', case when v_lead then mm.end_reason end,
             'temLogin', exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                                  where ua.person_id = mm.person_id and ua.status = 'active' and cua.church_id = p_church_id and cua.status = 'active'),
             'principalId', mm.primary_function_id,
             'funcoes', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'nome', f.name) order by (f.id = mm.primary_function_id) desc nulls last, mf.created_at, lower(f.name))
                                    from app.ministry_member_functions mf join app.ministry_functions f on f.id = mf.function_id
                                   where mf.membership_id = mm.id and mf.status = 'approved'), '[]'::jsonb))
           order by case mm.membership_type when 'leader' then 0 when 'assistant' then 1 when 'coordinator' then 2 else 3 end,
                    case mm.status when 'active' then 0 when 'paused' then 1 else 2 end, lower(pe.full_name))
      from app.ministry_memberships mm join app.people pe on pe.id = mm.person_id
     where mm.ministry_id = p_ministry_id and mm.church_id = p_church_id
       and (mm.status = 'active' or (v_lead and mm.status = 'paused')
            or (v_lead and coalesce(p_incluir_encerrados, false) and mm.status in ('ended','cancelled','rejected')))), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_transfer_respond(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; t app.ministry_staff_transfers; s app.ministry_event_staff; e app.church_events;
  v_aceita boolean := coalesce((nullif(p->>'aceita', ''))::boolean, false); v_motivo text := nullif(btrim(p->>'motivo'), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into t from app.ministry_staff_transfers where id = nullif(p->>'transferenciaId', '')::uuid and church_id = p_church_id for update;
  if t.id is null or t.status <> 'pending_target' then perform app.raise_domain_error('MIN_TRANSFER_NOT_FOUND', 'Troca nao encontrada ou ja respondida'); end if;
  if t.to_person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So quem recebe responde'); end if;
  if not v_aceita and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into s from app.ministry_event_staff where id = t.staff_id;
  select * into e from app.church_events where id = s.event_id;
  if v_aceita then
    if s.status <> 'active' or e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'A escala nao esta mais ativa'); end if;
    if not private.v39_min_esc_na_equipe(s.ministry_id, v_pes) then perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Voce nao esta mais na equipe'); end if;
    if s.function_id is not null and not exists (select 1 from app.ministry_memberships mm join app.ministry_member_functions mf on mf.membership_id = mm.id where mm.ministry_id = s.ministry_id and mm.person_id = v_pes and mm.status = 'active' and mf.function_id = s.function_id and mf.status = 'approved') then perform app.raise_domain_error('MIN_TRANSFER_NO_FUNCTION', 'Quem recebe nao tem essa funcao cadastrada'); end if;
  update app.ministry_staff_transfers set status = 'pending_leader', target_responded_at = now() where id = t.id;
    perform private.v39_kids_notify_leaders(p_church_id, s.ministry_id, 'min_transferencia_autorizar', 'Troca de escala para autorizar',
              private.v39_min_nome(t.from_person_id) || ' → ' || private.v39_min_nome(t.to_person_id) || ': ' || private.v39_min_esc_label(e) || ' (' || s.staff_role || ').',
              'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  else
    update app.ministry_staff_transfers set status = 'rejected', target_responded_at = now(), target_decline_reason = left(v_motivo, 500) where id = t.id;
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_recusada', 'Troca de escala recusada',
              private.v39_min_nome(t.to_person_id) || ' não pode assumir ' || private.v39_min_esc_label(e) || '. Motivo: ' || v_motivo,
              'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  end if;
  perform private.v39_kids_audit(p_church_id, 'status_change', case when v_aceita then 'min_transfer_target_accepted' else 'min_transfer_target_declined' end,
            'ministry_staff_transfers', t.id, v_pes, 'standard', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', t.id, 'status', case when v_aceita then 'pending_leader' else 'rejected' end);
end $function$;

CREATE OR REPLACE FUNCTION app.v39_min_transfer_decide(p_church_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare
  v_me uuid := app.current_user_account_id(); t app.ministry_staff_transfers; s app.ministry_event_staff; s2 app.ministry_event_staff; e app.church_events;
  v_aprova boolean := coalesce((nullif(p->>'aprova', ''))::boolean, false); v_motivo text := nullif(btrim(p->>'motivo'), ''); v_rot text; v_meta jsonb;
begin
  select * into t from app.ministry_staff_transfers where id = nullif(p->>'transferenciaId', '')::uuid and church_id = p_church_id for update;
  if t.id is null then perform app.raise_domain_error('MIN_TRANSFER_NOT_FOUND', 'Troca nao encontrada'); end if;
  select * into s from app.ministry_event_staff where id = t.staff_id;
  perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');
  if t.status <> 'pending_leader' then perform app.raise_domain_error('MIN_TRANSFER_NOT_READY', 'A troca ainda nao foi aceita (ou ja foi decidida)'); end if;
  if not v_aprova and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into e from app.church_events where id = s.event_id;
  v_rot := private.v39_min_esc_label(e) || ' (' || s.staff_role || ')';
  v_meta := jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id);
  if v_aprova then
    if s.status <> 'active' or e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'A escala nao esta mais ativa'); end if;
    if not private.v39_min_esc_na_equipe(s.ministry_id, t.to_person_id) or not private.v39_min_tem_app(p_church_id, t.to_person_id) then
      perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Quem recebe saiu da equipe ou perdeu o acesso');
    end if;
    if exists (select 1 from app.ministry_event_staff x where x.event_id = e.id and x.person_id = t.to_person_id and x.status = 'active') then
      perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Esta pessoa ja esta na escala deste evento');
    end if;
    if s.function_id is not null and not exists (select 1 from app.ministry_memberships mm join app.ministry_member_functions mf on mf.membership_id = mm.id where mm.ministry_id = s.ministry_id and mm.person_id = t.to_person_id and mm.status = 'active' and mf.function_id = s.function_id and mf.status = 'approved') then perform app.raise_domain_error('MIN_TRANSFER_NO_FUNCTION', 'Quem recebe nao tem essa funcao cadastrada'); end if;
  -- primeiro fecha a troca: o gatilho de saída da escala cancela só as que ainda estiverem abertas
    insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, function_id, staff_role, response_status, responded_at, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, s.ministry_id, e.id, t.to_person_id, s.function_id, s.staff_role, 'confirmed', now(), v_me, v_me) returning * into s2;
    update app.ministry_staff_transfers set status = 'approved', leader_responded_at = now(), leader_user_account_id = v_me, leader_reason = left(v_motivo, 500), new_staff_id = s2.id where id = t.id;
    update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = left('Passada para ' || private.v39_min_nome(t.to_person_id), 500), updated_by_user_account_id = v_me where id = s.id;
    perform private.v39_notify(p_church_id, t.to_person_id, 'min_transferencia_aprovada', 'Escala assumida', 'O líder autorizou: agora você está em ' || v_rot || '.', 'ministry_event_staff', s2.id, v_meta);
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_aprovada', 'Troca de escala autorizada', 'Você saiu de ' || v_rot || '.', 'ministry_staff_transfers', t.id, v_meta);
  else
    update app.ministry_staff_transfers set status = 'rejected', leader_responded_at = now(), leader_user_account_id = v_me, leader_reason = left(v_motivo, 500) where id = t.id;
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_recusada', 'Troca de escala não autorizada', v_rot || ': o líder não autorizou. Motivo: ' || v_motivo, 'ministry_staff_transfers', t.id, v_meta);
    perform private.v39_notify(p_church_id, t.to_person_id, 'min_transferencia_recusada', 'Troca de escala não autorizada', v_rot || ': o líder não autorizou. Motivo: ' || v_motivo, 'ministry_staff_transfers', t.id, v_meta);
  end if;
  perform private.v39_kids_audit(p_church_id, 'approval', case when v_aprova then 'min_transfer_approved' else 'min_transfer_rejected' end,
            'ministry_staff_transfers', t.id, t.to_person_id, 'standard', v_motivo, jsonb_build_object('new_staff_id', s2.id));
  return jsonb_build_object('ok', true, 'id', t.id, 'status', case when v_aprova then 'approved' else 'rejected' end);
end $function$;


create or replace function app.v39_min_member_primary_set(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare v_min uuid := nullif(p->>'ministerioId','')::uuid; v_pes uuid := nullif(p->>'pessoaId','')::uuid; v_fid uuid := nullif(p->>'funcaoId','')::uuid; mm app.ministry_memberships;
begin
  perform private.v39_min_esc_need(p_church_id, v_min, 'leader');
  select * into mm from app.ministry_memberships where church_id = p_church_id and ministry_id = v_min and person_id = v_pes and status in ('active','paused') limit 1;
  if mm.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_MEMBER', 'A pessoa precisa estar na equipe do ministerio'); end if;
  if v_fid is not null and not exists (select 1 from app.ministry_member_functions mf where mf.membership_id = mm.id and mf.function_id = v_fid and mf.status = 'approved') then
    perform app.raise_domain_error('MIN_FUNCTION_NOT_OF_PERSON', 'A pessoa nao tem essa funcao cadastrada');
  end if;
  update app.ministry_memberships set primary_function_id = v_fid, updated_by_user_account_id = app.current_user_account_id() where id = mm.id;
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_member_primary_set', 'ministries', v_min, null, 'standard', null, jsonb_build_object('person_id', v_pes, 'function_id', v_fid));
  return jsonb_build_object('ok', true);
end $function$;
revoke all on function app.v39_min_member_primary_set(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_member_primary_set(uuid, jsonb) to authenticated;

-- "nunca junto com": vale para qualquer caminho (escala manual, gerada, troca). Conferido no fim da transacao.
create or replace function private.v39_min_never_together()
 returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare v_ev uuid; v_min uuid; v_pes uuid; v_outro uuid;
begin
  if tg_table_name = 'ministry_event_staff' then
    select s.event_id, s.ministry_id, s.person_id into v_ev, v_min, v_pes from app.ministry_event_staff s where s.id = new.id and s.status = 'active';
    if v_pes is null then return null; end if;
    select o.person_id into v_outro from app.ministry_event_staff o
     where o.event_id = v_ev and o.status = 'active' and o.person_id <> v_pes and exists (
       select 1 from app.ministry_schedule_rules r where r.ministry_id = v_min
          and ((r.person_id = v_pes and o.person_id = any (r.never_with)) or (r.person_id = o.person_id and v_pes = any (r.never_with)))) limit 1;
  else
    select k.event_id, ev.ministry_id, s.person_id into v_ev, v_min, v_pes from app.kids_event_room_staff s
      join app.kids_event_rooms k on k.id = s.event_room_id join app.church_events ev on ev.id = k.event_id where s.id = new.id and s.status = 'active';
    if v_pes is null then return null; end if;
    select o.person_id into v_outro from app.kids_event_room_staff o join app.kids_event_rooms k on k.id = o.event_room_id
     where k.event_id = v_ev and o.status = 'active' and o.person_id <> v_pes and exists (
       select 1 from app.ministry_schedule_rules r where r.ministry_id = v_min
          and ((r.person_id = v_pes and o.person_id = any (r.never_with)) or (r.person_id = o.person_id and v_pes = any (r.never_with)))) limit 1;
  end if;
  if v_outro is not null then
    perform app.raise_domain_error('MIN_NEVER_TOGETHER', private.v39_min_nome(v_pes) || ' e ' || private.v39_min_nome(v_outro) || ' estao marcados como "nunca junto"');
  end if;
  return null;
end $function$;
revoke all on function private.v39_min_never_together() from public, anon, authenticated;
drop trigger if exists trg_v39_min_never_together on app.ministry_event_staff;
create constraint trigger trg_v39_min_never_together after insert or update of person_id, status on app.ministry_event_staff
  deferrable initially deferred for each row execute function private.v39_min_never_together();
drop trigger if exists trg_v39_kids_never_together on app.kids_event_room_staff;
create constraint trigger trg_v39_kids_never_together after insert or update of person_id, status on app.kids_event_room_staff
  deferrable initially deferred for each row execute function private.v39_min_never_together();

drop trigger if exists esc_notify_wa_publicar on app.ministry_event_staff;
create trigger esc_notify_wa_publicar after update of published_at on app.ministry_event_staff
  for each row when (old.published_at is null and new.published_at is not null) execute function private.esc_notify_wa();

do $t$
declare
  v_church uuid; v_min uuid; v_ev uuid; v_lid_auth uuid; v_p1 uuid; v_p2 uuid; v_p1_auth uuid; f1 uuid; f2 uuid; r jsonb; v_s1 uuid; n int; v_ok boolean; v_err text;
begin
  -- ministerio (nao Kids) com lider com acesso, 2 voluntarios com acesso e um culto futuro
  select m.church_id, m.id, ua.auth_user_id into v_church, v_min, v_lid_auth
    from app.ministries m join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type = 'leader'
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = m.church_id and cua.status = 'active'
   where m.kind <> 'kids' and m.status = 'active'
     and (select count(*) from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
            join app.church_user_access c on c.user_account_id = u.id and c.church_id = m.church_id and c.status = 'active'
           where x.ministry_id = m.id and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator')) >= 2
     and exists (select 1 from app.church_events e where e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now()) limit 1;
  if v_min is null then raise exception 'sem ministerio para o teste'; end if;
  select x.person_id, u.auth_user_id into v_p1, v_p1_auth from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_church and c.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') limit 1;
  select x.person_id into v_p2 from app.ministry_memberships x join app.user_accounts u on u.person_id = x.person_id and u.status = 'active'
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_church and c.status = 'active'
   where x.ministry_id = v_min and x.status = 'active' and x.membership_type not in ('leader','assistant','coordinator') and x.person_id <> v_p1 limit 1;
  select e.id into v_ev from app.church_events e where e.ministry_id = v_min and e.status in ('planned','open') and e.starts_at > now() order by e.starts_at desc limit 1;
  update app.ministry_event_staff set status = 'removed', removed_at = now() where event_id = v_ev and status = 'active';
  delete from app.ministry_schedule_rules where ministry_id = v_min and (person_id in (v_p1, v_p2));
  insert into app.ministry_functions (ministry_id, name, code) values (v_min, 'ZZ F1', 'zzf1') returning id into f1;
  insert into app.ministry_functions (ministry_id, name, code) values (v_min, 'ZZ F2', 'zzf2') returning id into f2;
  insert into app.ministry_member_functions (membership_id, function_id, status, approved_at, approved_by_user_account_id)
    select id, f1, 'approved', now(), (select id from app.user_accounts where auth_user_id = v_lid_auth) from app.ministry_memberships where ministry_id = v_min and person_id in (v_p1, v_p2) and status = 'active';
  insert into app.ministry_member_functions (membership_id, function_id, status, approved_at, approved_by_user_account_id)
    select id, f2, 'approved', now() + interval '1 second', (select id from app.user_accounts where auth_user_id = v_lid_auth) from app.ministry_memberships where ministry_id = v_min and person_id = v_p1 and status = 'active';

  perform set_config('request.jwt.claim.sub', v_lid_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid_auth, 'role', 'authenticated')::text, true);
  -- T1 rascunho: sem aviso e sem historico
  r := app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false,
         'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f1))));
  select id into v_s1 from app.ministry_event_staff where event_id = v_ev and person_id = v_p1 and status = 'active';
  if (select published_at from app.ministry_event_staff where id = v_s1) is not null then raise exception 'T1 nao ficou rascunho'; end if;
  if exists (select 1 from app.notifications where source_id = v_s1) then raise exception 'T1 avisou no rascunho'; end if;
  if exists (select 1 from app.ministry_event_log where event_id = v_ev and detail like '%ZZ F1%') then raise exception 'T1 historico no rascunho'; end if;
  if not (r->'equipe'->0->>'rascunho')::boolean then raise exception 'T1 lider nao ve rascunho'; end if;
  r := app.v39_min_schedule_summary(v_church, v_min);
  if coalesce((select (x->>'rascunhos')::int from jsonb_array_elements(r) x where x->>'eventoId' = v_ev::text), 0) <> 1 then raise exception 'T1 resumo do lider'; end if;
  -- T2 voluntario nao ve nem responde
  perform set_config('request.jwt.claim.sub', v_p1_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_p1_auth, 'role', 'authenticated')::text, true);
  if app.v39_min_my_schedule(v_church)::text like '%' || v_s1 || '%' then raise exception 'T2 apareceu em minhas escalas'; end if;
  if jsonb_array_length(app.v39_min_event_staff(v_church, v_min, v_ev)->'equipe') <> 0 then raise exception 'T2 equipe visivel'; end if;
  if exists (select 1 from jsonb_array_elements(app.v39_min_schedule_summary(v_church, v_min)) x where x->>'eventoId' = v_ev::text) then raise exception 'T2 resumo visivel'; end if;
  v_ok := false;
  begin perform app.v39_min_schedule_respond(v_church, jsonb_build_object('staffId', v_s1, 'resposta', 'confirmed')); exception when others then v_ok := true; v_err := sqlerrm; end;
  if not v_ok then raise exception 'T2 respondeu rascunho'; end if;
  -- T3 publicar avisa e passa a valer
  perform set_config('request.jwt.claim.sub', v_lid_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid_auth, 'role', 'authenticated')::text, true);
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', true,
         'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f1))));
  select count(*) into n from app.notifications where source_id = v_s1 and notification_type = 'min_escala';
  if n < 1 then raise exception 'T3 publicar nao avisou'; end if;
  if not exists (select 1 from app.ministry_event_log where event_id = v_ev and action = 'escalou' and detail like '%ZZ F1%') then raise exception 'T3 sem historico'; end if;
  perform set_config('request.jwt.claim.sub', v_p1_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_p1_auth, 'role', 'authenticated')::text, true);
  if app.v39_min_my_schedule(v_church)::text not like '%' || v_s1 || '%' then raise exception 'T3 nao apareceu'; end if;
  perform set_config('request.jwt.claim.sub', v_lid_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_lid_auth, 'role', 'authenticated')::text, true);
  -- T4 funcao que a pessoa nao tem
  v_ok := false;
  begin
    perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false,
      'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f1), jsonb_build_object('pessoaId', v_p2, 'funcaoId', f2))));
  exception when others then v_ok := sqlerrm = 'MIN_FUNCTION_NOT_OF_PERSON'; v_err := sqlerrm; end;
  if not v_ok then raise exception 'T4 aceitou funcao de outro: %', v_err; end if;
  -- T5 nunca junto
  insert into app.ministry_schedule_rules (church_id, ministry_id, person_id, never_with) values (v_church, v_min, v_p1, array[v_p2]);
  set constraints all immediate;
  v_ok := false;
  begin
    perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false,
      'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f1), jsonb_build_object('pessoaId', v_p2, 'funcaoId', f1))));
  exception when others then v_ok := sqlerrm = 'MIN_NEVER_TOGETHER'; v_err := sqlerrm; end;
  if not v_ok then raise exception 'T5 deixou juntar: %', v_err; end if;
  -- T6 trocar um pelo outro na mesma gravacao continua permitido
  set constraints all deferred;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'publicar', false,
      'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p2, 'funcaoId', f1))));
  set constraints all immediate;
  -- T7 rascunho retirado nao avisa; chamada antiga (sem publicar) segue publicando
  if exists (select 1 from app.notifications where notification_type = 'min_escala_removida' and source_id in (select id from app.ministry_event_staff where event_id = v_ev and person_id = v_p2)) then raise exception 'T7 avisou retirada'; end if;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p2, 'funcaoId', f1))));
  if exists (select 1 from app.ministry_event_staff where event_id = v_ev and status = 'active' and published_at is null) then raise exception 'T7 chamada antiga ficou rascunho'; end if;
  -- T8 funcao principal vem primeiro
  perform app.v39_min_member_primary_set(v_church, jsonb_build_object('ministerioId', v_min, 'pessoaId', v_p1, 'funcaoId', f2));
  r := app.v39_min_members(v_church, v_min, false);
  if (select x->'funcoes'->0->>'id' from jsonb_array_elements(r) x where x->>'pessoaId' = v_p1::text) <> f2::text then raise exception 'T8 principal nao veio primeiro'; end if;
  -- T10 troca: quem recebe precisa da mesma funcao
  delete from app.ministry_schedule_rules where ministry_id = v_min and person_id = v_p1;
  perform app.v39_min_event_staff_set(v_church, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p1, 'funcaoId', f2))));
  select id into v_s1 from app.ministry_event_staff where event_id = v_ev and person_id = v_p1 and status = 'active';
  perform set_config('request.jwt.claim.sub', v_p1_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_p1_auth, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform app.v39_min_transfer_request(v_church, jsonb_build_object('staffId', v_s1, 'paraPessoaId', v_p2));
  exception when others then v_ok := sqlerrm = 'MIN_TRANSFER_NO_FUNCTION'; v_err := sqlerrm; end;
  if not v_ok then raise exception 'T10 passou para quem nao tem a funcao: %', v_err; end if;
  -- T9 lembretes e disparo seguem executando
  perform private.v39_min_schedule_reminders();
  raise exception 'TESTE MIN_ESC_6 CONCLUIDO (nada foi gravado): T1 a T10 ok';
end $t$;
