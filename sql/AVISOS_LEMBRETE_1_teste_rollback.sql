-- AVISOS_LEMBRETE_1: teste com rollback (nada fica gravado).
do $t$
declare v_fn regprocedure; d text; v_de text := 'n.notification_type <> ''kids_lembrete'''; v_para text := 'n.notification_type not in (''kids_lembrete'', ''min_lembrete'', ''agenda_lembrete'')';
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_ua uuid; v_p uuid; v_ids uuid[]; v_ok uuid; v_n int; v_body text;
begin
  /* AVISOS_LEMBRETE_1: lembretes com hora marcada ficam fora do e-mail e do WhatsApp (chegariam depois do evento). */
  foreach v_fn in array array['app.v39_email_avisos_claim(integer)'::regprocedure, 'private.wa_avisos_run()'::regprocedure] loop
    d := pg_get_functiondef(v_fn);
    if (length(d) - length(replace(d, v_de, ''))) / length(v_de) <> 1 then raise exception 'AVISOS_LEMBRETE_1: trecho nao encontrado em %', v_fn; end if;
    execute replace(d, v_de, v_para);
  end loop;

  select u.id, u.person_id into v_ua, v_p from app.user_accounts u
    join auth.users au on au.id = u.auth_user_id and au.email_confirmed_at is not null and au.email !~* '\.(local|invalid|test)$'
    join app.church_user_access c on c.user_account_id = u.id and c.church_id = v_ch and c.status = 'active'
    join app.church_people cp on cp.person_id = u.person_id and cp.church_id = v_ch and cp.ended_at is null and cp.status not in ('closed','transferred')
    cross join lateral private.atend_person_phone(u.person_id) f
   where u.status = 'active' and f.allowed
     and not exists (select 1 from app.email_aviso_pref p where p.user_account_id = u.id and not p.enabled)
     and not exists (select 1 from private.email_aviso_enviado e where e.user_account_id = u.id and e.enviado_em > now() - interval '23 hours')
     and not exists (select 1 from app.atend_contacts ct where ct.church_id = v_ch and ct.opted_out_at is not null and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(f.digits))
     and not exists (select 1 from app.atend_auto_sends s where s.church_id = v_ch and s.person_id = u.person_id and s.created_at > now() - interval '24 hours')
   limit 1;
  if v_ua is null then raise exception 'sem conta de teste'; end if;
  update private.email_aviso_cfg set desde = now() - interval '30 days', ativo = true where id;
  update app.atend_settings set auto_paused = false where church_id = v_ch;
  update app.atend_channels set connection_status = 'connected' where church_id = v_ch and is_active and provider <> 'simulador';
  insert into app.atend_automations (church_id, action_code, enabled, mode, template, frequency, lead_hours, min_interval_hours)
  select v_ch, code, true, 'automatic', default_template, default_frequency, 0, min_interval_hours
    from app.atend_automation_catalog where code = 'aviso_nao_lido'
  on conflict (church_id, action_code) do update set enabled = true, mode = 'automatic';
  update app.atend_automations set active_since = now() - interval '30 days' where church_id = v_ch and action_code = 'aviso_nao_lido';
  -- os avisos reais da conta saem da frente (desfeito no rollback)
  update app.notifications set status = 'read', read_at = now() where user_account_id = v_ua and status = 'unread';

  with novos as (
    insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status, created_at)
    select v_ch, v_ua, t, 'Teste ' || t, 'x', 'high', 'unread', now() - interval '6 days'
      from unnest(array['kids_lembrete','min_lembrete','agenda_lembrete','lar_de_vida']) t
    returning id, notification_type)
  select array_agg(id) filter (where notification_type <> 'lar_de_vida'), (array_agg(id) filter (where notification_type = 'lar_de_vida'))[1]
    into v_ids, v_ok from novos;

  select count(*) into v_n from jsonb_array_elements(app.v39_email_avisos_claim(50)) x;
  if not exists (select 1 from private.email_aviso_enviado where notification_id = v_ok) then raise exception 'T1 e-mail perdeu o aviso normal (%)', v_n; end if;
  if exists (select 1 from private.email_aviso_enviado where notification_id = any (v_ids)) then raise exception 'T2 e-mail pegou lembrete'; end if;
  update private.email_aviso_enviado set enviado_em = now() - interval '25 hours' where notification_id = v_ok;
  perform private.wa_avisos_run();
  if not exists (select 1 from private.wa_aviso_enviado where notification_id = v_ok) then raise exception 'T3 whatsapp perdeu o aviso normal'; end if;
  if exists (select 1 from private.wa_aviso_enviado where notification_id = any (v_ids)) then raise exception 'T4 whatsapp pegou lembrete'; end if;
  if has_function_privilege('authenticated', 'app.v39_email_avisos_claim(integer)', 'execute') or not has_function_privilege('service_role', 'app.v39_email_avisos_claim(integer)', 'execute') then raise exception 'T5 permissao'; end if;
  raise exception 'TESTE AVISOS_LEMBRETE_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5';
end $t$;
