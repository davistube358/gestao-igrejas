-- ATEND_IA_1_reverter: volta as funções ao estado anterior e retira a chave. Não mexe em conversas nem em histórico.
begin;
drop function app.atend_ai_toggle(uuid, boolean, text);
  create or replace function app.atend_settings_save(p_church_id uuid, p jsonb)
  returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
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

  create or replace function app.atend_channel_create(p_church_id uuid, p_name text, p_terms_version text)
  returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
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

  create or replace function app.edge_atend_inbound(p_channel_id uuid, p_phone text, p_name text, p_external_id text, p_type text, p_body text, p_media_ref text default null)
  returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare
    k app.atend_channels; s app.atend_settings; ct app.atend_contacts; cv app.atend_conversations;
    v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
    v_type text := coalesce(nullif(p_type, ''), 'text');
    v_ext text := nullif(btrim(coalesce(p_external_id, '')), '');
    v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb;
  begin
    select * into k from app.atend_channels where id = p_channel_id and is_active;
    if not found then perform app.raise_domain_error('CHANNEL_NOT_FOUND', 'Canal nao encontrado'); end if;
    if v_ext is not null and exists (select 1 from app.atend_messages where channel_id = k.id and external_id = v_ext) then
      return jsonb_build_object('duplicada', true);
    end if;
    if length(v_digits) not between 10 and 15 then perform app.raise_domain_error('PHONE_INVALID', 'Telefone invalido'); end if;
    if v_type not in ('text', 'image', 'audio', 'video', 'document', 'location', 'sticker', 'other') then v_type := 'other'; end if;
    select * into s from app.atend_settings where church_id = k.church_id;

    insert into app.atend_contacts (church_id, phone_digits, wa_name)
    values (k.church_id, v_digits, nullif(left(btrim(coalesce(p_name, '')), 120), ''))
    on conflict (church_id, phone_digits) do update set wa_name = coalesce(excluded.wa_name, app.atend_contacts.wa_name), updated_at = now()
    returning * into ct;

    if ct.link_status in ('unlinked', 'ambiguous') then
      select o_person, o_n into v_p, v_n from private.atend_match(k.church_id, v_digits);
      update app.atend_contacts
         set person_id = v_p,
             link_status = case when v_n = 1 then 'linked' when v_n > 1 then 'ambiguous' else 'unlinked' end,
             link_method = case when v_n = 1 then 'auto_phone' end,
             linked_at = case when v_n = 1 then now() end
       where id = ct.id returning * into ct;
    end if;

    select * into cv from app.atend_conversations where channel_id = k.id and contact_id = ct.id and status <> 'closed' for update;
    if not found then
      v_ai := coalesce(s.ai_enabled, false) and k.ai_enabled;
      insert into app.atend_conversations (church_id, channel_id, contact_id, status, topic, waiting_team_since)
      values (k.church_id, k.id, ct.id, case when v_ai then 'ai' else 'waiting' end,
              case when ct.person_id is null then 'visitor' else 'general' end, case when v_ai then null else now() end)
      returning * into cv;
    end if;

    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, media_ref, external_id, delivery_status)
    values (k.church_id, k.id, cv.id, 'in', 'contact', v_type, left(p_body, 8000), p_media_ref, v_ext, 'delivered')
    on conflict (channel_id, external_id) where external_id is not null do nothing
    returning id into v_msg;
    if v_msg is null then return jsonb_build_object('duplicada', true); end if;

    update app.atend_conversations
       set last_message_at = now(), last_inbound_at = now(), unread_count = unread_count + 1, updated_at = now(),
           last_preview = case when sensitivity = 'standard' then left(coalesce(nullif(btrim(p_body), ''), '[' || v_type || ']'), 140) end
     where id = cv.id returning * into cv;

    if lower(btrim(coalesce(p_body, ''))) ~ '^(sair|parar|pare|stop)[.!]*$' then
      update app.atend_contacts set opted_out_at = now(), opt_out_reason = 'pedido pelo WhatsApp', updated_at = now()
       where id = ct.id and opted_out_at is null;
    end if;

    v_sit := private.atend_ai_situation(k.church_id);
    v_ai := cv.status = 'ai' and (cv.sensitivity = 'standard' or coalesce(s.ai_on_sensitive, false))
            and (cv.ai_paused_until is null or cv.ai_paused_until < now())
            and coalesce(s.ai_enabled, false) and k.ai_enabled and coalesce((v_sit ->> 'pct')::numeric, 100) < 100;
    return jsonb_build_object('duplicada', false, 'mensagemId', v_msg, 'conversaId', cv.id, 'contatoId', ct.id, 'igrejaId', k.church_id,
                              'vinculo', ct.link_status, 'pessoaId', ct.person_id, 'statusConversa', cv.status, 'iaPode', v_ai,
                              'ultimaEntrada', cv.last_inbound_at);
  end $f$;

drop function private.atend_ai_handoff(uuid, text);
commit;
