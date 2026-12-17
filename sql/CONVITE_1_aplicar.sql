-- CONVITE_1_aplicar: convidados no culto/evento da Agenda + respostas aceito / recusado / provisório (CONFIRMA_1).
-- Rodar SÓ depois do CONVITE_1_teste_rollback passar e com aprovação do Diogo. Pré-requisito: CONFIRMA_1 aplicado.
begin;
do $c$ begin
  if to_regclass('app.event_rsvps') is null then raise exception 'CONVITE_1: falta o CONFIRMA_1'; end if;
  if to_regclass('app.event_invitees') is not null then raise exception 'CONVITE_1 ja esta aplicado'; end if;
end $c$;
-- ===== CONVITE_1 (corpo) =====
-- Convidados do culto/evento da Agenda. A pessoa vem da base única (app.people + church_people ativo da igreja).
-- A resposta continua no CONFIRMA_1 (app.event_rsvps: yes = aceito, no = recusado, maybe = provisório), só quando o evento
-- pede confirmação ("caso selecionado"). Retirar convidado = status removed com motivo (nada é apagado); toda mudança vai à auditoria.
-- Quem gerencia: quem já administra cultos e eventos (worship.create, mesma regra do CONFIRMA_1). Quem é convidado vê os próprios convites.

create table app.event_invitees (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  source_type text not null check (source_type in ('church_event','worship_service')),
  source_id uuid not null,
  person_id uuid not null references app.people(id),
  status text not null default 'active' check (status in ('active','removed')),
  removed_at timestamptz,
  removed_reason text,
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint event_invitees_unique unique (source_type, source_id, person_id),
  constraint event_invitees_removed_chk check ((status = 'removed') = (removed_at is not null and removed_reason is not null))
);
create index event_invitees_source_idx on app.event_invitees (source_type, source_id) where status = 'active';
create index event_invitees_person_idx on app.event_invitees (church_id, person_id) where status = 'active';
alter table app.event_invitees enable row level security;
revoke all on app.event_invitees from public, anon, authenticated;

-- fim do culto/evento (para "convites que ainda valem"): término gravado; sem término, o fim do dia do início
create function private.convite_fim(p_type text, p_id uuid) returns timestamptz
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select case p_type
    when 'church_event' then (select coalesce(e.ends_at,
             (((e.starts_at at time zone coalesce(nullif(c.timezone, ''), 'America/Sao_Paulo'))::date + time '23:59') at time zone coalesce(nullif(c.timezone, ''), 'America/Sao_Paulo')))
           from app.church_events e join app.churches c on c.id = e.church_id where e.id = p_id)
    when 'worship_service' then (select (w.service_date + coalesce(w.ends_at, time '23:59'))::timestamptz from app.worship_services w where w.id = p_id)
  end
$f$;

-- equipe: incluir e retirar convidados. p = { origem, id, adicionar: [pessoaId], remover: [pessoaId], motivo }
create function app.event_invitees_save(p_church_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); v_t text := p ->> 'origem'; v_i uuid; v_mot text := nullif(btrim(p ->> 'motivo'), '');
    v_add uuid[]; v_rem uuid[]; v_x uuid; v_n_add integer := 0; v_n_rem integer := 0; v_ok boolean;
  begin
    if nullif(p ->> 'id', '') is null or (p ->> 'id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      perform app.raise_domain_error('REQUIRED_FIELD', 'Culto ou evento obrigatorio'); end if;
    v_i := (p ->> 'id')::uuid;
    perform private.evmsg_source(p_church_id, v_t, v_i);
    select coalesce(array_agg(distinct x::uuid), '{}') into v_add from jsonb_array_elements_text(case when jsonb_typeof(p -> 'adicionar') = 'array' then p -> 'adicionar' else '[]'::jsonb end) x
     where x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
    select coalesce(array_agg(distinct x::uuid), '{}') into v_rem from jsonb_array_elements_text(case when jsonb_typeof(p -> 'remover') = 'array' then p -> 'remover' else '[]'::jsonb end) x
     where x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
    if cardinality(v_add) + cardinality(v_rem) > 500 then perform app.raise_domain_error('INVITE_TOO_MANY', 'No maximo 500 pessoas por vez'); end if;
    if exists (select 1 from unnest(v_add) a where a = any (v_rem)) then perform app.raise_domain_error('INVITE_INVALID', 'A mesma pessoa nao pode entrar e sair ao mesmo tempo'); end if;
    if cardinality(v_rem) > 0 and v_mot is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo para retirar o convidado'); end if;
    foreach v_x in array v_add loop
      if not exists (select 1 from app.church_people cp where cp.person_id = v_x and cp.church_id = p_church_id and cp.ended_at is null) then
        perform app.raise_domain_error('PEOPLE_INVALID', 'Pessoa fora desta igreja'); end if;
      insert into app.event_invitees as i (church_id, source_type, source_id, person_id, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_t, v_i, v_x, v_me, v_me)
      on conflict on constraint event_invitees_unique do update set status = 'active', removed_at = null, removed_reason = null,
             updated_by_user_account_id = v_me, updated_at = now()
       where i.status = 'removed'
      returning true into v_ok;
      if v_ok then v_n_add := v_n_add + 1; end if; v_ok := null;
    end loop;
    foreach v_x in array v_rem loop
      update app.event_invitees set status = 'removed', removed_at = now(), removed_reason = v_mot, updated_by_user_account_id = v_me, updated_at = now()
       where source_type = v_t and source_id = v_i and person_id = v_x and church_id = p_church_id and status = 'active';
      if found then v_n_rem := v_n_rem + 1; end if;
    end loop;
    if v_n_add + v_n_rem > 0 then
      perform private.v39_audit_log(p_church_id, 'data_change', 'event_invitees_changed', 'app', 'event_invitees', v_i::text, null, 'standard', 'success', v_mot,
                                    jsonb_build_object('origem', v_t, 'adicionados', to_jsonb(v_add), 'retirados', to_jsonb(v_rem)));
    end if;
    return jsonb_build_object('ok', true, 'adicionados', v_n_add, 'retirados', v_n_rem,
      'convidados', (select count(*) from app.event_invitees where source_type = v_t and source_id = v_i and status = 'active'));
  end $f$;

-- equipe: quadro de confirmações. Mantém as chaves do CONFIRMA_1 (ativo, canais, respostas, semResposta) e acrescenta
-- convidados (com a resposta de cada um) e o selo convidado em respostas/semResposta. semResposta = convidados sem resposta
-- + quem recebeu a mensagem do evento e não respondeu (como antes).
create or replace function app.event_rsvp_list(p_church_id uuid, p_origem text, p_id uuid) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); c app.event_rsvp_configs; v_b uuid;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    select * into c from app.event_rsvp_configs where source_type = p_origem and source_id = p_id and church_id = p_church_id;
    select m.broadcast_id into v_b from app.church_event_messages m where m.source_type = p_origem and m.source_id = p_id and m.church_id = p_church_id;
    return jsonb_build_object('ativo', coalesce(c.enabled, false), 'canais', coalesce(to_jsonb(c.channels), '[]'::jsonb),
      'respostas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', r.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at,
                         'convidado', exists (select 1 from app.event_invitees i where i.source_type = p_origem and i.source_id = p_id and i.person_id = r.person_id and i.status = 'active')) order by p.full_name)
                       from app.event_rsvps r join app.people p on p.id = r.person_id where r.source_type = p_origem and r.source_id = p_id), '[]'::jsonb),
      'semResposta', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name), 'convidado', x.conv) order by p.full_name)
                       from (select person_id, bool_or(conv) conv from (
                               select distinct br.person_id, false conv from app.atend_broadcast_recipients br where br.broadcast_id = v_b and br.result = 'enfileirada'
                               union all
                               select i.person_id, true from app.event_invitees i where i.source_type = p_origem and i.source_id = p_id and i.status = 'active') u
                             where person_id is not null group by person_id) x
                       join app.people p on p.id = x.person_id
                      where not exists (select 1 from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = x.person_id)), '[]'::jsonb),
      'convidados', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', i.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at, 'desde', i.created_at) order by p.full_name)
                       from app.event_invitees i join app.people p on p.id = i.person_id
                       left join app.event_rsvps r on r.source_type = i.source_type and r.source_id = i.source_id and r.person_id = i.person_id
                      where i.source_type = p_origem and i.source_id = p_id and i.status = 'active'), '[]'::jsonb));
  end $f$;

-- a própria pessoa: convites que ainda valem (evento não cancelado e não terminado), com a resposta e se o evento pede confirmação pelo app
create function app.event_my_invites(p_church_id uuid) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare me record;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    if me.person_id is null then return '[]'::jsonb; end if;
    return coalesce((select jsonb_agg(x order by x ->> 'inicio') from (
      select jsonb_build_object('origem', i.source_type, 'id', i.source_id,
               'titulo', coalesce(e.name, w.title, w.theme, 'Evento'),
               'inicio', private.rsvp_start(i.source_type, i.source_id), 'fim', private.convite_fim(i.source_type, i.source_id),
               'local', coalesce(e.location_text, w.location_text),
               'pedeConfirmacao', coalesce(c.enabled and 'app' = any (c.channels), false),
               'resposta', r.answer, 'desde', i.created_at) x
        from app.event_invitees i
        left join app.church_events e on i.source_type = 'church_event' and e.id = i.source_id
        left join app.worship_services w on i.source_type = 'worship_service' and w.id = i.source_id
        left join app.event_rsvp_configs c on c.source_type = i.source_type and c.source_id = i.source_id and c.church_id = p_church_id
        left join app.event_rsvps r on r.source_type = i.source_type and r.source_id = i.source_id and r.person_id = i.person_id
       where i.church_id = p_church_id and i.person_id = me.person_id and i.status = 'active'
         and coalesce(e.status, w.status) is distinct from 'cancelled'
         and coalesce(private.convite_fim(i.source_type, i.source_id), now()) >= now()) s), '[]'::jsonb);
  end $f$;

revoke all on function private.convite_fim(text, uuid) from public, anon, authenticated;
revoke all on function app.event_invitees_save(uuid, jsonb), app.event_my_invites(uuid) from public, anon;
revoke all on function app.event_rsvp_list(uuid, text, uuid) from public, anon;
grant execute on function app.event_invitees_save(uuid, jsonb), app.event_my_invites(uuid), app.event_rsvp_list(uuid, text, uuid) to authenticated;
-- ===== fim do corpo =====
commit;
