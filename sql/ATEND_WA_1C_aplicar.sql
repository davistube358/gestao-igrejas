-- ATEND_WA_1C_aplicar (06/12/2026): funções que a Edge "atend" e as telas do Atendimento WhatsApp precisam.
-- Teste ATEND_WA_1C_teste_rollback T1–T9 passou em 06/12/2026; a estrutura abaixo é a mesma do teste, sem alteração.
-- Cria: RPCs do app (canal, configurações, base, devolver para IA, encerrar canal) e RPCs da Edge (ligar instância,
-- contexto/resposta da IA, pedir equipe, oração, nome, eco do celular, entrega). Troca a regra do autor "equipe" para aceitar
-- mensagem enviada pelo celular da igreja (metadata origem = celular). Não apaga nem altera dados.

begin;

do $a$
begin
  if to_regclass('app.atend_channels') is null then raise exception 'ATEND_WA_1C: falta aplicar a ATEND_WA_1'; end if;
  if to_regprocedure('app.atend_channel_create(uuid,text,text)') is not null then raise exception 'ATEND_WA_1C já está aplicado'; end if;
  if not exists (select 1 from pg_constraint where conname = 'atend_messages_check1' and conrelid = 'app.atend_messages'::regclass) then
    raise exception 'ATEND_WA_1C: regra atend_messages_check1 não encontrada (banco diferente do testado)';
  end if;

  -- mensagem que a equipe mandou pelo próprio celular: autor "equipe" sem usuário do app (origem no metadata)
  alter table app.atend_messages drop constraint atend_messages_check1;
  alter table app.atend_messages add constraint atend_messages_human_author_chk
    check (author <> 'human' or author_user_account_id is not null or metadata ->> 'origem' = 'celular');

  -- ---------- app (authenticated) ----------
  create function app.atend_channel_create(p_church_id uuid, p_name text, p_terms_version text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); k app.atend_channels;
  begin
    if length(btrim(coalesce(p_terms_version, ''))) = 0 then perform app.raise_domain_error('TERMS_REQUIRED', 'Aceite o termo da conexao nao oficial'); end if;
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    if found then return jsonb_build_object('id', k.id, 'novo', false, 'instancia', k.external_instance_id); end if;
    insert into app.atend_channels (church_id, provider, display_name, unofficial_terms_version, unofficial_terms_accepted_at,
                                    unofficial_terms_accepted_by, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, 'zapster_qr', coalesce(nullif(left(btrim(p_name), 80), ''), 'WhatsApp da igreja'), left(btrim(p_terms_version), 40), now(), v_me, v_me, v_me)
    returning * into k;
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    perform private.atend_log(p_church_id, 'channel', k.id, 'created', null, jsonb_build_object('termo', k.unofficial_terms_version));
    return jsonb_build_object('id', k.id, 'novo', true, 'instancia', null);
  end $f$;

  -- para a Edge (chamada com o JWT de quem está na tela): devolve a instância só para quem pode configurar
  create function app.atend_channel_manage(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); k app.atend_channels;
  begin
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    if not found then return null; end if;
    return jsonb_build_object('id', k.id, 'instancia', k.external_instance_id, 'status', k.connection_status, 'qrcode', k.qrcode_current,
                              'qrcodeEm', k.qrcode_updated_at, 'numero', k.connected_number, 'motivo', k.status_reason,
                              'restritoAte', k.restricted_until, 'iaLigada', k.ai_enabled, 'ritmoMs', k.send_interval_ms,
                              'limiteDiario', k.daily_auto_limit, 'nome', k.display_name, 'webhookOk', k.webhook_token_hash is not null);
  end $f$;

  create function app.atend_channel_status(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.view'); k app.atend_channels;
  begin
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1;
    if not found then return jsonb_build_object('existe', false); end if;
    return jsonb_build_object('existe', true, 'status', k.connection_status, 'numero', k.connected_number, 'iaLigada', k.ai_enabled,
                              'aguardando', (select count(*) from app.atend_conversations c where c.church_id = p_church_id and c.status = 'waiting'));
  end $f$;

  create function app.atend_settings_get(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings;
  begin
    select * into s from app.atend_settings where church_id = p_church_id;
    return jsonb_build_object('iaLigada', coalesce(s.ai_enabled, false), 'tom', coalesce(s.ai_tone, 'acolhedor, respeitoso e objetivo'),
             'iaEmSensivel', coalesce(s.ai_on_sensitive, false), 'pausaMin', coalesce(s.ai_pause_minutes, 30),
             'franquiaUsd', coalesce(s.monthly_ai_budget_usd, 0), 'slaMin', coalesce(s.sla_team_minutes, 30), 'respostaAudio', s.audio_reply,
             'retencaoDias', coalesce(s.retention_days, 365), 'retencaoSensivelDias', coalesce(s.sensitive_retention_days, 180),
             'janelaInicio', coalesce(s.auto_window_start, 8), 'janelaFim', coalesce(s.auto_window_end, 21),
             'maxAutoPessoaDia', coalesce(s.auto_max_per_person_day, 2), 'uso', private.atend_ai_situation(p_church_id));
  end $f$;

  create function app.atend_settings_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings; v_ritmo integer;
  begin
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    select * into s from app.atend_settings where church_id = p_church_id for update;
    update app.atend_settings set
      ai_enabled = coalesce((p ->> 'iaLigada')::boolean, ai_enabled),
      ai_tone = coalesce(nullif(left(btrim(p ->> 'tom'), 300), ''), ai_tone),
      ai_on_sensitive = coalesce((p ->> 'iaEmSensivel')::boolean, ai_on_sensitive),
      ai_pause_minutes = coalesce((p ->> 'pausaMin')::integer, ai_pause_minutes),
      monthly_ai_budget_usd = coalesce((p ->> 'franquiaUsd')::numeric, monthly_ai_budget_usd),
      sla_team_minutes = coalesce((p ->> 'slaMin')::integer, sla_team_minutes),
      audio_reply = case when p ? 'respostaAudio' then nullif(left(btrim(p ->> 'respostaAudio'), 1000), '') else audio_reply end,
      retention_days = coalesce((p ->> 'retencaoDias')::integer, retention_days),
      sensitive_retention_days = coalesce((p ->> 'retencaoSensivelDias')::integer, sensitive_retention_days),
      auto_window_start = coalesce((p ->> 'janelaInicio')::smallint, auto_window_start),
      auto_window_end = coalesce((p ->> 'janelaFim')::smallint, auto_window_end),
      auto_max_per_person_day = coalesce((p ->> 'maxAutoPessoaDia')::smallint, auto_max_per_person_day),
      updated_at = now(), updated_by_user_account_id = v_me
     where church_id = p_church_id;
    v_ritmo := (p ->> 'ritmoMs')::integer;
    if v_ritmo is not null and v_ritmo < 3000 then
      perform app.raise_domain_error('RHYTHM_TOO_FAST', 'Intervalo minimo entre mensagens: 3 segundos (protege o numero contra bloqueio)');
    end if;
    update app.atend_channels set
      ai_enabled = coalesce((p ->> 'iaLigada')::boolean, ai_enabled),
      send_interval_ms = coalesce(v_ritmo, send_interval_ms),
      daily_auto_limit = coalesce((p ->> 'limiteDiario')::integer, daily_auto_limit),
      updated_at = now(), updated_by_user_account_id = v_me
     where church_id = p_church_id and is_active;
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'saved', null, p - 'tom' - 'respostaAudio');
    return app.atend_settings_get(p_church_id);
  end $f$;

  create function app.atend_knowledge_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'tema', k.topic, 'pergunta', k.question, 'resposta', k.answer,
                       'ativo', k.is_active, 'validoAte', k.valid_until) order by k.is_active desc, k.topic nulls last, k.question)
                       from app.atend_knowledge k where k.church_id = p_church_id), '[]'::jsonb);
  end $f$;

  create function app.atend_return_to_ai(p_church_id uuid, p_conversation_id uuid) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply'); c app.atend_conversations; s app.atend_settings;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.status = 'closed' then perform app.raise_domain_error('CONVERSATION_CLOSED', 'Conversa encerrada'); end if;
    select * into s from app.atend_settings where church_id = p_church_id;
    if c.sensitivity = 'sensitive' and not coalesce(s.ai_on_sensitive, false) then
      perform app.raise_domain_error('SENSITIVE_STAYS_HUMAN', 'Conversa sensivel fica com a equipe');
    end if;
    update app.atend_conversations set status = 'ai', ai_paused_until = null, needs_human = false, needs_human_reason = null,
           waiting_team_since = null, assigned_user_account_id = null, updated_at = now() where id = c.id;
    perform private.atend_log(p_church_id, 'conversation', c.id, 'returned_to_ai', null, jsonb_build_object('status_anterior', c.status));
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.atend_channel_deactivate(p_church_id uuid, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); k app.atend_channels;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into k from app.atend_channels where church_id = p_church_id and is_active and provider <> 'simulador' order by created_at limit 1 for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Canal nao encontrado'); end if;
    update app.atend_channels set is_active = false, deactivated_at = now(), deactivation_reason = btrim(p_reason), ai_enabled = false,
           connection_status = 'disconnected', webhook_token_hash = null, updated_at = now(), updated_by_user_account_id = v_me where id = k.id;
    update app.atend_messages set delivery_status = 'cancelled', error = 'canal encerrado'
     where channel_id = k.id and direction = 'out' and delivery_status in ('pending', 'sending');
    perform private.atend_log(p_church_id, 'channel', k.id, 'deactivated', btrim(p_reason), '{}'::jsonb);
    return jsonb_build_object('ok', true, 'instancia', k.external_instance_id);
  end $f$;

  -- ---------- Edge (service_role) ----------
  create function app.edge_atend_channel_attach(p_channel_id uuid, p_instance_id text, p_webhook_hash text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  begin
    if length(btrim(coalesce(p_instance_id, ''))) = 0 or length(coalesce(p_webhook_hash, '')) < 32 then
      perform app.raise_domain_error('INVALID', 'Instancia ou hash invalido');
    end if;
    update app.atend_channels set external_instance_id = btrim(p_instance_id), webhook_token_hash = p_webhook_hash,
           connection_status = case when connection_status = 'waiting' then 'connecting' else connection_status end, updated_at = now()
     where id = p_channel_id and is_active;
    if not found then perform app.raise_domain_error('CHANNEL_NOT_FOUND', 'Canal nao encontrado'); end if;
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.edge_atend_ai_context(p_conversation_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare c app.atend_conversations; ct app.atend_contacts; s app.atend_settings; ig app.churches; v_nome text;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id;
    if not found then return null; end if;
    select * into ct from app.atend_contacts where id = c.contact_id;
    select * into s from app.atend_settings where church_id = c.church_id;
    select * into ig from app.churches where id = c.church_id;
    if ct.person_id is not null then
      select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_nome from app.people p where p.id = ct.person_id;
    end if;
    return jsonb_build_object(
      'igreja', jsonb_build_object('id', ig.id, 'nome', ig.name, 'fuso', coalesce(nullif(ig.timezone, ''), 'America/Sao_Paulo'),
                                   'endereco', ig.legal_address),
      'tom', coalesce(s.ai_tone, 'acolhedor, respeitoso e objetivo'),
      'agoraLocal', to_char(now() at time zone coalesce(nullif(ig.timezone, ''), 'America/Sao_Paulo'), 'YYYY-MM-DD HH24:MI (ID)'),
      'conversa', jsonb_build_object('id', c.id, 'status', c.status, 'tema', c.topic, 'sensivel', c.sensitivity = 'sensitive', 'contexto', c.ai_context),
      'contato', jsonb_build_object('id', ct.id, 'nome', coalesce(v_nome, nullif(split_part(btrim(coalesce(ct.wa_name, '')), ' ', 1), '')),
                                    'conhecido', ct.person_id is not null, 'recusouAutomaticas', ct.opted_out_at is not null),
      'base', coalesce((select jsonb_agg(jsonb_build_object('tema', k.topic, 'pergunta', k.question, 'resposta', k.answer) order by k.topic nulls last, k.question)
                          from (select * from app.atend_knowledge k where k.church_id = c.church_id and k.is_active
                                   and (k.valid_until is null or k.valid_until >= current_date) limit 80) k), '[]'::jsonb),
      'eventos', coalesce((select jsonb_agg(jsonb_build_object('nome', e.name, 'tipo', e.event_type, 'inicio', e.starts_at, 'fim', e.ends_at,
                                  'local', e.location_text, 'descricao', left(e.description, 300)) order by e.starts_at)
                             from (select * from app.church_events e where e.church_id = c.church_id and e.status in ('planned', 'open')
                                      and e.starts_at between now() and now() + interval '21 days' order by e.starts_at limit 30) e), '[]'::jsonb),
      'mensagens', coalesce((select jsonb_agg(jsonb_build_object('autor', m.author, 'tipo', m.msg_type, 'texto', m.body, 'midia', m.media_ref,
                                    'em', m.created_at) order by m.created_at)
                               from (select * from app.atend_messages m where m.conversation_id = c.id and not m.is_internal and m.redacted_at is null
                                      order by m.created_at desc limit 30) m), '[]'::jsonb));
  end $f$;

  create function app.edge_atend_ai_reply(p_conversation_id uuid, p_parts text[], p_meta jsonb default '{}'::jsonb) returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare c app.atend_conversations; v_i integer := 0; v_part text;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.status = 'ai' then
      foreach v_part in array coalesce(p_parts, '{}'::text[]) loop
        continue when length(btrim(coalesce(v_part, ''))) = 0;
        insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
        values (c.church_id, c.channel_id, c.id, 'out', 'ai', 'text', left(btrim(v_part), 4000), 'pending',
                now() + make_interval(secs => v_i * 2), coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('parte', v_i + 1));
        v_i := v_i + 1;
      end loop;
    end if;
    update app.atend_conversations set ai_running_until = null, unread_count = case when v_i > 0 then 0 else unread_count end,
           last_message_at = case when v_i > 0 then now() else last_message_at end, updated_at = now(),
           ai_context = case when p_meta ? 'contexto' then coalesce(p_meta -> 'contexto', '{}'::jsonb) else ai_context end
     where id = c.id;
    return v_i;
  end $f$;

  create function app.edge_atend_need_human(p_conversation_id uuid, p_reason text, p_topic text default null) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare c app.atend_conversations; v_sens boolean := p_topic in ('prayer', 'counseling', 'other_sensitive');
  begin
    select * into c from app.atend_conversations where id = p_conversation_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.status = 'closed' then return jsonb_build_object('ok', false); end if;
    update app.atend_conversations set
      status = case when status = 'human' then 'human' else 'waiting' end,
      needs_human = true, needs_human_reason = left(coalesce(nullif(btrim(p_reason), ''), 'pedido de atendimento'), 300),
      waiting_team_since = coalesce(waiting_team_since, now()), ai_running_until = null,
      sensitivity = case when v_sens then 'sensitive' else sensitivity end,
      topic = case when v_sens or (p_topic in ('visitor', 'event', 'gc', 'other') and topic = 'general') then p_topic else topic end,
      last_preview = case when v_sens or sensitivity = 'sensitive' then null else last_preview end,
      updated_at = now()
     where id = c.id;
    perform private.atend_log(c.church_id, 'conversation', c.id, 'needs_human', left(p_reason, 300), jsonb_build_object('tema', p_topic, 'por', 'ia'));
    return jsonb_build_object('ok', true, 'sensivel', v_sens or c.sensitivity = 'sensitive');
  end $f$;

  create function app.edge_atend_prayer(p_conversation_id uuid, p_text text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare c app.atend_conversations; v_person uuid; v_id uuid;
  begin
    if length(btrim(coalesce(p_text, ''))) < 3 then perform app.raise_domain_error('TEXT_INVALID', 'Pedido vazio'); end if;
    select * into c from app.atend_conversations where id = p_conversation_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Conversa nao encontrada'); end if;
    if c.prayer_request_id is not null then return jsonb_build_object('id', c.prayer_request_id, 'novo', false); end if;
    select person_id into v_person from app.atend_contacts where id = c.contact_id;
    insert into app.prayer_requests (church_id, requester_person_id, title, request_text, visibility, status)
    values (c.church_id, v_person, 'Pedido pelo WhatsApp', left(btrim(p_text), 2000), 'private', 'open') returning id into v_id;
    update app.atend_conversations set prayer_request_id = v_id, updated_at = now() where id = c.id;
    perform app.edge_atend_need_human(c.id, 'pedido de oração', 'prayer');
    return jsonb_build_object('id', v_id, 'novo', true);
  end $f$;

  create function app.edge_atend_contact_name(p_conversation_id uuid, p_name text) returns boolean
  language sql security definer set search_path to 'pg_catalog', 'app' as $f$
    update app.atend_contacts ct set wa_name = left(btrim(p_name), 120), updated_at = now()
      from app.atend_conversations c where c.id = p_conversation_id and ct.id = c.contact_id and length(btrim(coalesce(p_name, ''))) between 2 and 120
    returning true
  $f$;

  -- mensagem "enviada" vinda do provedor: se foi a fila que mandou, só grava o id do WhatsApp; se foi o celular da igreja,
  -- entra como resposta da equipe e pausa a IA
  create function app.edge_atend_phone_echo(p_channel_id uuid, p_phone text, p_external_id text, p_body text, p_from_phone boolean) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare k app.atend_channels; ct app.atend_contacts; cv app.atend_conversations; v_m uuid; v_pause integer;
          v_ext text := nullif(btrim(coalesce(p_external_id, '')), '');
  begin
    select * into k from app.atend_channels where id = p_channel_id and is_active;
    if not found or v_ext is null then return 'ignorado'; end if;
    if exists (select 1 from app.atend_messages where channel_id = k.id and external_id = v_ext) then return 'duplicado'; end if;
    select * into ct from app.atend_contacts where church_id = k.church_id
       and private.atend_phone_keys(phone_digits) && private.atend_phone_keys(p_phone) order by created_at limit 1;
    if not found then return 'sem_contato'; end if;
    -- mesma conversa, mesmo texto, enviada pela fila nos últimos 5 min: é o eco da nossa própria mensagem
    select m.id into v_m from app.atend_messages m join app.atend_conversations c2 on c2.id = m.conversation_id
     where m.channel_id = k.id and c2.contact_id = ct.id and m.direction = 'out' and m.delivery_status = 'sent'
       and m.sent_at > now() - interval '5 minutes' and coalesce(m.body, '') = coalesce(p_body, '')
       and coalesce(m.metadata ->> 'wa_id', '') = ''
     order by m.sent_at desc limit 1;
    if v_m is not null then
      update app.atend_messages set metadata = metadata || jsonb_build_object('wa_id', v_ext) where id = v_m;
      return 'eco_da_fila';
    end if;
    if not coalesce(p_from_phone, false) then return 'sem_par'; end if;
    select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
    if not found then
      insert into app.atend_conversations (church_id, channel_id, contact_id, status) values (k.church_id, k.id, ct.id, 'human') returning * into cv;
    end if;
    select ai_pause_minutes into v_pause from app.atend_settings where church_id = k.church_id;
    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, external_id, delivery_status, sent_at, metadata)
    values (k.church_id, k.id, cv.id, 'out', 'human', 'text', left(p_body, 8000), v_ext, 'sent', now(), jsonb_build_object('origem', 'celular'));
    update app.atend_conversations set status = 'human', ai_paused_until = now() + make_interval(mins => coalesce(v_pause, 30)),
           needs_human = false, waiting_team_since = null, unread_count = 0, last_message_at = now(), updated_at = now() where id = cv.id;
    return 'equipe_pelo_celular';
  end $f$;

  create function app.edge_atend_delivery(p_channel_id uuid, p_external_id text, p_status text) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_rank integer := case p_status when 'delivered' then 1 when 'read' then 2 else 0 end;
  begin
    if v_rank = 0 then return 'ignorado'; end if;
    update app.atend_messages m set delivery_status = p_status
     where m.channel_id = p_channel_id and m.direction = 'out' and (m.external_id = p_external_id or m.metadata ->> 'wa_id' = p_external_id)
       and (case m.delivery_status when 'sent' then 0 when 'delivered' then 1 when 'read' then 2 else 9 end) < v_rank;
    return case when found then 'atualizado' else 'sem_mudanca' end;
  end $f$;

  -- grants
  revoke all on function app.atend_channel_create(uuid, text, text), app.atend_channel_manage(uuid), app.atend_channel_status(uuid),
                         app.atend_settings_get(uuid), app.atend_settings_save(uuid, jsonb), app.atend_knowledge_list(uuid),
                         app.atend_return_to_ai(uuid, uuid), app.atend_channel_deactivate(uuid, text) from public, anon;
  grant execute on function app.atend_channel_create(uuid, text, text), app.atend_channel_manage(uuid), app.atend_channel_status(uuid),
                            app.atend_settings_get(uuid), app.atend_settings_save(uuid, jsonb), app.atend_knowledge_list(uuid),
                            app.atend_return_to_ai(uuid, uuid), app.atend_channel_deactivate(uuid, text) to authenticated;
  revoke all on function app.edge_atend_channel_attach(uuid, text, text), app.edge_atend_ai_context(uuid), app.edge_atend_ai_reply(uuid, text[], jsonb),
                         app.edge_atend_need_human(uuid, text, text), app.edge_atend_prayer(uuid, text), app.edge_atend_contact_name(uuid, text),
                         app.edge_atend_phone_echo(uuid, text, text, text, boolean), app.edge_atend_delivery(uuid, text, text) from public, anon, authenticated;
  grant execute on function app.edge_atend_channel_attach(uuid, text, text), app.edge_atend_ai_context(uuid), app.edge_atend_ai_reply(uuid, text[], jsonb),
                            app.edge_atend_need_human(uuid, text, text), app.edge_atend_prayer(uuid, text), app.edge_atend_contact_name(uuid, text),
                            app.edge_atend_phone_echo(uuid, text, text, text, boolean), app.edge_atend_delivery(uuid, text, text) to service_role;
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'app' and p.proname in ('atend_channel_create', 'atend_channel_manage', 'atend_channel_status', 'atend_settings_get',
               'atend_settings_save', 'atend_knowledge_list', 'atend_return_to_ai', 'atend_channel_deactivate', 'edge_atend_channel_attach',
               'edge_atend_ai_context', 'edge_atend_ai_reply', 'edge_atend_need_human', 'edge_atend_prayer', 'edge_atend_contact_name',
               'edge_atend_phone_echo', 'edge_atend_delivery')) = 16 as funcoes_criadas,
       exists (select 1 from pg_constraint where conname = 'atend_messages_human_author_chk') as regra_autor_nova,
       not exists (select 1 from pg_constraint where conname = 'atend_messages_check1') as regra_antiga_trocada,
       not has_function_privilege('authenticated', 'app.edge_atend_ai_context(uuid)', 'execute') as edge_so_service_role,
       has_function_privilege('authenticated', 'app.atend_channel_status(uuid)', 'execute') as app_para_usuario;
