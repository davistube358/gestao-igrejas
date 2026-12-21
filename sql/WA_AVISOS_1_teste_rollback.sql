-- WA_AVISOS_1: teste com rollback (nada fica gravado).
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_ua uuid; v_p uuid; v_n uuid; v_q int; v_body text; v_ok text := '';
begin
  /* WA_AVISOS_1: WhatsApp dos avisos importantes ainda nao lidos apos 48h (depois do push e do e-mail). */
  create table private.wa_aviso_enviado (
    notification_id uuid primary key references app.notifications(id) on delete cascade,
    enviado_em timestamptz not null default now()
  );
  -- ponto novo na tela Mensagens > envios automaticos; nasce desligado (manual)
  insert into app.atend_automation_catalog (code, name, description, source_module, trigger_kind, modes_allowed, default_mode, default_template,
    default_frequency, default_lead_hours, min_interval_hours, variables, sort_order, listed, is_active)
  values ('aviso_nao_lido', 'Avisos importantes sem leitura', 'WhatsApp para quem não leu um aviso importante em 48 horas, depois da notificação no celular e do e-mail. No máximo um por pessoa por dia.',
    'atendimento', 'event', array['manual','automatic'], 'manual',
    'Oi, {nome}! Há avisos importantes sem leitura no 2Gather: {avisos}. Abra o app: https://2gather.app.br/app/',
    'once', 0, 24, array['nome','total','avisos'], 90, true, true);

  create function private.wa_avisos_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; r record; v_r text; v_tot int := 0;
  begin
    for a in select x.* from app.atend_automations x
               left join app.atend_settings s on s.church_id = x.church_id
              where x.action_code = 'aviso_nao_lido' and x.mode = 'automatic' and not coalesce(s.auto_paused, false)
                and exists (select 1 from app.atend_channels k where k.church_id = x.church_id and k.is_active and k.provider <> 'simulador'
                              and k.connection_status = 'connected') loop
      for r in
        select u.id as conta, u.person_id, array_agg(n.id) as ids, count(*) as total,
               array_to_string((array_agg(distinct case when n.notification_type ~ '^(lar_de_vida|kids_escala)' then n.title else 'Aviso importante' end))[1:5], '; ') as avisos
          from app.notifications n
          join app.user_accounts u on u.id = n.user_account_id and u.status = 'active'
         where n.church_id = a.church_id and n.status = 'unread' and n.priority = 'high' and n.notification_type <> 'kids_lembrete'
           -- so o que nasceu depois de ligar (nao despeja pendencia antiga)
           and n.created_at >= coalesce(a.active_since, a.updated_at)
           and n.created_at <= now() - interval '48 hours' and n.created_at > now() - interval '7 days'
           and exists (select 1 from app.church_user_access c where c.user_account_id = u.id and c.church_id = a.church_id and c.status = 'active')
           and not exists (select 1 from private.wa_aviso_enviado w where w.notification_id = n.id)
           -- o e-mail teve tempo de ser lido
           and not exists (select 1 from private.email_aviso_enviado e where e.notification_id = n.id and e.enviado_em > now() - interval '20 hours')
         group by u.id, u.person_id
         order by min(n.created_at)
         limit 100
      loop
        v_r := private.atend_dispatch(a.church_id, a.action_code, r.person_id,
                 'av:' || r.conta || ':' || to_char(now() at time zone 'America/Sao_Paulo', 'YYYYMMDD'),
                 jsonb_build_object('total', r.total::text, 'avisos', r.avisos), null);
        if v_r = 'enfileirada' then
          insert into private.wa_aviso_enviado (notification_id) select unnest(r.ids) on conflict do nothing;
          v_tot := v_tot + 1;
        end if;
        exit when v_r in ('limite_canal', 'sem_canal', 'pausada', 'desligada', 'manual');
      end loop;
    end loop;
    return v_tot;
  end $f$;

  create function private.wa_avisos_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'private' as $f$
  declare v_hora int := extract(hour from now() at time zone 'America/Sao_Paulo');
  begin
    if v_hora < 9 or v_hora >= 20 then return 'fora_do_horario'; end if;
    return 'enfileiradas:' || private.wa_avisos_run();
  end $f$;

  revoke all on private.wa_aviso_enviado from public, anon, authenticated;
  revoke all on function private.wa_avisos_run(), private.wa_avisos_tick() from public, anon, authenticated;
  perform cron.schedule('v39-wa-avisos', '45 * * * *', 'select private.wa_avisos_tick()');

  select u.id, u.person_id into v_ua, v_p from app.user_accounts u
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_ch and c.status = 'active'
    join app.church_people cp on cp.person_id = u.person_id and cp.church_id = v_ch and cp.ended_at is null and cp.status not in ('closed','transferred')
    cross join lateral private.atend_person_phone(u.person_id) f
   where u.status = 'active' and f.allowed
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(f.digits))
     and not exists (select 1 from app.atend_auto_sends s where s.church_id = v_ch and s.person_id = u.person_id and s.created_at > now() - interval '24 hours')
   limit 1;
  if v_ua is null then raise exception 'sem conta de teste'; end if;
  update app.atend_settings set auto_paused = false where church_id = v_ch;
  update app.atend_channels set connection_status = 'connected' where church_id = v_ch and is_active and provider <> 'simulador';

  insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status, created_at)
  values (v_ch, v_ua, 'lar_de_vida_distribuicao', 'Titulo de teste', 'x', 'high', 'unread', now() - interval '49 hours') returning id into v_n;
  if private.wa_avisos_run() <> 0 then raise exception 'T1 desligado nao pode enviar'; end if; v_ok := v_ok || 'T1 ';

  insert into app.atend_automations (church_id, action_code, enabled, mode, template, frequency, lead_hours, min_interval_hours, active_since)
  select v_ch, code, true, 'automatic', default_template, default_frequency, 0, min_interval_hours, now() - interval '10 days'
    from app.atend_automation_catalog where code = 'aviso_nao_lido';
  update app.atend_automations set active_since = now() - interval '10 days' where church_id = v_ch and action_code = 'aviso_nao_lido';

  update app.notifications set created_at = now() - interval '47 hours' where id = v_n;
  perform private.wa_avisos_run();
  if exists (select 1 from private.wa_aviso_enviado where notification_id = v_n) then raise exception 'T2 antes de 48h'; end if; v_ok := v_ok || 'T2 ';
  update app.notifications set created_at = now() - interval '49 hours', status = 'read', read_at = now() where id = v_n;
  perform private.wa_avisos_run();
  if exists (select 1 from private.wa_aviso_enviado where notification_id = v_n) then raise exception 'T3 lido'; end if; v_ok := v_ok || 'T3 ';
  update app.notifications set status = 'unread', read_at = null where id = v_n;
  insert into private.email_aviso_enviado (notification_id, user_account_id, enviado_em) values (v_n, v_ua, now() - interval '1 hour');
  perform private.wa_avisos_run();
  if exists (select 1 from private.wa_aviso_enviado where notification_id = v_n) then raise exception 'T4 e-mail recente'; end if; v_ok := v_ok || 'T4 ';
  update private.email_aviso_enviado set enviado_em = now() - interval '25 hours' where notification_id = v_n;

  v_q := private.wa_avisos_run();
  select m.body into v_body from app.atend_auto_sends s join app.atend_messages m on m.id = s.message_id
   where s.church_id = v_ch and s.action_code = 'aviso_nao_lido' and s.person_id = v_p;
  if v_q < 1 or v_body is null or position('Titulo de teste' in v_body) = 0 or v_body ~ '\{[a-z]+\}' then raise exception 'T5 envio: q=% body=%', v_q, v_body; end if; v_ok := v_ok || 'T5 ';
  if private.wa_avisos_run() <> 0 then raise exception 'T6 repetiu'; end if; v_ok := v_ok || 'T6 ';
  if has_function_privilege('authenticated', 'private.wa_avisos_run()', 'execute') then raise exception 'T7 permissao'; end if; v_ok := v_ok || 'T7 ';
  perform private.atend_dispatch_run();
  select count(*) into v_q from app.atend_auto_sends where church_id = v_ch and action_code = 'aviso_nao_lido' and person_id = v_p;
  if v_q <> 1 then raise exception 'T8 disparo geral'; end if; v_ok := v_ok || 'T8 ';
  if not exists (select 1 from cron.job where jobname = 'v39-wa-avisos') then raise exception 'T9 cron'; end if; v_ok := v_ok || 'T9';
  raise exception 'TESTE WA_AVISOS_1 CONCLUIDO (nada foi gravado): % | %', v_ok, v_body;
end $t$;
