-- CULTO_FECHA_1: aviso no app e WhatsApp do fechamento do culto pendente. Aplicar depois do teste com rollback. WhatsApp nasce DESLIGADO.
do $a$
begin
  -- ponto novo em Mensagens > envios automaticos; nasce desligado (manual)
  insert into app.atend_automation_catalog (code, name, description, source_module, trigger_kind, modes_allowed, default_mode, default_template,
    default_frequency, default_lead_hours, min_interval_hours, variables, sort_order, listed, is_active)
  values ('culto_fechar', 'Fechamento do culto pendente', 'WhatsApp 2 horas depois do fim do culto ou evento para quem ainda não informou a presença ou os valores.',
    'atendimento', 'event', array['manual','automatic'], 'manual',
    'Oi, {nome}! Um lembrete: falta informar {falta} de {culto}. É só abrir o 2Gather e tocar em Preencher: https://2gather.app.br/app/',
    'once', 0, 1, array['nome','culto','falta'], 91, true, true);

  -- quem precisa preencher o que (cultos e eventos terminados nas últimas 24 h, ainda editáveis)
  create function private.v39_culto_fecha_pendentes(p_agora timestamptz)
  returns table (church_id uuid, event_id uuid, titulo text, fim timestamptz, account_id uuid, person_id uuid, falta text)
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    with ev as (
      select e.id, e.church_id, e.name, coalesce(e.ends_at, e.starts_at + interval '2 hours') as fim,
             s.attendance_total is null as sem_presenca,
             s.tithe_amount is null and s.offering_amount is null and s.other_amount is null as sem_valores
        from app.church_events e
        left join app.church_event_summaries s on s.source = 'church_events' and s.record_id = e.id
       where e.ministry_id is null and e.status <> 'cancelled' and e.event_type <> 'Outro'
         and coalesce(e.ends_at, e.starts_at + interval '2 hours') <= p_agora
         and coalesce(e.ends_at, e.starts_at + interval '2 hours') > p_agora - interval '24 hours'
    ), q as (
      select distinct ev.church_id, ev.id, ev.name, ev.fim, u.id as conta, u.person_id,
             ev.sem_presenca and (private.v39_pode_conta(ev.church_id, u.id, 'worship.create')
                                  or private.v39_pode_conta(ev.church_id, u.id, 'worship.update')) as p,
             ev.sem_valores and private.v39_pode_conta(ev.church_id, u.id, 'worship.financial.report') as v
        from ev
        join app.church_user_access c on c.church_id = ev.church_id and c.status = 'active'
        join app.user_accounts u on u.id = c.user_account_id and u.status = 'active'
       where ev.sem_presenca or ev.sem_valores
    )
    select q.church_id, q.id, q.name, q.fim, q.conta, q.person_id,
           concat_ws(' e ', case when q.p then 'a presença' end, case when q.v then 'os valores' end)
      from q where q.p or q.v
  $f$;

  create function private.v39_culto_fecha_tick(p_agora timestamptz default now()) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare r record; v_r text; v_app int := 0; v_wa int := 0; v_lidos int := 0;
  begin
    if not pg_try_advisory_xact_lock(hashtextextended('v39_culto_fecha', 0)) then return 'ocupado'; end if;

    -- quem já preencheu (ou o culto foi cancelado) não precisa mais do aviso
    update app.notifications n set status = 'read', read_at = now()
     where n.notification_type = 'culto_fechar' and n.status = 'unread'
       and (n.metadata->>'fim')::timestamptz > p_agora - interval '24 hours'
       and not exists (select 1 from private.v39_culto_fecha_pendentes(p_agora) x
                        where x.event_id = n.source_id and x.account_id = n.user_account_id);
    get diagnostics v_lidos = row_count;

    -- aviso no app (e no celular): quando o culto termina e, se continuar faltando, um último depois de 20 h
    if extract(hour from p_agora at time zone 'America/Sao_Paulo') between 7 and 21 then
      insert into app.notifications (church_id, user_account_id, notification_type, title, body, source_type, source_id, priority, status, metadata)
      select x.church_id, x.account_id, 'culto_fechar',
             case when m.m = 'ultimo' then 'Último aviso: o culto vai travar' else 'Falta fechar o culto' end,
             left('Informe ' || x.falta || ' de ' || x.titulo || ' (' || to_char(x.fim at time zone 'America/Sao_Paulo', 'DD/MM') || ').', 1000),
             'church_event', x.event_id, 'normal', 'unread', jsonb_build_object('m', m.m, 'fim', x.fim)
        from private.v39_culto_fecha_pendentes(p_agora) x
        cross join lateral (select case when x.fim <= p_agora - interval '20 hours' then 'ultimo' else 'fim' end as m) m
       where not exists (select 1 from app.notifications n where n.notification_type = 'culto_fechar' and n.source_id = x.event_id
                            and n.user_account_id = x.account_id and n.metadata->>'m' = m.m);
      get diagnostics v_app = row_count;
    end if;

    -- WhatsApp: 2 h depois, das 9h às 20h, só na igreja que ligou o envio; um por pessoa e culto
    if extract(hour from p_agora at time zone 'America/Sao_Paulo') between 9 and 19 then
      for r in
        select x.*, a.action_code from private.v39_culto_fecha_pendentes(p_agora) x
          join app.atend_automations a on a.church_id = x.church_id and a.action_code = 'culto_fechar' and a.mode = 'automatic'
          left join app.atend_settings s on s.church_id = x.church_id
         where x.fim <= p_agora - interval '2 hours' and not coalesce(s.auto_paused, false)
           and exists (select 1 from app.atend_channels k where k.church_id = x.church_id and k.is_active
                          and k.provider <> 'simulador' and k.connection_status = 'connected')
         order by x.fim limit 100
      loop
        v_r := private.atend_dispatch(r.church_id, r.action_code, r.person_id, 'cf:' || r.event_id || ':' || r.account_id,
                 jsonb_build_object('culto', r.titulo, 'falta', r.falta), null);
        if v_r = 'enfileirada' then v_wa := v_wa + 1; end if;
      end loop;
    end if;
    return 'app:' || v_app || ' whatsapp:' || v_wa || ' lidos:' || v_lidos;
  end $f$;

  revoke all on function private.v39_culto_fecha_pendentes(timestamptz), private.v39_culto_fecha_tick(timestamptz) from public, anon, authenticated;
  perform cron.schedule('v39-culto-fecha', '*/30 * * * *', 'select private.v39_culto_fecha_tick()');
end $a$;
