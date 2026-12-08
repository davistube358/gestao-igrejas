-- ATEND_WA_3_reverter (06/12/2026): desfaz a ATEND_WA_3 (chave geral da igreja e disparo a partir dos módulos).
-- Não apaga registro de envio: aborta se a tabela de fatos tratados já tiver linhas ou se alguma igreja estiver com a chave pausada
-- (religue antes pela tela). Para só parar os disparos sem reverter: ponha os pontos em "Manual" ou pause pela chave geral.
begin;

do $r$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'auto_paused') then
    raise exception 'ATEND_WA_3 não está aplicado'; end if;
  if exists (select 1 from app.atend_dispatch_facts) then
    raise exception 'ATEND_WA_3_reverter: já há fatos tratados pelos módulos; mantenha a ATEND_WA_3 (ponha os pontos em Manual para parar).'; end if;
  if exists (select 1 from app.atend_settings where auto_paused) then
    raise exception 'ATEND_WA_3_reverter: há igreja com a chave geral pausada; religue antes de reverter.'; end if;

  if exists (select 1 from cron.job where jobname = 'v39-atend-disparos') then perform cron.unschedule('v39-atend-disparos'); end if;

  -- fila, Edge, comunicados, tick e lista voltam às versões anteriores
  create or replace function app.edge_atend_enqueue_auto(p_church_id uuid, p_action text, p_person_id uuid, p_ref_key text,
                                              p_body text default null, p_when timestamptz default null) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; s app.atend_settings; k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations;
          v_phone text; v_allowed boolean; v_digits text; v_tz text; v_local timestamp; v_after timestamptz; v_body text; v_name text;
          v_msg uuid; v_p uuid; v_n integer;
  begin
    if length(btrim(coalesce(p_ref_key, ''))) = 0 then perform app.raise_domain_error('REF_REQUIRED', 'Referencia obrigatoria'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or not a.enabled then return 'desligada'; end if;
    select * into s from app.atend_settings where church_id = p_church_id;
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador'
     order by (connection_status = 'connected') desc, created_at limit 1;
    if not found then return 'sem_canal'; end if;
    select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_name
      from app.people p join app.church_people cp on cp.person_id = p.id
     where p.id = p_person_id and p.status = 'active' and p.anonymized_at is null
       and cp.church_id = p_church_id and cp.ended_at is null and cp.status not in ('closed', 'transferred')
     limit 1;
    if not found then return 'pessoa_fora'; end if;
    select pc.normalized_value, pc.contact_allowed into v_phone, v_allowed from app.person_contacts pc
     where pc.person_id = p_person_id and pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
       and length(regexp_replace(coalesce(pc.normalized_value, ''), '\D', '', 'g')) between 10 and 11
     order by (pc.contact_type = 'whatsapp') desc, pc.is_primary desc nulls last, pc.created_at desc limit 1;
    if v_phone is null then return 'sem_telefone'; end if;
    if not coalesce(v_allowed, false) then return 'sem_permissao'; end if;
    v_digits := '55' || regexp_replace(v_phone, '\D', '', 'g');
    select * into ct from app.atend_contacts
     where church_id = p_church_id and private.atend_phone_keys(phone_digits) && private.atend_phone_keys(v_digits)
     order by (person_id = p_person_id) desc nulls last, created_at limit 1;
    if not found then
      insert into app.atend_contacts (church_id, phone_digits, person_id, link_status, link_method, linked_at)
      values (p_church_id, v_digits, p_person_id, 'linked', 'auto_phone', now()) returning * into ct;
    end if;
    if ct.opted_out_at is not null then return 'recusou'; end if;
    if exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and ref_key = btrim(p_ref_key)) then
      return 'duplicada';
    end if;
    if exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and person_id = p_person_id
                 and created_at > now() - make_interval(hours => a.min_interval_hours)) then
      return 'frequencia';
    end if;
    select count(*) into v_n from app.atend_auto_sends where church_id = p_church_id and person_id = p_person_id and created_at > now() - interval '24 hours';
    if v_n >= coalesce(s.auto_max_per_person_day, 2) then return 'limite_pessoa'; end if;
    select count(*) into v_n from app.atend_auto_sends where channel_id = k.id and created_at > now() - interval '24 hours';
    if v_n >= k.daily_auto_limit then return 'limite_canal'; end if;

    -- janela de envio no fuso da igreja: antes do início vai para o início; depois do fim, para o início do dia seguinte
    select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = p_church_id;
    v_local := coalesce(p_when, now()) at time zone v_tz;
    if extract(hour from v_local) < coalesce(s.auto_window_start, 8) then
      v_local := date_trunc('day', v_local) + make_interval(hours => coalesce(s.auto_window_start, 8));
    elsif extract(hour from v_local) >= coalesce(s.auto_window_end, 21) then
      v_local := date_trunc('day', v_local) + interval '1 day' + make_interval(hours => coalesce(s.auto_window_start, 8));
    end if;
    v_after := (v_local at time zone v_tz) + make_interval(secs => floor(random() * 120));

    v_body := replace(coalesce(nullif(btrim(p_body), ''), a.template), '{nome}', coalesce(v_name, ''));
    if not exists (select 1 from app.atend_auto_sends where church_id = p_church_id and contact_id = ct.id) then
      v_body := v_body || E'\n\nPara não receber mensagens automáticas, responda SAIR.';
    end if;

    select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
    if not found then
      insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic)
      values (p_church_id, k.id, ct.id, case when coalesce(s.ai_enabled, false) and k.ai_enabled then 'ai' else 'human' end, 'general')
      returning * into cv;
    end if;
    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
    values (p_church_id, k.id, cv.id, 'out', 'system', 'text', left(v_body, 8000), 'pending', v_after,
            jsonb_build_object('automacao', p_action, 'ref', btrim(p_ref_key)))
    returning id into v_msg;
    insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id)
    values (p_church_id, k.id, p_action, p_person_id, ct.id, btrim(p_ref_key), v_msg);
    return 'enfileirada';
  end $f$;

  create or replace function app.edge_atend_claim_outbound(p_limit integer default 10) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v jsonb := '[]'::jsonb; r record; m record;
  begin
    update app.atend_messages set delivery_status = 'pending'
     where delivery_status = 'sending' and sent_at is null
       and coalesce((metadata ->> 'claimed_at')::timestamptz, created_at) < now() - interval '5 minutes';
    for r in select k.* from app.atend_channels k
              where k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())
              order by k.next_send_at nulls first limit greatest(1, least(coalesce(p_limit, 10), 50))
              for update skip locked loop
      select msg.* into m from app.atend_messages msg
       where msg.channel_id = r.id and msg.direction = 'out' and not msg.is_internal and msg.delivery_status = 'pending' and msg.send_after <= now()
       order by msg.send_after, msg.created_at limit 1 for update skip locked;
      if not found then continue; end if;
      update app.atend_messages set delivery_status = 'sending', attempts = attempts + 1, metadata = metadata || jsonb_build_object('claimed_at', now())
       where id = m.id;
      -- ritmo + até 50% aleatório (envio com cara de pessoa, não de robô)
      update app.atend_channels set next_send_at = now() + make_interval(secs => r.send_interval_ms * (1 + random() * 0.5) / 1000.0) where id = r.id;
      v := v || jsonb_build_array(jsonb_build_object('id', m.id, 'canalId', r.id, 'provedor', r.provider, 'instancia', r.external_instance_id,
             'telefone', (select ct.phone_digits from app.atend_conversations cv join app.atend_contacts ct on ct.id = cv.contact_id where cv.id = m.conversation_id),
             'texto', m.body, 'midia', m.media_ref, 'tentativas', m.attempts + 1));
    end loop;
    return v;
  end $f$;

  create or replace function private.atend_broadcast_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare b app.atend_broadcasts; k app.atend_channels; s app.atend_settings; v_tz text; v_h numeric; v_cap integer; v_p uuid; v_tot integer := 0;
  begin
    for b in select * from app.atend_broadcasts where status in ('scheduled','sending') and scheduled_at <= now() order by scheduled_at for update skip locked loop
      select * into k from app.atend_channels where church_id = b.church_id and is_active and provider <> 'simulador' and connection_status = 'connected' order by created_at limit 1;
      continue when not found;
      select * into s from app.atend_settings where church_id = b.church_id;
      select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = b.church_id;
      v_h := extract(hour from now() at time zone v_tz);
      continue when v_h < coalesce(s.auto_window_start, 8) or v_h >= coalesce(s.auto_window_end, 21);
      v_cap := least(100, k.daily_auto_limit - (select count(*) from app.atend_auto_sends where channel_id = k.id and created_at > now() - interval '24 hours'));
      continue when v_cap <= 0;
      if b.status = 'scheduled' then
        update app.atend_broadcasts set status = 'sending', started_at = now(), updated_at = now() where id = b.id;
        b.status := 'sending';
      end if;
      for v_p in select x from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref) x
                  where not exists (select 1 from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.person_id = x) order by x limit v_cap loop
        if private.atend_broadcast_enqueue(b, k, s, v_p) = 'enfileirada' then v_tot := v_tot + 1; end if;
      end loop;
      if not exists (select 1 from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref) x
                      where not exists (select 1 from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.person_id = x)) then
        update app.atend_broadcasts set status = 'sent', finished_at = now(), updated_at = now() where id = b.id;
        perform private.atend_log(b.church_id, 'broadcast', b.id, 'finished', null,
          jsonb_build_object('enfileiradas', (select count(*) from app.atend_broadcast_recipients where broadcast_id = b.id and result = 'enfileirada')));
      end if;
    end loop;
    return v_tot;
  end $f$;

  create or replace function private.atend_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'extensions' as $f$
  declare c private.atend_cfg; v_key text;
  begin
    select * into c from private.atend_cfg where id for update;
    if not found or not c.ativo then return 'desligado'; end if;
    update private.atend_cfg set ultimo_tick = now(), dia = current_date,
           chamadas_hoje = case when dia = current_date then chamadas_hoje else 0 end where id;
    begin perform private.atend_broadcast_run();
    exception when others then raise warning 'ATEND_WA_2: comunicados (%)', sqlerrm; end;
    if not exists (select 1 from app.atend_messages m join app.atend_channels k on k.id = m.channel_id
                    where m.direction = 'out' and not m.is_internal and m.delivery_status = 'pending' and m.send_after <= now()
                      and k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())) then
      return 'sem_trabalho'; end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'atend_chave_interna' limit 1;
    begin
      perform net.http_post(url := c.edge_url, body := jsonb_build_object('acao', 'processarFila'),
        headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key, 'Authorization', 'Bearer ' || c.edge_key, 'x-atend-chave', v_key),
        timeout_milliseconds := 25000);
    exception when others then raise warning 'ATEND_WA_1B: pg_net indisponivel (%)', sqlerrm; return 'erro_pg_net'; end;
    update private.atend_cfg set ultima_chamada = now(), chamadas_hoje = chamadas_hoje + 1 where id;
    return 'chamou';
  end $f$;

  create or replace function app.atend_automations_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((
      select jsonb_agg(jsonb_build_object('acao', c.code, 'nome', c.name, 'descricao', c.description, 'modulo', c.source_module,
               'modo', coalesce(a.mode, 'manual'), 'modosPermitidos', to_jsonb(c.modes_allowed), 'gatilho', c.trigger_kind, 'ondeManual', c.manual_where,
               'ligada', coalesce(a.enabled, false), 'mensagem', coalesce(a.template, c.default_template),
               'frequencia', coalesce(a.frequency, c.default_frequency), 'antecedenciaHoras', coalesce(a.lead_hours, c.default_lead_hours),
               'intervaloMinimoHoras', coalesce(a.min_interval_hours, c.min_interval_hours), 'pisoIntervaloHoras', c.min_interval_hours,
               'horaEnvio', coalesce(a.send_hour, c.default_send_hour),
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code and s.created_at > now() - interval '30 days'))
             order by c.source_module, c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active and c.listed), '[]'::jsonb);
  end $f$;

  drop function app.atend_points_mode(uuid);
  drop function app.atend_auto_pause(uuid, boolean, text);
  drop function app.atend_dispatch_summary(uuid);
  drop function private.atend_dispatch_tick();
  drop function private.atend_dispatch_run();
  drop function private.atend_dispatch_candidates(app.atend_automations);
  drop function private.atend_dispatch(uuid, text, uuid, text, jsonb, timestamptz);
  drop function private.atend_render(text, jsonb);
  drop trigger atend_automations_since on app.atend_automations;
  drop function private.atend_automations_since();
  drop table app.atend_dispatch_facts;

  update app.atend_automation_catalog c set default_template = x.t from (values
      ('gc_falta_ausente', 'Oi, {nome}! Sentimos sua falta no GC. Está tudo bem?'),
      ('lv_visita_combinada', 'Oi, {nome}! Lembrando da nossa visita combinada.'),
      ('escala_lembrete', 'Oi, {nome}! Lembrete: você está na escala.'),
      ('evento_lembrete', 'Oi, {nome}! Lembrete do evento.'),
      ('kids_lembrete', 'Oi, {nome}! Aviso do Kids.'),
      ('treinamento_lembrete', 'Oi, {nome}! Lembrete da aula.'),
      ('financeiro_compromisso', 'Oi, {nome}! Lembrete do seu compromisso.'),
      ('kids_escala', 'Olá, {nome}! Você está na escala do Kids. Confirme pelo app 2Gather, em "Minhas escalas".'),
      ('treinamento_convite', 'Olá, {nome}! Você foi convidado(a) para um treinamento da igreja. Os detalhes estão no app 2Gather.'),
      ('inst_agendamento', 'Olá, {nome}! Seu atendimento no Instituto foi agendado. Guarde esta mensagem.'),
      ('est_comprovante', 'Olá, {nome}! Segue o comprovante da sua retirada.')
    ) as x(code, t) where c.code = x.code;
  alter table app.atend_automation_catalog drop column variables;
  alter table app.atend_automations drop column active_since;
  alter table app.atend_settings drop constraint atend_settings_pause_chk,
    drop column auto_paused, drop column auto_paused_at, drop column auto_paused_by_user_account_id, drop column auto_pause_reason;
end $r$;

commit;

select not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'auto_paused') as sem_chave,
       to_regclass('app.atend_dispatch_facts') is null as sem_fatos,
       not exists (select 1 from cron.job where jobname = 'v39-atend-disparos') as sem_cron,
       position('auto_paused' in pg_get_functiondef('app.edge_atend_enqueue_auto(uuid,text,uuid,text,text,timestamptz)'::regprocedure)) = 0 as fila_antiga;
