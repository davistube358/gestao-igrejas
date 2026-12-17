-- CONFIRMA_1_aplicar: confirmação de presença em culto/evento (WhatsApp responde 1/2, app Vou/Não vou/Talvez, quadro da equipe).
-- Corpo idêntico ao do teste. Rode só depois do CONFIRMA_1_teste_rollback passar.
begin;
do $a$
begin
  if to_regprocedure('app.atend_queue_cancel_all(uuid,text)') is null then raise exception 'CONFIRMA_1: falta a ATEND_FILA_1'; end if;
  if to_regclass('app.event_rsvps') is not null then raise exception 'CONFIRMA_1 já está aplicado'; end if;
end $a$;
-- ===== CONFIRMA_1 (corpo) =====
-- Confirmação de presença em culto/evento: quem cria marca "Pede confirmação" e os canais (WhatsApp e/ou app).
-- WhatsApp: a mensagem do evento ganha "responda 1 = VOU, 2 = NÃO VOU"; a resposta chega pelo webhook e é gravada.
-- App: a pessoa responde Vou / Não vou / Talvez na tela do evento. A equipe vê o quadro e pode registrar à mão.
-- Nada é apagado: mudar a resposta grava histórico.

create table app.event_rsvp_configs (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  source_type text not null check (source_type in ('church_event','worship_service')),
  source_id uuid not null,
  enabled boolean not null default true,
  channels text[] not null default array['whatsapp','app'],
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (source_type, source_id),
  check (cardinality(channels) between 1 and 2 and channels <@ array['whatsapp','app'])
);
create table app.event_rsvps (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  source_type text not null check (source_type in ('church_event','worship_service')),
  source_id uuid not null,
  person_id uuid not null references app.people(id),
  answer text not null check (answer in ('yes','no','maybe')),
  channel text not null check (channel in ('whatsapp','app','team')),
  answered_at timestamptz not null default now(),
  message_id uuid references app.atend_messages(id),
  recorded_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (source_type, source_id, person_id)
);
create index event_rsvps_church_idx on app.event_rsvps (church_id, source_type, source_id);
create table app.event_rsvp_history (
  id bigint generated always as identity primary key,
  rsvp_id uuid not null references app.event_rsvps(id),
  church_id uuid not null references app.churches(id),
  answer text not null,
  channel text not null,
  answered_at timestamptz not null,
  message_id uuid references app.atend_messages(id),
  recorded_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now()
);
create index event_rsvp_history_rsvp_idx on app.event_rsvp_history (rsvp_id, created_at);
alter table app.event_rsvp_configs enable row level security;
alter table app.event_rsvps enable row level security;
alter table app.event_rsvp_history enable row level security;
revoke all on app.event_rsvp_configs, app.event_rsvps, app.event_rsvp_history from public, anon, authenticated;

-- início do culto/evento (culto: data + hora no fuso do banco, America/Sao_Paulo)
create function private.rsvp_start(p_type text, p_id uuid) returns timestamptz
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select case p_type
    when 'church_event' then (select e.starts_at from app.church_events e where e.id = p_id)
    when 'worship_service' then (select (w.service_date + coalesce(w.starts_at, time '23:59'))::timestamptz from app.worship_services w where w.id = p_id)
  end
$f$;

-- configuração ativa (null quando não pede confirmação)
create function private.rsvp_config(p_type text, p_id uuid) returns app.event_rsvp_configs
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$ select c from app.event_rsvp_configs c where c.source_type = p_type and c.source_id = p_id and c.enabled $f$;

-- grava a resposta (nova ou mudada) e o histórico; mesma resposta de novo não muda nada
create function private.rsvp_record(p_church_id uuid, p_type text, p_id uuid, p_person uuid, p_answer text, p_channel text, p_msg uuid, p_by uuid)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare r app.event_rsvps; v_mudou boolean := true;
  begin
    if p_answer not in ('yes','no','maybe') then perform app.raise_domain_error('RSVP_INVALID', 'Resposta invalida'); end if;
    select * into r from app.event_rsvps where source_type = p_type and source_id = p_id and person_id = p_person for update;
    if found then
      if r.answer = p_answer then v_mudou := false;
      else
        update app.event_rsvps set answer = p_answer, channel = p_channel, answered_at = now(), message_id = p_msg,
               recorded_by_user_account_id = p_by, updated_at = now() where id = r.id returning * into r;
      end if;
    else
      insert into app.event_rsvps (church_id, source_type, source_id, person_id, answer, channel, message_id, recorded_by_user_account_id)
      values (p_church_id, p_type, p_id, p_person, p_answer, p_channel, p_msg, p_by) returning * into r;
    end if;
    if v_mudou then
      insert into app.event_rsvp_history (rsvp_id, church_id, answer, channel, answered_at, message_id, recorded_by_user_account_id)
      values (r.id, r.church_id, r.answer, r.channel, r.answered_at, r.message_id, r.recorded_by_user_account_id);
    end if;
    return jsonb_build_object('resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at, 'mudou', v_mudou);
  end $f$;

-- texto e marca que entram na mensagem do WhatsApp quando o evento pede confirmação por WhatsApp
create function private.rsvp_texto(p_b app.atend_broadcasts) returns text
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select case when p_b.source_type is not null and (private.rsvp_config(p_b.source_type, p_b.source_id)).id is not null
               and 'whatsapp' = any ((private.rsvp_config(p_b.source_type, p_b.source_id)).channels)
               and coalesce(private.rsvp_start(p_b.source_type, p_b.source_id), now() + interval '1 day') > now()
    then E'\n\nConfirme sua presença: responda *1* para VOU ou *2* para NÃO VOU.' else '' end
$f$;
create function private.rsvp_meta(p_b app.atend_broadcasts) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select case when private.rsvp_texto(p_b) <> '' then jsonb_build_object('rsvp', jsonb_build_object('t', p_b.source_type, 'i', p_b.source_id)) else '{}'::jsonb end
$f$;

-- resposta "1"/"2" (ou sim/vou/não) a uma mensagem que pediu confirmação nos últimos 21 dias, a este contato (qualquer conversa dele)
create function private.rsvp_from_inbound(p_church_id uuid, p_channel_id uuid, p_conv uuid, p_contact uuid, p_contact_person uuid, p_msg uuid, p_body text)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v text := lower(btrim(regexp_replace(coalesce(p_body, ''), '[[:space:].!,✅👍🙏😊]+$', ''))); v_ans text;
    o app.atend_messages; v_t text; v_i uuid; v_person uuid; c app.event_rsvp_configs; v_tit text; v_r jsonb;
  begin
    v := regexp_replace(v, '^[*_ ]+|[*_ ]+$', '', 'g');
    if v ~ '^(1|sim|vou|eu vou|vou sim|confirmo|confirmado|confirmada|presente)$' then v_ans := 'yes';
    elsif v ~ '^(2|nao|não|nao vou|não vou|não poderei|nao poderei|não posso|nao posso)$' then v_ans := 'no';
    else return null; end if;
    select * into o from app.atend_messages m where m.conversation_id in (select v.id from app.atend_conversations v where v.contact_id = p_contact) and m.direction = 'out' and m.metadata ? 'rsvp'
       and m.delivery_status in ('sent','delivered','read') and m.created_at > now() - interval '21 days'
     order by m.created_at desc limit 1;
    if not found then return null; end if;
    v_t := o.metadata -> 'rsvp' ->> 't'; v_i := (o.metadata -> 'rsvp' ->> 'i')::uuid;
    c := private.rsvp_config(v_t, v_i);
    if c.id is null or c.church_id <> p_church_id or not ('whatsapp' = any (c.channels)) then return null; end if;
    if coalesce(private.rsvp_start(v_t, v_i), now()) <= now() then return null; end if;
    select s.person_id into v_person from app.atend_auto_sends s where s.message_id = o.id limit 1;
    v_person := coalesce(v_person, p_contact_person);
    if v_person is null then return null; end if;
    v_r := private.rsvp_record(p_church_id, v_t, v_i, v_person, v_ans, 'whatsapp', p_msg, null);
    update app.atend_messages set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('rsvpResposta', v_ans) where id = p_msg;
    v_tit := private.evmsg_source(p_church_id, v_t, v_i);
    insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
    values (p_church_id, p_channel_id, p_conv, 'out', 'system', 'text',
            case when v_ans = 'yes' then 'Presença confirmada em *' || v_tit || '*. Obrigado! 🙏'
                 else 'Tudo bem, registramos que você não vai em *' || v_tit || '*. Se mudar de ideia, responda *1*.' end,
            'pending', now(), jsonb_build_object('rsvpAviso', true));
    return v_r || jsonb_build_object('origem', v_t, 'id', v_i, 'pessoaId', v_person);
  end $f$;

-- ===== RPCs =====
-- equipe: liga/desliga e escolhe os canais
create function app.event_rsvp_config_save(p_church_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); v_t text := p ->> 'origem'; v_i uuid := nullif(p ->> 'id', '')::uuid;
    v_on boolean := coalesce((p ->> 'ativo')::boolean, false); v_ch text[]; c app.event_rsvp_configs;
  begin
    if v_i is null then perform app.raise_domain_error('REQUIRED_FIELD', 'Culto ou evento obrigatorio'); end if;
    perform private.evmsg_source(p_church_id, v_t, v_i);
    select array(select distinct x from jsonb_array_elements_text(coalesce(p -> 'canais', '[]'::jsonb)) x where x in ('whatsapp','app') order by 1) into v_ch;
    select * into c from app.event_rsvp_configs where source_type = v_t and source_id = v_i for update;
    if c.id is not null and c.church_id <> p_church_id then perform app.raise_domain_error('NOT_FOUND', 'Culto ou evento nao encontrado'); end if;
    if v_on and cardinality(v_ch) = 0 then perform app.raise_domain_error('RSVP_CHANNEL_REQUIRED', 'Escolha pelo menos um canal para a confirmacao'); end if;
    if c.id is null then
      if not v_on then return jsonb_build_object('ok', true, 'ativo', false); end if;
      insert into app.event_rsvp_configs (church_id, source_type, source_id, enabled, channels, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_t, v_i, true, v_ch, v_me, v_me) returning * into c;
    else
      update app.event_rsvp_configs set enabled = v_on, channels = case when v_on then v_ch else channels end,
             updated_by_user_account_id = v_me, updated_at = now() where id = c.id returning * into c;
    end if;
    return jsonb_build_object('ok', true, 'ativo', c.enabled, 'canais', to_jsonb(c.channels));
  end $f$;

-- todos com acesso à igreja: quais cultos/eventos pedem confirmação, a minha resposta e (equipe) os totais
create function app.event_rsvp_configs_list(p_church_id uuid) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare me record; v_eq boolean;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    v_eq := private.v39_pode(p_church_id, 'worship.create');
    return coalesce((select jsonb_agg(jsonb_build_object('origem', c.source_type, 'id', c.source_id, 'canais', to_jsonb(c.channels),
              'inicio', private.rsvp_start(c.source_type, c.source_id),
              'minha', (select r.answer from app.event_rsvps r where r.source_type = c.source_type and r.source_id = c.source_id and r.person_id = me.person_id))
              || case when v_eq then (select jsonb_build_object('sim', count(*) filter (where r.answer = 'yes'), 'nao', count(*) filter (where r.answer = 'no'),
                                                                 'talvez', count(*) filter (where r.answer = 'maybe'))
                                       from app.event_rsvps r where r.source_type = c.source_type and r.source_id = c.source_id) else '{}'::jsonb end)
       from app.event_rsvp_configs c where c.church_id = p_church_id and c.enabled
        and coalesce(private.rsvp_start(c.source_type, c.source_id), now()) > now() - interval '60 days'), '[]'::jsonb);
  end $f$;

-- a própria pessoa responde pelo app
create function app.event_rsvp_answer(p_church_id uuid, p_origem text, p_id uuid, p_resposta text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare me record; c app.event_rsvp_configs;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    if me.person_id is null then perform app.raise_domain_error('RSVP_NO_PERSON', 'Seu usuario nao esta ligado a um cadastro de pessoa'); end if;
    c := private.rsvp_config(p_origem, p_id);
    if c.id is null or c.church_id <> p_church_id or not ('app' = any (c.channels)) then
      perform app.raise_domain_error('RSVP_CLOSED', 'Este evento nao pede confirmacao pelo app'); end if;
    if coalesce(private.rsvp_start(p_origem, p_id), now()) <= now() then perform app.raise_domain_error('RSVP_CLOSED', 'O evento ja comecou'); end if;
    return private.rsvp_record(p_church_id, p_origem, p_id, me.person_id, p_resposta, 'app', null, me.account_id);
  end $f$;

-- equipe: quadro de confirmações (quem vai, quem não vai, talvez e quem recebeu a mensagem e não respondeu)
create function app.event_rsvp_list(p_church_id uuid, p_origem text, p_id uuid) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); c app.event_rsvp_configs; v_b uuid;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    select * into c from app.event_rsvp_configs where source_type = p_origem and source_id = p_id and church_id = p_church_id;
    select m.broadcast_id into v_b from app.church_event_messages m where m.source_type = p_origem and m.source_id = p_id and m.church_id = p_church_id;
    return jsonb_build_object('ativo', coalesce(c.enabled, false), 'canais', coalesce(to_jsonb(c.channels), '[]'::jsonb),
      'respostas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', r.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at) order by p.full_name)
                       from app.event_rsvps r join app.people p on p.id = r.person_id where r.source_type = p_origem and r.source_id = p_id), '[]'::jsonb),
      'semResposta', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name)) order by p.full_name)
                       from (select distinct br.person_id from app.atend_broadcast_recipients br where br.broadcast_id = v_b and br.result = 'enfileirada') x
                       join app.people p on p.id = x.person_id
                      where not exists (select 1 from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = x.person_id)), '[]'::jsonb));
  end $f$;

-- equipe registra a resposta de alguém (telefone, pessoalmente)
create function app.event_rsvp_set(p_church_id uuid, p_origem text, p_id uuid, p_person_id uuid, p_resposta text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id);
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    if not exists (select 1 from app.church_people cp where cp.person_id = p_person_id and cp.church_id = p_church_id and cp.ended_at is null) then
      perform app.raise_domain_error('PEOPLE_INVALID', 'Pessoa fora desta igreja'); end if;
    return private.rsvp_record(p_church_id, p_origem, p_id, p_person_id, p_resposta, 'team', null, v_me);
  end $f$;

revoke all on function private.rsvp_start(text, uuid), private.rsvp_config(text, uuid),
  private.rsvp_record(uuid, text, uuid, uuid, text, text, uuid, uuid), private.rsvp_texto(app.atend_broadcasts), private.rsvp_meta(app.atend_broadcasts),
  private.rsvp_from_inbound(uuid, uuid, uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function app.event_rsvp_config_save(uuid, jsonb), app.event_rsvp_configs_list(uuid), app.event_rsvp_answer(uuid, text, uuid, text),
  app.event_rsvp_list(uuid, text, uuid), app.event_rsvp_set(uuid, text, uuid, uuid, text) from public, anon;
grant execute on function app.event_rsvp_config_save(uuid, jsonb), app.event_rsvp_configs_list(uuid), app.event_rsvp_answer(uuid, text, uuid, text),
  app.event_rsvp_list(uuid, text, uuid), app.event_rsvp_set(uuid, text, uuid, uuid, text) to authenticated;

-- ===== funções que já existem: trocas pontuais =====
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'CONFIRMA_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

-- a mensagem do evento pede a confirmação e leva a marca para reconhecer a resposta
select pg_temp.troca('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure, array[
  'v_body := replace(p_b.body, ''{nome}'', coalesce(v_name, ''''));', 'v_body := replace(p_b.body, ''{nome}'', coalesce(v_name, '''')) || private.rsvp_texto(p_b);   -- CONFIRMA_1', '1',
  'jsonb_build_object(''comunicado'', p_b.id))', 'jsonb_build_object(''comunicado'', p_b.id) || private.rsvp_meta(p_b))', '1']);

-- a resposta 1/2 vira confirmação (e a IA não responde por cima)
select pg_temp.troca('app.edge_atend_inbound(uuid,text,text,text,text,text,text)'::regprocedure, array[
  'v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb;', 'v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb; v_rsvp jsonb;', '1',
  'v_sit := private.atend_ai_situation(k.church_id);', 'v_rsvp := private.rsvp_from_inbound(k.church_id, k.id, cv.id, ct.id, ct.person_id, v_msg, p_body);   -- CONFIRMA_1
    v_sit := private.atend_ai_situation(k.church_id);', '1',
  'and coalesce(s.ai_enabled, false) and k.ai_enabled and coalesce((v_sit ->> ''pct'')::numeric, 100) < 100;', 'and coalesce(s.ai_enabled, false) and k.ai_enabled and coalesce((v_sit ->> ''pct'')::numeric, 100) < 100;
    if v_rsvp is not null then v_ai := false; end if;', '1',
  '''ultimaEntrada'', cv.last_inbound_at);', '''ultimaEntrada'', cv.last_inbound_at, ''confirmacao'', v_rsvp);', '1']);

commit;

select to_regclass('app.event_rsvps') is not null as tabela_ok,
       to_regprocedure('app.event_rsvp_answer(uuid,text,uuid,text)') is not null as app_ok,
       position('rsvp_texto' in pg_get_functiondef('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure)) > 0 as mensagem_ok,
       position('rsvp_from_inbound' in pg_get_functiondef('app.edge_atend_inbound(uuid,text,text,text,text,text,text)'::regprocedure)) > 0 as resposta_ok;
