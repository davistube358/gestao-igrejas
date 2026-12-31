-- CULTO_FECHA_1: TESTE COM ROLLBACK (termina em erro de propósito; nada é gravado).
do $t$
declare v_ig uuid; v_hoje timestamptz; v_ev uuid; v_outro uuid; v_canc uuid; v_p int; v_n int; v_n2 int; v_x int; v_r1 text; v_r2 text; v_wa text := 'sem pessoa';
  v_res text; v_pres int; v_val int; v_sem int; v_pessoa uuid; v_conta uuid;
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

  select id into v_ig from app.churches where name ilike 'Igreja Demonstra%' limit 1;
  v_hoje := ((now() at time zone 'America/Sao_Paulo')::date + time '15:00') at time zone 'America/Sao_Paulo';
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ig, 'TESTE culto', 'Culto', v_hoje - interval '5 hours', v_hoje - interval '3 hours', 'open') returning id into v_ev;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ig, 'TESTE acao', 'Outro', v_hoje - interval '5 hours', v_hoje - interval '3 hours', 'planned') returning id into v_outro;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ig, 'TESTE antigo', 'Culto', v_hoje - interval '40 hours', v_hoje - interval '38 hours', 'open') returning id into v_canc;

  -- T1: só o culto recente entra
  select count(*), count(*) filter (where falta like '%presença%'), count(*) filter (where falta like '%valores%')
    into v_p, v_pres, v_val from private.v39_culto_fecha_pendentes(v_hoje) where event_id = v_ev;
  select count(*) into v_x from private.v39_culto_fecha_pendentes(v_hoje) where event_id in (v_outro, v_canc);
  if v_p = 0 or v_x <> 0 then raise exception 'T1 falhou: pendentes=% indevidos=%', v_p, v_x; end if;

  -- T2: cada pendente recebe um aviso, e só um
  v_r1 := private.v39_culto_fecha_tick(v_hoje);
  v_r2 := private.v39_culto_fecha_tick(v_hoje + interval '30 minutes');
  select count(*) into v_n from app.notifications where source_id = v_ev and notification_type = 'culto_fechar';
  if v_n <> v_p then raise exception 'T2 falhou: avisos=% pendentes=% (% / %)', v_n, v_p, v_r1, v_r2; end if;

  -- T3: último aviso depois de 20 h
  perform private.v39_culto_fecha_tick(v_hoje + interval '18 hours');
  select count(*) into v_n2 from app.notifications where source_id = v_ev and metadata->>'m' = 'ultimo';
  if v_n2 <> v_p then raise exception 'T3 falhou: ultimos=% pendentes=%', v_n2, v_p; end if;

  -- T4: preenchido (presença e zero oferta) = ninguém pendente e avisos marcados como lidos
  insert into app.church_event_summaries (source, record_id, church_id, attendance_total, tithe_amount, offering_amount, other_amount)
  values ('church_events', v_ev, v_ig, 50, 0, 0, 0);
  perform private.v39_culto_fecha_tick(v_hoje + interval '18 hours');
  select count(*) into v_sem from app.notifications where source_id = v_ev and status = 'unread';
  if v_sem <> 0 or exists (select 1 from private.v39_culto_fecha_pendentes(v_hoje) where event_id = v_ev) then
    raise exception 'T4 falhou: nao lidos=%', v_sem; end if;

  -- T5: WhatsApp desligado não enfileira; ligado, o despacho responde (nada é enviado: tudo é desfeito)
  delete from app.church_event_summaries where record_id = v_ev;
  if exists (select 1 from app.atend_dispatch_facts where action_code = 'culto_fechar') then raise exception 'T5 falhou: enfileirou desligado'; end if;
  insert into app.atend_automations (church_id, action_code, template, frequency, min_interval_hours, mode, enabled, active_since)
  select v_ig, code, default_template, default_frequency, min_interval_hours, 'automatic', true, now() from app.atend_automation_catalog where code = 'culto_fechar';
  select person_id into v_pessoa from private.v39_culto_fecha_pendentes(v_hoje) where event_id = v_ev and person_id is not null limit 1;
  if v_pessoa is not null then
    v_wa := private.atend_dispatch(v_ig, 'culto_fechar', v_pessoa, 'cf:teste', jsonb_build_object('culto', 'TESTE culto', 'falta', 'a presença'), null);
  end if;

  raise exception 'TESTE CULTO_FECHA_1 CONCLUIDO (nada foi gravado): pendentes=% (presenca=%, valores=%), tick1=[%], tick2=[%], despacho whatsapp=%',
    v_p, v_pres, v_val, v_r1, v_r2, v_wa;
end $t$;
