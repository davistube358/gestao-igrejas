-- ATEND_IA_2_teste_rollback: perfil da atendente (nome, saudação, estilo), sugestões aprendidas com as respostas da equipe e base inicial da Matão.
-- Testa dentro de uma transação e desfaz tudo.
--   T1 perfil gravado/lido; T2 sem permissão; T3 contexto da IA (perfil, primeira resposta, sem eventos internos);
--   T4 aprendizado pega só conversa respondida pela equipe, uma vez, sem sensível; T5 sugestões sem repetição;
--   T6 aceitar/descartar; T7 base inicial como sugestão, sem duplicar; T8 privilégios; T9 o reverter volta as funções como eram.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_IA_2 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8 T9
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_k uuid; v_ct uuid; v_cv uuid; v_cv2 uuid; v_ua uuid; v_sg uuid; v_n integer; v_r text; v_j jsonb; v_res text := '';
  v_fone text := '5599' || lpad((floor(random() * 1e9))::bigint::text, 9, '0');
  v_a1 text; v_a2 text; v_a3 text;
  v_base text := $base$
insert into app.atend_knowledge_suggestions (church_id, source, topic, question, answer, note)
select '51ee3c29-8b22-4492-a2ee-b3d7969f5426'::uuid, 'inicial', x.tema, x.pergunta, x.resposta, x.nota
  from (values
  ('Cultos', 'Quais são os horários dos cultos?',
   'Nossos cultos são aos domingos, às 10h e às 19h, e às quartas-feiras, às 20h. Será uma alegria receber você!',
   'Do cadastro de cultos fixos (Configurações).'),
  ('Endereço', 'Onde fica a igreja? Qual o endereço?',
   'A Viver Church Matão fica na Rua Rui Barbosa, 1511, Vila Santa Cruz, Matão/SP (CEP 15990-330).',
   'Do endereço cadastrado da igreja.'),
  ('Visitante', 'Nunca fui à igreja. Posso ir mesmo sem conhecer ninguém?',
   'Pode sim, você é muito bem-vindo! É só chegar alguns minutos antes do culto. (preencher: quem recebe o visitante na porta, se há café ou momento de boas-vindas)',
   '[CONFIRMAR] como é a recepção de quem vem pela primeira vez.'),
  ('Visitante', 'Precisa ir com roupa social?',
   '(preencher: por exemplo, "Não, venha do jeito que você se sentir bem.")',
   '[CONFIRMAR] orientação sobre roupa.'),
  ('Visitante', 'Quanto tempo dura o culto?',
   '(preencher: duração média de cada culto)',
   '[CONFIRMAR] duração.'),
  ('Kids', 'Tem lugar para as crianças durante o culto?',
   'Sim! O Kids funciona durante os cultos, na sala Kids, com uma equipe cuidando das crianças. (preencher: idades atendidas e em quais cultos funciona)',
   '[CONFIRMAR] idades e cultos. Pela agenda, o Kids aparece nos cultos de domingo à noite e de quarta.'),
  ('GC', 'O que é GC? Como faço para participar de um?',
   'O GC é um grupo que se reúne durante a semana nas casas, para conversar sobre a Palavra, orar e fazer amizades. Me diga o seu bairro que a equipe indica o GC mais perto de você.',
   'A IA passa para a equipe quem quiser entrar num GC.'),
  ('Ministérios', 'Quero servir na igreja. Como faço?',
   'Que bom! Hoje temos as equipes de Música, Mídia, Kids, Coffee e Voluntários. Me conta onde você gostaria de servir que alguém da equipe fala com você.',
   'Lista dos ministérios ativos no 2Gather.'),
  ('Coffee', 'Tem café na igreja?',
   'Temos o Coffee, que funciona nos dias de culto. (preencher: se abre antes e/ou depois do culto)',
   '[CONFIRMAR] horário do Coffee.'),
  ('Pastor', 'Quem é o pastor da igreja?',
   'O pastor da Viver Church Matão é o Pr. Rafael Ferreira.',
   '[CONFIRMAR] como ele prefere ser chamado (Pr. Rafael?). Do responsável cadastrado da igreja.'),
  ('Pastor', 'Quero conversar com o pastor. Como faço?',
   'Claro! Vou passar seu pedido para a equipe pastoral, que fala com você por aqui para combinar o melhor horário.',
   'A IA chama a equipe nesse caso.'),
  ('Oração', 'Vocês podem orar por mim?',
   'Com certeza. Me conta o seu pedido que eu registro para a equipe pastoral orar por você.',
   'A IA registra o pedido como privado e passa para a equipe.'),
  ('Batismo', 'Como faço para me batizar?',
   '(preencher: se há curso ou encontro de preparação, quando é o próximo batismo e com quem falar)',
   '[CONFIRMAR] processo de batismo.'),
  ('Membro', 'Como faço para ser membro da igreja?',
   '(preencher: passos para se tornar membro)',
   '[CONFIRMAR] processo de membresia.'),
  ('Contribuição', 'Como posso contribuir com dízimo ou oferta? Tem PIX?',
   '(preencher: chave PIX oficial da igreja em nome da Comunidade Evangélica Viver Church e outras formas de contribuir)',
   '[CONFIRMAR] chave PIX oficial. Nunca usar chave que não seja da igreja.'),
  ('Online', 'Os cultos são transmitidos pela internet?',
   '(preencher: onde assistir — Instagram, YouTube — ou dizer que não há transmissão)',
   '[CONFIRMAR] transmissão e redes sociais.'),
  ('Estacionamento', 'Tem estacionamento?',
   '(preencher: se há estacionamento ou onde parar perto da igreja)',
   '[CONFIRMAR] estacionamento.'),
  ('Casamento', 'A igreja realiza casamentos? Como funciona?',
   '(preencher: se realiza, pré-requisitos e com quem falar)',
   '[CONFIRMAR] casamentos.'),
  ('Kids', 'Como faço a apresentação do meu filho?',
   '(preencher: como funciona a apresentação de crianças e com quem falar)',
   '[CONFIRMAR] apresentação de crianças.')
  ) as x(tema, pergunta, resposta, nota)
 where not exists (select 1 from app.atend_knowledge_suggestions g
                    where g.church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426' and g.source = 'inicial' and g.question = x.pergunta);

  $base$;
begin
  if to_regprocedure('private.atend_ai_handoff(uuid,text)') is null then raise exception 'TESTE ATEND_IA_2: falta a ATEND_IA_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_settings' and column_name = 'ai_name') then raise exception 'ATEND_IA_2 já está aplicado'; end if;
  -- funções antes (para conferir o reverter no fim)
  v_a1 := md5(replace(pg_get_functiondef('app.atend_settings_get(uuid)'::regprocedure), chr(13), '')); v_a2 := md5(replace(pg_get_functiondef('app.atend_settings_save(uuid,jsonb)'::regprocedure), chr(13), ''));
  v_a3 := md5(replace(pg_get_functiondef('app.edge_atend_ai_context(uuid)'::regprocedure), chr(13), ''));
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  for v_r in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'true' then v_master := v_r; end if;
    if v_sem is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'false' then v_sem := v_r; end if;
  end loop;
  if v_master is null then raise exception 'TESTE ATEND_IA_2: ninguém com atend.manage'; end if;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE ATEND_IA_2: igreja de teste sem canal'; end if;
  insert into app.atend_settings (church_id) values (v_ch) on conflict do nothing;

  execute $corpo$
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

  $corpo$;

  -- dados de teste
  select ua.id into v_ua from app.user_accounts ua where ua.auth_user_id::text = v_master;
  update app.atend_settings set monthly_ai_budget_usd = 50 where church_id = v_ch;   -- franquia > 0 para o aprendizado poder rodar
  insert into app.atend_contacts (church_id, phone_digits, wa_name) values (v_ch, v_fone, 'Teste IA_2') returning id into v_ct;
  insert into app.atend_conversations (church_id, channel_id, contact_id, status, last_message_at)
  values (v_ch, v_k, v_ct, 'human', now() - interval '40 minutes') returning id into v_cv;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, created_at)
  values (v_ch, v_k, v_cv, 'in', 'contact', 'text', 'Tem estacionamento?', 'delivered', now() - interval '45 minutes');

  -- T1: perfil da atendente gravado e lido
  v_j := pg_temp.g_como(v_master, format('select app.atend_settings_save(%L, %L::jsonb)::text', v_ch,
           '{"nomeIa":"  Ana  ","saudacao":"Oi! Aqui é a Ana, da Viver Church.","seApresentaComoIa":true,"emojis":false,"tamanho":"media","horarioEquipe":"seg a sex, 9h às 18h","regrasExtras":"Chame o pastor de Pr. Rafael.","aprender":true}'))::jsonb;
  if v_j ->> 'nomeIa' <> 'Ana' or (v_j ->> 'seApresentaComoIa')::boolean is not true or (v_j ->> 'emojis')::boolean is not false
     or v_j ->> 'tamanho' <> 'media' or v_j ->> 'horarioEquipe' is null or v_j ->> 'regrasExtras' is null or not (v_j ? 'sugestoesPendentes') then
    raise exception 'T1: %', v_j;
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_settings_save(%L, %L::jsonb)::text', v_ch, '{"tamanho":"longa"}'));
  if v_r not like 'X:%INVALID_VALUE%' then raise exception 'T1 tamanho: %', v_r; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_settings_save(%L, %L::jsonb)::text', v_ch, '{"horarioEquipe":"  "}'))::jsonb;
  if v_j ->> 'horarioEquipe' is not null or v_j ->> 'nomeIa' <> 'Ana' then raise exception 'T1 limpar: %', v_j; end if;
  v_res := v_res || 'T1 ';

  -- T2: sem atend.manage não lê nem grava
  if v_sem is not null then
    v_r := pg_temp.g_como(v_sem, format('select app.atend_settings_save(%L, %L::jsonb)::text', v_ch, '{"nomeIa":"X"}'));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2: %', v_r; end if;
    v_r := pg_temp.g_como(v_sem, format('select app.atend_suggestions_list(%L)::text', v_ch));
    if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'T2 lista: %', v_r; end if;
  end if;
  v_res := v_res || 'T2 ';

  -- T3: contexto da IA com o perfil, primeira resposta e sem eventos internos dos ministérios
  v_j := app.edge_atend_ai_context(v_cv);
  if v_j -> 'perfil' ->> 'nome' <> 'Ana' or (v_j -> 'perfil' ->> 'emojis')::boolean is not false or (v_j ->> 'primeiraResposta')::boolean is not true then
    raise exception 'T3: %', v_j -> 'perfil';
  end if;
  if exists (select 1 from jsonb_array_elements(v_j -> 'eventos') e
               join app.church_events ce on ce.church_id = v_ch and ce.name = e ->> 'nome' and ce.starts_at = (e ->> 'inicio')::timestamptz
              where ce.parent_event_id is not null or ce.visibility = 'leadership') then
    raise exception 'T3: evento interno no contexto';
  end if;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, author_user_account_id, msg_type, body, delivery_status, created_at)
  values (v_ch, v_k, v_cv, 'out', 'human', v_ua, 'text', 'Temos sim, na rua lateral da igreja.', 'sent', now() - interval '40 minutes');
  if (app.edge_atend_ai_context(v_cv) ->> 'primeiraResposta')::boolean then raise exception 'T3: primeiraResposta depois da equipe'; end if;
  v_res := v_res || 'T3 ';

  -- T4: aprendizado pega a conversa em que a equipe respondeu, uma vez só; conversa sensível fica de fora
  insert into app.atend_contacts (church_id, phone_digits, wa_name) values (v_ch, '5597' || right(v_fone, 9), 'Teste IA_2 b') returning id into v_ct;
  insert into app.atend_conversations (church_id, channel_id, contact_id, status, sensitivity, topic, last_message_at)
  values (v_ch, v_k, v_ct, 'human', 'sensitive', 'counseling', now() - interval '40 minutes') returning id into v_cv2;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, author_user_account_id, msg_type, body, delivery_status, created_at)
  values (v_ch, v_k, v_cv2, 'out', 'human', v_ua, 'text', 'resposta sensível', 'sent', now() - interval '40 minutes');
  v_j := app.edge_atend_learn_claim(5);
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'conversaId' = v_cv::text) then raise exception 'T4: não pegou %', v_j; end if;
  if exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'conversaId' = v_cv2::text) then raise exception 'T4: pegou a sensível'; end if;
  v_j := app.edge_atend_learn_claim(5);
  if exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'conversaId' = v_cv::text) then raise exception 'T4: pegou de novo'; end if;
  v_res := v_res || 'T4 ';

  -- T5: grava as sugestões, sem repetir o que já está na base ou esperando revisão
  insert into app.atend_knowledge (church_id, topic, question, answer) values (v_ch, 'Teste', 'Pergunta já na base IA2?', 'sim');
  v_n := app.edge_atend_learn_save(v_cv, '[{"pergunta":"Tem estacionamento IA2?","resposta":"Temos sim, na rua lateral.","tema":"Estacionamento"},
                                           {"pergunta":"tem ESTACIONAMENTO ia2?","resposta":"repetida"},
                                           {"pergunta":"Pergunta já na base IA2?","resposta":"repetida da base"},
                                           {"pergunta":"x","resposta":"curta demais"}]'::jsonb);
  if v_n <> 1 then raise exception 'T5: gravou %', v_n; end if;
  if app.edge_atend_learn_save(v_cv2, '[{"pergunta":"Sensível IA2?","resposta":"não"}]'::jsonb) <> 0 then raise exception 'T5: gravou da sensível'; end if;
  v_res := v_res || 'T5 ';

  -- T6: revisão: aceitar (com edição) vira informação ativa; descartar guarda o motivo; não decide duas vezes
  select id into v_sg from app.atend_knowledge_suggestions where church_id = v_ch and question = 'Tem estacionamento IA2?';
  v_j := pg_temp.g_como(v_master, format('select app.atend_suggestions_list(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_sg::text) then raise exception 'T6 lista: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_suggestion_decide(%L, %L, %L::jsonb)::text', v_ch, v_sg,
           '{"aceitar":true,"resposta":"Temos sim, na rua lateral da igreja."}'))::jsonb;
  if (v_j ->> 'aceita')::boolean is not true then raise exception 'T6 aceitar: %', v_j; end if;
  if not exists (select 1 from app.atend_knowledge where id = (v_j ->> 'id')::uuid and is_active and answer = 'Temos sim, na rua lateral da igreja.' and topic = 'Estacionamento') then
    raise exception 'T6: informação não criada';
  end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_suggestion_decide(%L, %L, %L::jsonb)::text', v_ch, v_sg, '{"aceitar":false}'));
  if v_r not like 'X:%ALREADY_DECIDED%' then raise exception 'T6 duas vezes: %', v_r; end if;
  insert into app.atend_knowledge_suggestions (church_id, source, question, answer) values (v_ch, 'inicial', 'Incompleta IA2?', '(preencher: algo)') returning id into v_sg;
  v_r := pg_temp.g_como(v_master, format('select app.atend_suggestion_decide(%L, %L, %L::jsonb)::text', v_ch, v_sg, '{"aceitar":true}'));
  if v_r not like 'X:%ANSWER_INCOMPLETE%' then raise exception 'T6 incompleta: %', v_r; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_suggestion_decide(%L, %L, %L::jsonb)::text', v_ch, v_sg, '{"aceitar":false,"motivo":"não se aplica"}'))::jsonb;
  if not exists (select 1 from app.atend_knowledge_suggestions where id = v_sg and status = 'rejected' and decision_reason = 'não se aplica' and decided_at is not null) then
    raise exception 'T6 descartar';
  end if;
  v_res := v_res || 'T6 ';

  -- T7: base inicial da Matão entra como sugestão, sem duplicar se rodar de novo
  select count(*) into v_n from app.atend_knowledge_suggestions where church_id = v_ch and source = 'inicial';
  execute v_base;
  select count(*) - v_n into v_n from app.atend_knowledge_suggestions where church_id = v_ch and source = 'inicial';
  if v_n <> 19 then raise exception 'T7: entraram %', v_n; end if;
  execute v_base;
  if (select count(*) from app.atend_knowledge_suggestions where church_id = v_ch and source = 'inicial' and status = 'pending' and question not like '%IA2?') <> 19 then
    raise exception 'T7: duplicou';
  end if;
  if exists (select 1 from app.atend_knowledge k where k.church_id = v_ch and k.question = 'Quais são os horários dos cultos?') then raise exception 'T7: entrou ativa'; end if;
  v_res := v_res || 'T7 ';

  -- T8: privilégios
  if has_function_privilege('authenticated', 'app.edge_atend_learn_claim(integer)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_atend_learn_save(uuid,jsonb)', 'execute')
     or has_function_privilege('anon', 'app.atend_suggestion_decide(uuid,uuid,jsonb)', 'execute')
     or has_table_privilege('authenticated', 'app.atend_knowledge_suggestions', 'select')
     or not has_function_privilege('service_role', 'app.edge_atend_learn_claim(integer)', 'execute')
     or not has_function_privilege('authenticated', 'app.atend_suggestions_list(uuid)', 'execute') then
    raise exception 'T8: privilégios';
  end if;
  v_res := v_res || 'T8 ';

  -- T9: o reverter volta as três funções exatamente como estavam
  execute $rev$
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

  $rev$;
  if md5(replace(pg_get_functiondef('app.atend_settings_get(uuid)'::regprocedure), chr(13), '')) <> v_a1 then raise exception 'T9: settings_get diferente'; end if;
  if md5(replace(pg_get_functiondef('app.atend_settings_save(uuid,jsonb)'::regprocedure), chr(13), '')) <> v_a2 then raise exception 'T9: settings_save diferente'; end if;
  if md5(replace(pg_get_functiondef('app.edge_atend_ai_context(uuid)'::regprocedure), chr(13), '')) <> v_a3 then raise exception 'T9: ai_context diferente'; end if;
  v_res := v_res || 'T9 ';

  raise exception 'TESTE ATEND_IA_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
