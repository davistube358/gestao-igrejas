-- WA_AVISOS_1: aplicar depois do teste com rollback. O envio nasce DESLIGADO (ligar em Mensagens > envios automaticos).
do $a$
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
end $a$;
