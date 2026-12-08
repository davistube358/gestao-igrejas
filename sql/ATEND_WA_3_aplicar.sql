-- ATEND_WA_3_aplicar: módulo Mensagens — chave geral da igreja e disparo a partir dos módulos (pg_cron a cada 5 min).
-- Rode só depois da ATEND_WA_2 aplicada e do ATEND_WA_3_teste_rollback passar. Corpo idêntico ao do teste.
-- Nada sai enquanto a fila geral estiver desligada (private.atend_cfg.ativo) ou nenhum ponto estiver em automático/agendado.
begin;
do $a$
begin
  if to_regclass('app.atend_broadcasts') is null then raise exception 'ATEND_WA_3: aplique antes a ATEND_WA_2'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'auto_paused') then
    raise exception 'ATEND_WA_3 já está aplicado'; end if;
  -- ===== ATEND_WA_3 · corpo (igual no teste e no aplicar) =====
  -- Módulo Mensagens: o painel decide (manual / automático / agendado) e o banco dispara a partir dos módulos.
  -- Os módulos não são alterados: o despachante só LÊ os fatos deles a cada 5 minutos e põe na fila com as travas do número.

  -- 1) chave geral da igreja: pausa todos os envios automáticos e agendados (e segura o que já está na fila)
  alter table app.atend_settings
    add column auto_paused boolean not null default false,
    add column auto_paused_at timestamptz,
    add column auto_paused_by_user_account_id uuid references app.user_accounts(id),
    add column auto_pause_reason text,
    add constraint atend_settings_pause_chk check (not auto_paused or (auto_paused_at is not null and length(btrim(coalesce(auto_pause_reason, ''))) > 0));

  -- 2) desde quando o ponto está automático: fatos anteriores à escolha nunca disparam
  alter table app.atend_automations add column active_since timestamptz;
  update app.atend_automations set active_since = now() where mode <> 'manual';
  create or replace function private.atend_automations_since() returns trigger
  language plpgsql set search_path to 'pg_catalog' as $f$
  begin
    if new.mode = 'manual' then new.active_since := null;
    elsif tg_op = 'INSERT' then new.active_since := now();
    elsif old.mode is distinct from new.mode then new.active_since := now();
    end if;
    return new;
  end $f$;
  create trigger atend_automations_since before insert or update of mode on app.atend_automations
    for each row execute function private.atend_automations_since();

  -- 3) variáveis de cada ponto ({nome}, {data}, {hora}...) e textos padrão com elas (texto já salvo pela igreja não muda)
  alter table app.atend_automation_catalog add column variables text[] not null default array['nome']::text[];
  update app.atend_automation_catalog c set variables = x.v, default_template = coalesce(x.t, c.default_template)
    from (values
      ('visitante_boas_vindas', array['nome'], null::text),
      ('gc_falta_ausente', array['nome','gc'], 'Oi, {nome}! Sentimos sua falta no GC {gc}. Está tudo bem? Se precisar de algo, é só responder.'),
      ('lv_convite_visita', array['nome'], null),
      ('lv_visita_combinada', array['nome','data','hora'], 'Oi, {nome}! Lembrando da nossa visita combinada para {data} às {hora}.'),
      ('escala_lembrete', array['nome','gc','funcao','data','hora'], 'Oi, {nome}! Lembrete: você está na escala do GC {gc} ({funcao}) em {data} às {hora}.'),
      ('kids_escala', array['nome','sala','data','hora'], 'Olá, {nome}! Você está na escala do Kids ({sala}) em {data} às {hora}. Confirme pelo app 2Gather, em "Minhas escalas".'),
      ('kids_lembrete', array['nome','crianca','hora'], 'Oi, {nome}! A entrada de {crianca} no Kids foi registrada às {hora}.'),
      ('evento_lembrete', array['nome','evento','data','hora','local'], 'Oi, {nome}! Lembrete: {evento} em {data} às {hora}.'),
      ('treinamento_convite', array['nome','treinamento','data','hora'], 'Olá, {nome}! Você foi convidado(a) para {treinamento}, em {data} às {hora}. Os detalhes estão no app 2Gather.'),
      ('treinamento_lembrete', array['nome','treinamento','data','hora'], 'Oi, {nome}! Lembrete: {treinamento} em {data} às {hora}.'),
      ('inst_agendamento', array['nome','data','hora'], 'Olá, {nome}! Seu atendimento no Instituto foi agendado para {data} às {hora}. Guarde esta mensagem.'),
      ('est_comprovante', array['nome','data'], 'Olá, {nome}! Registramos a sua retirada em {data}. Qualquer dúvida, responda por aqui.'),
      ('aniversario', array['nome'], null),
      ('financeiro_compromisso', array['nome','data','valor'], 'Oi, {nome}! Lembrete: a parcela do seu compromisso vence em {data}.')
    ) as x(code, v, t) where c.code = x.code;

  -- 4) fatos já tratados por ponto (um fato nunca dispara duas vezes; guarda o motivo de não ter ido)
  create table app.atend_dispatch_facts (
    id bigint generated always as identity primary key,
    church_id uuid not null references app.churches(id),
    action_code text not null references app.atend_automation_catalog(code),
    ref_key text not null,
    person_id uuid references app.people(id),
    result text not null check (result in ('enfileirada','duplicada','frequencia','sem_telefone','sem_permissao','recusou','pessoa_fora')),
    created_at timestamptz not null default now(),
    unique (church_id, action_code, ref_key));
  create index atend_dispatch_facts_church_dt on app.atend_dispatch_facts (church_id, created_at desc);
  alter table app.atend_dispatch_facts enable row level security;
  revoke all on table app.atend_dispatch_facts from public, anon, authenticated;

  -- 5) fila: com a chave geral pausada, enfileirar responde 'pausada' (resto igual à ATEND_WA_1)
  create or replace function app.edge_atend_enqueue_auto(p_church_id uuid, p_action text, p_person_id uuid, p_ref_key text, p_body text default null, p_when timestamptz default null)
  returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; s app.atend_settings; k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations;
          v_phone text; v_allowed boolean; v_digits text; v_tz text; v_local timestamp; v_after timestamptz; v_body text; v_name text;
          v_msg uuid; v_n integer;
  begin
    if length(btrim(coalesce(p_ref_key, ''))) = 0 then perform app.raise_domain_error('REF_REQUIRED', 'Referencia obrigatoria'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or not a.enabled then return 'desligada'; end if;
    select * into s from app.atend_settings where church_id = p_church_id;
    if coalesce(s.auto_paused, false) then return 'pausada'; end if;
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

  -- 6) a Edge não pega mensagem automática (author 'system') de igreja pausada; respostas da equipe e da IA continuam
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
         and not (msg.author = 'system' and exists (select 1 from app.atend_settings st where st.church_id = msg.church_id and st.auto_paused))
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

  -- comunicados: igreja com a chave geral pausada não solta lote (resto igual à ATEND_WA_2)
  create or replace function private.atend_broadcast_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare b app.atend_broadcasts; k app.atend_channels; s app.atend_settings; v_tz text; v_h numeric; v_cap integer; v_p uuid; v_tot integer := 0;
  begin
    for b in select * from app.atend_broadcasts where status in ('scheduled','sending') and scheduled_at <= now() order by scheduled_at for update skip locked loop
      select * into k from app.atend_channels where church_id = b.church_id and is_active and provider <> 'simulador' and connection_status = 'connected' order by created_at limit 1;
      continue when not found;
      select * into s from app.atend_settings where church_id = b.church_id;
      continue when coalesce(s.auto_paused, false);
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

  -- tick: mensagem automática de igreja pausada não conta como trabalho (resto igual à ATEND_WA_2)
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
                      and not (m.author = 'system' and exists (select 1 from app.atend_settings st where st.church_id = m.church_id and st.auto_paused))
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

  -- 7) texto: troca as variáveis do ponto; {nome} fica para a fila (ela sabe o nome da pessoa); variável sem valor some
  create or replace function private.atend_render(p_tpl text, p_vars jsonb) returns text
  language plpgsql immutable set search_path to 'pg_catalog' as $f$
  declare v text := coalesce(p_tpl, ''); k text; x text;
  begin
    for k, x in select e.key, e.value from jsonb_each_text(coalesce(p_vars, '{}'::jsonb)) e loop
      continue when k = 'nome';
      v := replace(v, '{' || k || '}', coalesce(x, ''));
    end loop;
    return regexp_replace(v, '\{(?!nome\})[a-z_]+\}', '', 'g');
  end $f$;

  -- 8) despachante único: confere o modo escolhido no painel, monta o texto e chama a fila (com todas as travas)
  create or replace function private.atend_dispatch(p_church_id uuid, p_action text, p_person_id uuid, p_ref text, p_vars jsonb, p_when timestamptz default null)
  returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; v_tpl text; v_r text;
  begin
    if p_person_id is null or length(btrim(coalesce(p_ref, ''))) = 0 then return 'sem_pessoa'; end if;
    if exists (select 1 from app.atend_dispatch_facts where church_id = p_church_id and action_code = p_action and ref_key = p_ref) then return 'ja_tratado'; end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = p_action;
    if not found or a.mode = 'manual' then return 'manual'; end if;
    select coalesce(nullif(btrim(a.template), ''), c.default_template) into v_tpl from app.atend_automation_catalog c where c.code = p_action;
    v_r := app.edge_atend_enqueue_auto(p_church_id, p_action, p_person_id, p_ref, private.atend_render(v_tpl, p_vars), p_when);
    if v_r in ('enfileirada','duplicada','frequencia','sem_telefone','sem_permissao','recusou','pessoa_fora') then
      insert into app.atend_dispatch_facts (church_id, action_code, ref_key, person_id, result)
      values (p_church_id, p_action, p_ref, p_person_id, v_r) on conflict do nothing;
    end if;
    return v_r;
  end $f$;

  -- 9) o que cada módulo informa: automático = fato novo (desde a escolha, até 48 h); agendado = data futura menos a antecedência
  create or replace function private.atend_dispatch_candidates(a app.atend_automations)
  returns table (pessoa uuid, ref text, vars jsonb, quando timestamptz)
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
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
      if a.action_code = 'visitante_boas_vindas' then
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
                               'hora', to_char(k.checked_in_at at time zone v_tz, 'HH24:MI')), null::timestamptz
          from app.kids_checkins k join app.people p on p.id = k.child_person_id
         where k.church_id = a.church_id and k.status = 'present' and k.brought_by_person_id is not null and k.checked_in_at >= v_since;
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
           and i.appointment_date >= v_today and i.created_at >= v_since;
      elsif a.action_code = 'est_comprovante' then
        return query
          select d.beneficiary_person_id, 'sd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.solidarity_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.patient_person_id, 'pd:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.pharmacy_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since
          union all
          select d.beneficiary_person_id, 'md:' || d.id, jsonb_build_object('data', to_char(d.completed_at at time zone v_tz, 'DD/MM')), null::timestamptz
            from app.market_deliveries d where d.church_id = a.church_id and d.status = 'completed' and d.completed_at >= v_since;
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
  end $f$;

  -- 10) rodada: para cada ponto automático/agendado de igreja não pausada e com número conectado
  create or replace function private.atend_dispatch_run() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.atend_automations; r record; v_tot integer := 0; v_n integer; v_r text;
  begin
    for a in select x.* from app.atend_automations x
               join app.atend_automation_catalog c on c.code = x.action_code and c.is_active and c.listed and c.trigger_kind <> 'manual_only'
               left join app.atend_settings s on s.church_id = x.church_id
              where x.mode <> 'manual' and x.mode = any (c.modes_allowed) and not coalesce(s.auto_paused, false)
                and exists (select 1 from app.atend_channels k where k.church_id = x.church_id and k.is_active and k.provider <> 'simulador'
                              and k.connection_status = 'connected')
              order by x.church_id, c.sort_order loop
      v_n := 0;
      begin
        for r in select cd.* from private.atend_dispatch_candidates(a) cd
                  where cd.pessoa is not null
                    and not exists (select 1 from app.atend_dispatch_facts f where f.church_id = a.church_id and f.action_code = a.action_code and f.ref_key = cd.ref) loop
          exit when v_n >= 200;
          v_r := private.atend_dispatch(a.church_id, a.action_code, r.pessoa, r.ref, r.vars, r.quando);
          if v_r = 'enfileirada' then v_tot := v_tot + 1; end if;
          exit when v_r in ('limite_canal', 'sem_canal', 'pausada', 'desligada', 'manual');
          v_n := v_n + 1;
        end loop;
      exception when others then
        raise warning 'ATEND_WA_3: disparo % da igreja % (%)', a.action_code, a.church_id, sqlerrm;
      end;
    end loop;
    return v_tot;
  end $f$;

  -- pg_cron a cada 5 min; respeita a fila geral (private.atend_cfg.ativo) e não roda duas vezes ao mesmo tempo
  create or replace function private.atend_dispatch_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare c private.atend_cfg;
  begin
    select * into c from private.atend_cfg where id;
    if not found or not c.ativo then return 'desligado'; end if;
    if not pg_try_advisory_xact_lock(hashtext('atend_dispatch_run')) then return 'ocupado'; end if;
    return 'enfileiradas:' || private.atend_dispatch_run();
  end $f$;

  -- 11) telas: chave geral, resumo do que foi e do que não foi, e o modo de cada ponto para os módulos mostrarem a etiqueta
  create or replace function app.atend_dispatch_summary(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings;
  begin
    select * into s from app.atend_settings where church_id = p_church_id;
    return jsonb_build_object(
      'pausada', coalesce(s.auto_paused, false), 'pausadaEm', s.auto_paused_at, 'motivoPausa', s.auto_pause_reason,
      'pausadaPor', (select coalesce(nullif(btrim(p.preferred_name), ''), p.full_name) from app.user_accounts ua join app.people p on p.id = ua.person_id
                      where ua.id = s.auto_paused_by_user_account_id),
      'filaLigada', coalesce((select ativo from private.atend_cfg where id), false),
      'numeroConectado', exists (select 1 from app.atend_channels k where k.church_id = p_church_id and k.is_active and k.provider <> 'simulador'
                                   and k.connection_status = 'connected'),
      'naFila', (select count(*) from app.atend_messages m where m.church_id = p_church_id and m.author = 'system' and m.delivery_status = 'pending'),
      'pontos', coalesce((select jsonb_object_agg(x.action_code, x.j) from (
          select f.action_code, jsonb_build_object(
                   'enfileiradas', count(*) filter (where f.result = 'enfileirada'),
                   'naoEnviadas', count(*) filter (where f.result <> 'enfileirada'),
                   'ultimo', max(f.created_at),
                   'motivos', coalesce((select jsonb_object_agg(g.result, g.n) from (
                       select f2.result, count(*) n from app.atend_dispatch_facts f2
                        where f2.church_id = p_church_id and f2.action_code = f.action_code and f2.result <> 'enfileirada'
                          and f2.created_at > now() - interval '30 days' group by f2.result) g), '{}'::jsonb)) j
            from app.atend_dispatch_facts f
           where f.church_id = p_church_id and f.created_at > now() - interval '30 days'
           group by f.action_code) x), '{}'::jsonb));
  end $f$;

  create or replace function app.atend_auto_pause(p_church_id uuid, p_paused boolean, p_reason text default null) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    if p_paused is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Informe se liga ou pausa os envios'); end if;
    if p_paused and length(btrim(coalesce(p_reason, ''))) < 3 then
      perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo da pausa'); end if;
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    update app.atend_settings set auto_paused = p_paused,
           auto_paused_at = case when p_paused then now() end,
           auto_paused_by_user_account_id = case when p_paused then v_me end,
           auto_pause_reason = case when p_paused then left(btrim(p_reason), 300) end,
           updated_at = now(), updated_by_user_account_id = v_me
     where church_id = p_church_id;
    perform private.atend_log(p_church_id, 'settings', p_church_id, case when p_paused then 'auto_paused' else 'auto_resumed' end,
                              case when p_paused then left(btrim(p_reason), 300) end, jsonb_build_object('pausada', p_paused));
    return app.atend_dispatch_summary(p_church_id);
  end $f$;

  -- qualquer usuário ativo da igreja lê o modo de cada ponto (etiqueta "Envio automático ligado" nos módulos); não vê textos nem números
  create or replace function app.atend_points_mode(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if app.current_user_account_id() is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a igreja'); end if;
    return jsonb_build_object(
      'pausada', coalesce((select auto_paused from app.atend_settings where church_id = p_church_id), false),
      'pontos', coalesce((select jsonb_object_agg(c.code, coalesce(a.mode, 'manual'))
                            from app.atend_automation_catalog c
                            left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
                           where c.is_active and c.listed), '{}'::jsonb));
  end $f$;

  -- lista do painel: igual à ATEND_WA_2 + variáveis do ponto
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
               'horaEnvio', coalesce(a.send_hour, c.default_send_hour), 'variaveis', to_jsonb(c.variables),
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code and s.created_at > now() - interval '30 days'))
             order by c.source_module, c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active and c.listed), '[]'::jsonb);
  end $f$;

  revoke all on function private.atend_automations_since(), private.atend_render(text, jsonb),
    private.atend_dispatch(uuid, text, uuid, text, jsonb, timestamptz), private.atend_dispatch_candidates(app.atend_automations),
    private.atend_dispatch_run(), private.atend_dispatch_tick() from public, anon, authenticated;
  revoke all on function app.edge_atend_enqueue_auto(uuid, text, uuid, text, text, timestamptz), app.edge_atend_claim_outbound(integer) from public, anon, authenticated;
  revoke all on function app.atend_dispatch_summary(uuid), app.atend_auto_pause(uuid, boolean, text), app.atend_points_mode(uuid) from public, anon;
  grant execute on function app.atend_dispatch_summary(uuid), app.atend_auto_pause(uuid, boolean, text), app.atend_points_mode(uuid) to authenticated;

  -- 12) agendamento: rodada dos módulos a cada 5 minutos
  perform cron.schedule('v39-atend-disparos', '*/5 * * * *', 'select private.atend_dispatch_tick()');
  -- ===== fim do corpo =====

end $a$;
commit;

select exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'auto_paused') as chave_geral,
       to_regclass('app.atend_dispatch_facts') is not null as fatos,
       to_regprocedure('private.atend_dispatch_run()') is not null as despachante,
       exists (select 1 from cron.job where jobname = 'v39-atend-disparos') as cron_5min;
