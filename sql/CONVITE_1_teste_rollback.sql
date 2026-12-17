-- CONVITE_1_teste_rollback: convidados do culto/evento + aceite/recusa/provisório. Testa numa transação e desfaz tudo.
--   T1 estrutura e permissões; T2 equipe inclui convidados (repetir não duplica); T3 sem permissão é barrado;
--   T4 pessoa de outra igreja é barrada; T5 retirar exige motivo, fica registrado e pode voltar;
--   T6 quadro: convidados, sem resposta e resposta provisória; T7 meus convites (pede confirmação, resposta, aceite pelo app);
--   T8 evento cancelado sai dos meus convites; T9 o reverter volta o event_rsvp_list e tira a tabela.
-- Resultado esperado: ERROR: P0001: TESTE CONVITE_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7 T8 T9
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_conv text; v_convpes uuid; v_p2 uuid; v_fora uuid; v_ev uuid; v_r text; v_j jsonb; v_res text := ''; v_antes text; v_depois text;
begin
  if to_regclass('app.event_rsvps') is null then raise exception 'TESTE CONVITE_1: falta o CONFIRMA_1'; end if;
  if to_regclass('app.event_invitees') is not null then raise exception 'CONVITE_1 já está aplicado'; end if;
  select md5(replace(pg_get_functiondef('app.event_rsvp_list(uuid,text,uuid)'::regprocedure), chr(13), '')) into v_antes;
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
    select ua.auth_user_id::text au, ua.person_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and ua.auth_user_id is not null;
  for v_r in select au from t_us loop
    if v_master is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'true' then v_master := v_r; end if;
    if v_sem is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'worship.create')) = 'false' then v_sem := v_r; end if;
  end loop;
  if v_master is null or v_sem is null then raise exception 'TESTE CONVITE_1: faltam usuários com e sem worship.create na igreja de teste'; end if;
  select t.au, t.person_id into v_conv, v_convpes from t_us t join app.church_people cp on cp.person_id = t.person_id and cp.church_id = v_ch and cp.ended_at is null
   where t.person_id is not null and t.au <> v_master limit 1;
  if v_convpes is null then raise exception 'TESTE CONVITE_1: nenhum usuário ligado a pessoa na igreja de teste'; end if;
  select cp.person_id into v_p2 from app.church_people cp where cp.church_id = v_ch and cp.ended_at is null and cp.person_id <> v_convpes limit 1;
  select cp.person_id into v_fora from app.church_people cp where cp.church_id <> v_ch and cp.ended_at is null
     and not exists (select 1 from app.church_people c2 where c2.person_id = cp.person_id and c2.church_id = v_ch) limit 1;

  execute $corpo$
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

  $corpo$;

  -- T1 estrutura e permissões
  if to_regclass('app.event_invitees') is null then raise exception 'T1: tabela não criada'; end if;
  if has_table_privilege('authenticated', 'app.event_invitees', 'select') or has_table_privilege('anon', 'app.event_invitees', 'select') then raise exception 'T1: tabela aberta ao navegador'; end if;
  if has_function_privilege('anon', 'app.event_invitees_save(uuid,jsonb)', 'execute') or has_function_privilege('anon', 'app.event_my_invites(uuid)', 'execute') then raise exception 'T1: anon executa'; end if;
  if not has_function_privilege('authenticated', 'app.event_my_invites(uuid)', 'execute') then raise exception 'T1: authenticated sem execute'; end if;
  if has_function_privilege('authenticated', 'private.convite_fim(text,uuid)', 'execute') then raise exception 'T1: convite_fim exposta'; end if;
  v_res := v_res || 'T1 ';

  -- evento de teste daqui a 3 dias, de 2 dias (período)
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'TESTE CONVITE_1', 'Retiro', date_trunc('day', now()) + interval '3 days 19 hours', date_trunc('day', now()) + interval '5 days 12 hours', 'planned')
  returning id into v_ev;
  insert into app.event_rsvp_configs (church_id, source_type, source_id, enabled, channels) values (v_ch, 'church_event', v_ev, true, array['app']);

  -- T2 incluir
  v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'adicionar',jsonb_build_array(v_convpes, v_p2))));
  if v_r not like '%"adicionados": 2%' or v_r not like '%"convidados": 2%' then raise exception 'T2: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'adicionar',jsonb_build_array(v_convpes))));
  if v_r not like '%"adicionados": 0%' or v_r not like '%"convidados": 2%' then raise exception 'T2 repetir: %', v_r; end if;
  if not exists (select 1 from audit.events where entity_id = v_ev::text and action = 'event_invitees_changed') then raise exception 'T2: sem auditoria'; end if;
  v_res := v_res || 'T2 ';

  -- T3 sem permissão
  v_r := pg_temp.g_como(v_sem, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'adicionar',jsonb_build_array(v_p2))));
  if v_r not like 'X:PERMISSION_DENIED%' then raise exception 'T3 save: %', v_r; end if;
  v_r := pg_temp.g_como(v_sem, format('select app.event_rsvp_list(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
  if v_r not like 'X:PERMISSION_DENIED%' then raise exception 'T3 list: %', v_r; end if;
  v_res := v_res || 'T3 ';

  -- T4 pessoa de outra igreja
  if v_fora is not null then
    v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'adicionar',jsonb_build_array(v_fora))));
    if v_r not like 'X:%PEOPLE_INVALID%' and v_r not like 'X:Pessoa fora%' then raise exception 'T4: %', v_r; end if;
  end if;
  v_res := v_res || 'T4 ';

  -- T5 retirar com motivo e voltar
  v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'remover',jsonb_build_array(v_p2))));
  if v_r not like 'X:REASON_REQUIRED%' then raise exception 'T5 sem motivo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'remover',jsonb_build_array(v_p2),'motivo','não vai poder')));
  if v_r not like '%"retirados": 1%' or v_r not like '%"convidados": 1%' then raise exception 'T5 retirar: %', v_r; end if;
  if not exists (select 1 from app.event_invitees where source_id = v_ev and person_id = v_p2 and status = 'removed' and removed_reason = 'não vai poder') then raise exception 'T5: registro sumiu ou sem motivo'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.event_invitees_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('origem','church_event','id',v_ev,'adicionar',jsonb_build_array(v_p2))));
  if v_r not like '%"adicionados": 1%' or v_r not like '%"convidados": 2%' then raise exception 'T5 voltar: %', v_r; end if;
  v_res := v_res || 'T5 ';

  -- T6 quadro
  v_j := pg_temp.g_como(v_master, format('select app.event_rsvp_list(%L, %L, %L)::text', v_ch, 'church_event', v_ev))::jsonb;
  if jsonb_array_length(v_j -> 'convidados') <> 2 or jsonb_array_length(v_j -> 'semResposta') <> 2 or not (v_j ? 'respostas') or not (v_j -> 'semResposta' -> 0 ->> 'convidado')::boolean then raise exception 'T6 antes: %', v_j; end if;
  perform private.rsvp_record(v_ch, 'church_event', v_ev, v_p2, 'maybe', 'team', null, null);
  v_j := pg_temp.g_como(v_master, format('select app.event_rsvp_list(%L, %L, %L)::text', v_ch, 'church_event', v_ev))::jsonb;
  if jsonb_array_length(v_j -> 'semResposta') <> 1 or not exists (select 1 from jsonb_array_elements(v_j -> 'convidados') x where x ->> 'pessoaId' = v_p2::text and x ->> 'resposta' = 'maybe')
     or not exists (select 1 from jsonb_array_elements(v_j -> 'respostas') x where x ->> 'pessoaId' = v_p2::text and (x ->> 'convidado')::boolean) then raise exception 'T6 depois: %', v_j; end if;
  v_res := v_res || 'T6 ';

  -- T7 meus convites e aceite pelo app
  v_j := pg_temp.g_como(v_conv, format('select app.event_my_invites(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_ev::text and (x ->> 'pedeConfirmacao')::boolean and x ->> 'resposta' is null) then raise exception 'T7 lista: %', v_j; end if;
  v_r := pg_temp.g_como(v_conv, format('select app.event_rsvp_answer(%L, %L, %L, %L)::text', v_ch, 'church_event', v_ev, 'yes'));
  if v_r not like '%"resposta": "yes"%' then raise exception 'T7 aceitar: %', v_r; end if;
  v_j := pg_temp.g_como(v_conv, format('select app.event_my_invites(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_ev::text and x ->> 'resposta' = 'yes') then raise exception 'T7 depois: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.event_my_invites(%L)::text', v_ch))::jsonb;
  if exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_ev::text) and not exists (select 1 from t_us where au = v_master and person_id in (v_convpes, v_p2)) then raise exception 'T7: quem não é convidado vê o convite'; end if;
  v_res := v_res || 'T7 ';

  -- T8 cancelado sai
  update app.church_events set status = 'cancelled', cancelled_at = now(), cancellation_reason = 'teste' where id = v_ev;
  v_j := pg_temp.g_como(v_conv, format('select app.event_my_invites(%L)::text', v_ch))::jsonb;
  if exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_ev::text) then raise exception 'T8: %', v_j; end if;
  v_res := v_res || 'T8 ';

  -- T9 reverter (sem convidados gravados)
  delete from app.event_rsvp_history where rsvp_id in (select id from app.event_rsvps where source_id = v_ev);
  delete from app.event_rsvps where source_id = v_ev;
  delete from app.event_invitees;
  execute $rev$
drop function app.event_my_invites(uuid);
drop function app.event_invitees_save(uuid, jsonb);
drop function private.convite_fim(text, uuid);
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
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at) order by p.full_name)
                       from app.event_rsvps r join app.people p on p.id = r.person_id where r.source_type = p_origem and r.source_id = p_id), '[]'::jsonb),
      'semResposta', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name)) order by p.full_name)
                       from (select distinct br.person_id from app.atend_broadcast_recipients br where br.broadcast_id = v_b and br.result = 'enfileirada') x
                       join app.people p on p.id = x.person_id
                      where not exists (select 1 from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = x.person_id)), '[]'::jsonb));
  end $f$;
revoke all on function app.event_rsvp_list(uuid, text, uuid) from public, anon;
grant execute on function app.event_rsvp_list(uuid, text, uuid) to authenticated;
drop table app.event_invitees;

  $rev$;
  select md5(replace(pg_get_functiondef('app.event_rsvp_list(uuid,text,uuid)'::regprocedure), chr(13), '')) into v_depois;
  if v_depois <> v_antes then raise exception 'T9: event_rsvp_list diferente depois do reverter'; end if;
  if to_regclass('app.event_invitees') is not null then raise exception 'T9: tabela ficou'; end if;
  v_res := v_res || 'T9 ';

  raise exception 'TESTE CONVITE_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
