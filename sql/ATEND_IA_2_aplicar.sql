-- ATEND_IA_2_aplicar: perfil da atendente + sugestões aprendidas com as respostas da equipe. Corpo idêntico ao do teste.
-- Rode só depois do ATEND_IA_2_teste_rollback passar. A base inicial da Matão vai em ATEND_IA_2_base_matao_aplicar.sql (depois deste).
begin;
do $a$
begin
  if to_regprocedure('private.atend_ai_handoff(uuid,text)') is null then raise exception 'ATEND_IA_2: falta a ATEND_IA_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'ai_name') then raise exception 'ATEND_IA_2 já está aplicado'; end if;
end $a$;
-- ===== ATEND_IA_2: perfil da atendente (nome, saudação, estilo) + sugestões aprendidas com as respostas da equipe =====

-- 1. Perfil da atendente nos ajustes
alter table app.atend_settings
  add column ai_name text,
  add column ai_greeting text,
  add column ai_present_as_bot boolean not null default false,
  add column ai_emojis boolean not null default true,
  add column ai_length text not null default 'curta',
  add column ai_team_hours text,
  add column ai_extra_rules text,
  add column ai_learn boolean not null default true,
  add constraint atend_settings_ai_name_chk check (ai_name is null or char_length(ai_name) <= 40),
  add constraint atend_settings_ai_greeting_chk check (ai_greeting is null or char_length(ai_greeting) <= 300),
  add constraint atend_settings_ai_length_chk check (ai_length in ('curta', 'media')),
  add constraint atend_settings_ai_team_hours_chk check (ai_team_hours is null or char_length(ai_team_hours) <= 200),
  add constraint atend_settings_ai_extra_rules_chk check (ai_extra_rules is null or char_length(ai_extra_rules) <= 1500);

-- 2. Conversa: quando o aprendizado já leu as respostas da equipe
alter table app.atend_conversations add column learn_checked_at timestamptz;

-- 3. Sugestões para a base (nunca entram sozinhas: alguém com atend.manage aceita ou descarta, com motivo)
create table app.atend_knowledge_suggestions (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  source text not null check (source in ('equipe', 'inicial')),
  conversation_id uuid references app.atend_conversations(id) on delete set null,
  topic text check (topic is null or char_length(topic) <= 60),
  question text not null check (char_length(btrim(question)) between 3 and 500),
  answer text not null check (char_length(btrim(answer)) between 1 and 3000),
  note text check (note is null or char_length(note) <= 500),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  knowledge_id uuid references app.atend_knowledge(id),
  decided_at timestamptz,
  decided_by_user_account_id uuid,
  decision_reason text check (decision_reason is null or char_length(decision_reason) <= 500),
  created_at timestamptz not null default now(),
  constraint atend_ks_decisao_chk check ((status = 'pending') = (decided_at is null)),
  constraint atend_ks_aceita_chk check (status <> 'accepted' or knowledge_id is not null)
);
create index atend_ks_church_status_idx on app.atend_knowledge_suggestions (church_id, status, created_at desc);
create index atend_ks_conversation_idx on app.atend_knowledge_suggestions (conversation_id);
create index atend_ks_knowledge_idx on app.atend_knowledge_suggestions (knowledge_id);
alter table app.atend_knowledge_suggestions enable row level security;
revoke all on app.atend_knowledge_suggestions from anon, authenticated;

-- 4. Ajustes: lê e grava o perfil da atendente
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
             'maxAutoPessoaDia', coalesce(s.auto_max_per_person_day, 2), 'uso', private.atend_ai_situation(p_church_id),
             -- ATEND_IA_2: perfil da atendente
             'nomeIa', s.ai_name, 'saudacao', s.ai_greeting, 'seApresentaComoIa', coalesce(s.ai_present_as_bot, false),
             'emojis', coalesce(s.ai_emojis, true), 'tamanho', coalesce(s.ai_length, 'curta'), 'horarioEquipe', s.ai_team_hours,
             'regrasExtras', s.ai_extra_rules, 'aprender', coalesce(s.ai_learn, true),
             'sugestoesPendentes', (select count(*) from app.atend_knowledge_suggestions g where g.church_id = p_church_id and g.status = 'pending'));
  end $function$;

create or replace function app.atend_settings_save(p_church_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s app.atend_settings; v_ritmo integer;
  begin
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    select * into s from app.atend_settings where church_id = p_church_id for update;
    if p ? 'tamanho' and coalesce(p ->> 'tamanho', '') not in ('curta', 'media') then
      perform app.raise_domain_error('INVALID_VALUE', 'Tamanho das respostas: curta ou media');
    end if;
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
      -- ATEND_IA_2: perfil da atendente (texto vazio limpa o campo)
      ai_name = case when p ? 'nomeIa' then nullif(left(btrim(p ->> 'nomeIa'), 40), '') else ai_name end,
      ai_greeting = case when p ? 'saudacao' then nullif(left(btrim(p ->> 'saudacao'), 300), '') else ai_greeting end,
      ai_present_as_bot = coalesce((p ->> 'seApresentaComoIa')::boolean, ai_present_as_bot),
      ai_emojis = coalesce((p ->> 'emojis')::boolean, ai_emojis),
      ai_length = coalesce(p ->> 'tamanho', ai_length),
      ai_team_hours = case when p ? 'horarioEquipe' then nullif(left(btrim(p ->> 'horarioEquipe'), 200), '') else ai_team_hours end,
      ai_extra_rules = case when p ? 'regrasExtras' then nullif(left(btrim(p ->> 'regrasExtras'), 1500), '') else ai_extra_rules end,
      ai_learn = coalesce((p ->> 'aprender')::boolean, ai_learn),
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
    perform private.atend_log(p_church_id, 'settings', p_church_id, 'saved', null, p - 'tom' - 'respostaAudio' - 'saudacao' - 'regrasExtras' - 'horarioEquipe' - 'nomeIa');
    return app.atend_settings_get(p_church_id);
  end $function$;

-- 5. Contexto da IA: perfil da atendente, primeira resposta da conversa e só a programação aberta à igreja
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
      -- ATEND_IA_2: perfil da atendente
      'perfil', jsonb_build_object('nome', s.ai_name, 'saudacao', s.ai_greeting, 'seApresentaComoIa', coalesce(s.ai_present_as_bot, false),
                                   'emojis', coalesce(s.ai_emojis, true), 'tamanho', coalesce(s.ai_length, 'curta'),
                                   'horarioEquipe', s.ai_team_hours, 'regrasExtras', s.ai_extra_rules),
      'primeiraResposta', not exists (select 1 from app.atend_messages m where m.conversation_id = c.id and m.author <> 'contact' and not m.is_internal),
      'agoraLocal', to_char(now() at time zone coalesce(nullif(ig.timezone, ''), 'America/Sao_Paulo'), 'YYYY-MM-DD HH24:MI (ID)'),
      'conversa', jsonb_build_object('id', c.id, 'status', c.status, 'tema', c.topic, 'sensivel', c.sensitivity = 'sensitive', 'contexto', c.ai_context),
      'contato', jsonb_build_object('id', ct.id, 'nome', coalesce(v_nome, nullif(split_part(btrim(coalesce(ct.wa_name, '')), ' ', 1), '')),
                                    'conhecido', ct.person_id is not null, 'recusouAutomaticas', ct.opted_out_at is not null),
      'base', coalesce((select jsonb_agg(jsonb_build_object('tema', k.topic, 'pergunta', k.question, 'resposta', k.answer) order by k.topic nulls last, k.question)
                          from (select * from app.atend_knowledge k where k.church_id = c.church_id and k.is_active
                                   and (k.valid_until is null or k.valid_until >= current_date) limit 80) k), '[]'::jsonb),
      -- ATEND_IA_2: só eventos principais abertos à igreja (as escalas internas dos ministérios e os de liderança ficam de fora)
      'eventos', coalesce((select jsonb_agg(jsonb_build_object('nome', e.name, 'tipo', e.event_type, 'inicio', e.starts_at, 'fim', e.ends_at,
                                  'local', e.location_text, 'descricao', left(e.description, 300)) order by e.starts_at)
                             from (select * from app.church_events e where e.church_id = c.church_id and e.status in ('planned', 'open')
                                      and e.parent_event_id is null and e.visibility <> 'leadership' and (e.ministry_id is null or e.visibility = 'church')
                                      and e.starts_at between now() and now() + interval '21 days' order by e.starts_at limit 30) e), '[]'::jsonb),
      'mensagens', coalesce((select jsonb_agg(jsonb_build_object('autor', m.author, 'tipo', m.msg_type, 'texto', m.body, 'midia', m.media_ref,
                                    'em', m.created_at) order by m.created_at)
                               from (select * from app.atend_messages m where m.conversation_id = c.id and not m.is_internal and m.redacted_at is null
                                      order by m.created_at desc limit 30) m), '[]'::jsonb));
  end $function$;

-- 6. Aprendizado (só a Edge, com a chave de serviço): conversas em que a equipe respondeu e que já esfriaram
create or replace function app.edge_atend_learn_claim(p_limit integer default 2)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v jsonb;
  begin
    with alvo as (
      select c.id from app.atend_conversations c
        join app.atend_settings s on s.church_id = c.church_id
       where coalesce(s.ai_learn, true)
         and c.sensitivity <> 'sensitive' and coalesce(c.topic, '') not in ('counseling', 'prayer', 'other_sensitive')
         and c.last_message_at < now() - interval '20 minutes'
         and exists (select 1 from app.atend_messages m where m.conversation_id = c.id and m.author = 'human' and not m.is_internal
                        and m.redacted_at is null and m.created_at > coalesce(c.learn_checked_at, '-infinity'::timestamptz))
         and coalesce((private.atend_ai_situation(c.church_id) ->> 'pct')::numeric, 100) < 100
       order by c.last_message_at
       limit greatest(1, least(coalesce(p_limit, 2), 5))
       for update of c skip locked)
    , marcadas as (update app.atend_conversations c set learn_checked_at = now() from alvo where c.id = alvo.id returning c.id, c.church_id)
    select coalesce(jsonb_agg(jsonb_build_object('conversaId', id, 'igrejaId', church_id)), '[]'::jsonb) into v from marcadas;
    return v;
  end $function$;

create or replace function app.edge_atend_learn_save(p_conversation_id uuid, p_items jsonb)
 returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare c app.atend_conversations; i jsonb; n integer := 0; v_q text; v_a text; v_t text;
  begin
    select * into c from app.atend_conversations where id = p_conversation_id;
    if not found or c.sensitivity = 'sensitive' then return 0; end if;
    if jsonb_typeof(p_items) <> 'array' then return 0; end if;
    for i in select value from jsonb_array_elements(p_items) limit 3 loop
      v_q := left(btrim(coalesce(i ->> 'pergunta', '')), 500);
      v_a := left(btrim(coalesce(i ->> 'resposta', '')), 3000);
      v_t := nullif(left(btrim(coalesce(i ->> 'tema', '')), 60), '');
      continue when char_length(v_q) < 3 or char_length(v_a) < 1;
      -- não repete o que já está na base nem o que já está esperando revisão
      continue when exists (select 1 from app.atend_knowledge k where k.church_id = c.church_id and lower(btrim(k.question)) = lower(v_q));
      continue when exists (select 1 from app.atend_knowledge_suggestions g where g.church_id = c.church_id and g.status = 'pending' and lower(btrim(g.question)) = lower(v_q));
      insert into app.atend_knowledge_suggestions (church_id, source, conversation_id, topic, question, answer)
      values (c.church_id, 'equipe', c.id, v_t, v_q, v_a);
      n := n + 1;
    end loop;
    if n > 0 then perform private.atend_log(c.church_id, 'conversation', c.id, 'knowledge_suggested', null, jsonb_build_object('qtd', n)); end if;
    return n;
  end $function$;

-- 7. Revisão das sugestões (quem configura o Atendimento)
create or replace function app.atend_suggestions_list(p_church_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'origem', g.source, 'tema', g.topic, 'pergunta', g.question, 'resposta', g.answer,
                       'nota', g.note, 'conversaId', g.conversation_id, 'em', g.created_at) order by g.source desc, g.created_at)
                       from app.atend_knowledge_suggestions g where g.church_id = p_church_id and g.status = 'pending'), '[]'::jsonb);
  end $function$;

create or replace function app.atend_suggestion_decide(p_church_id uuid, p_id uuid, p jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); g app.atend_knowledge_suggestions; v_k uuid;
          v_q text := btrim(coalesce(p ->> 'pergunta', '')); v_a text := btrim(coalesce(p ->> 'resposta', ''));
          v_t text := nullif(left(btrim(coalesce(p ->> 'tema', '')), 60), ''); v_m text := nullif(left(btrim(coalesce(p ->> 'motivo', '')), 500), '');
  begin
    select * into g from app.atend_knowledge_suggestions where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Sugestao nao encontrada'); end if;
    if g.status <> 'pending' then perform app.raise_domain_error('ALREADY_DECIDED', 'Sugestao ja revisada'); end if;
    if coalesce((p ->> 'aceitar')::boolean, false) then
      if v_q = '' then v_q := g.question; end if;
      if v_a = '' then v_a := g.answer; end if;
      if v_t is null and not (p ? 'tema') then v_t := g.topic; end if;
      if v_a ~* '\(preencher' or v_a ~ '\[CONFIRMAR\]' then
        perform app.raise_domain_error('ANSWER_INCOMPLETE', 'Complete a resposta antes de aceitar');
      end if;
      insert into app.atend_knowledge (church_id, topic, question, answer, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_t, left(v_q, 500), left(v_a, 3000), v_me, v_me) returning id into v_k;
      update app.atend_knowledge_suggestions set status = 'accepted', knowledge_id = v_k, decided_at = now(), decided_by_user_account_id = v_me,
             decision_reason = v_m where id = g.id;
      perform private.atend_log(p_church_id, 'knowledge', v_k, 'saved', null, jsonb_build_object('sugestao', g.id));
      return jsonb_build_object('aceita', true, 'id', v_k);
    end if;
    update app.atend_knowledge_suggestions set status = 'rejected', decided_at = now(), decided_by_user_account_id = v_me,
           decision_reason = coalesce(v_m, 'Descartada') where id = g.id;
    perform private.atend_log(p_church_id, 'knowledge', g.id, 'suggestion_rejected', coalesce(v_m, 'Descartada'), '{}'::jsonb);
    return jsonb_build_object('aceita', false);
  end $function$;

-- 8. Privilégios: as edge_* só para a chave de serviço; as da tela para quem está logado (a permissão é conferida dentro)
revoke all on function app.edge_atend_learn_claim(integer) from public, anon, authenticated;
revoke all on function app.edge_atend_learn_save(uuid, jsonb) from public, anon, authenticated;
grant execute on function app.edge_atend_learn_claim(integer) to service_role;
grant execute on function app.edge_atend_learn_save(uuid, jsonb) to service_role;
revoke all on function app.atend_suggestions_list(uuid) from public, anon;
revoke all on function app.atend_suggestion_decide(uuid, uuid, jsonb) from public, anon;
grant execute on function app.atend_suggestions_list(uuid) to authenticated;
grant execute on function app.atend_suggestion_decide(uuid, uuid, jsonb) to authenticated;

commit;

select (select count(*) from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name like 'ai\_%' escape '\') as colunas_ai,
       to_regclass('app.atend_knowledge_suggestions') is not null as tabela_sugestoes,
       to_regprocedure('app.edge_atend_learn_claim(integer)') is not null as aprendizado,
       position('ATEND_IA_2' in pg_get_functiondef('app.edge_atend_ai_context(uuid)'::regprocedure)) > 0 as contexto_ok;
