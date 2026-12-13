-- ATEND_IA_2_reverter: volta as funções como eram e retira o perfil da atendente e as sugestões.
-- ATENÇÃO: apaga a tabela de sugestões (as informações já aceitas continuam em atend_knowledge). Conferido no T9 do teste.
begin;
drop function app.atend_suggestion_decide(uuid, uuid, jsonb);
drop function app.atend_suggestions_list(uuid);
drop function app.edge_atend_learn_save(uuid, jsonb);
drop function app.edge_atend_learn_claim(integer);
create or replace function app.atend_settings_get(p_church_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings;
  begin
    select * into s from app.atend_settings where church_id = p_church_id;
    return jsonb_build_object('iaLigada', coalesce(s.ai_enabled, false), 'tom', coalesce(s.ai_tone, 'acolhedor, respeitoso e objetivo'),
             'iaEmSensivel', coalesce(s.ai_on_sensitive, false), 'pausaMin', coalesce(s.ai_pause_minutes, 30),
             'franquiaUsd', coalesce(s.monthly_ai_budget_usd, 0), 'slaMin', coalesce(s.sla_team_minutes, 30), 'respostaAudio', s.audio_reply,
             'retencaoDias', coalesce(s.retention_days, 365), 'retencaoSensivelDias', coalesce(s.sensitive_retention_days, 180),
             'janelaInicio', coalesce(s.auto_window_start, 8), 'janelaFim', coalesce(s.auto_window_end, 21),
             'maxAutoPessoaDia', coalesce(s.auto_max_per_person_day, 2), 'uso', private.atend_ai_situation(p_church_id));
  end $function$;

create or replace function app.atend_settings_save(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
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
    -- ATEND_IA_1: desligar a IA pelos ajustes também passa para a equipe as conversas que estavam com ela
    if (p ->> 'iaLigada')::boolean is false and coalesce(s.ai_enabled, false) then perform private.atend_ai_handoff(p_church_id, 'IA desligada nos ajustes'); end if;
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'saved', null, p - 'tom' - 'respostaAudio');
    return app.atend_settings_get(p_church_id);
  end $function$;

create or replace function app.edge_atend_ai_context(p_conversation_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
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
  end $function$;

drop table app.atend_knowledge_suggestions;
alter table app.atend_conversations drop column learn_checked_at;
alter table app.atend_settings drop column ai_name, drop column ai_greeting, drop column ai_present_as_bot, drop column ai_emojis,
  drop column ai_length, drop column ai_team_hours, drop column ai_extra_rules, drop column ai_learn;
commit;
