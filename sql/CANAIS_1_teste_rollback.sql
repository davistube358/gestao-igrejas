-- CANAIS_1_teste_rollback: comunicado e mensagem de culto/evento por WhatsApp e/ou aviso no app. Testa dentro de uma transação e desfaz tudo.
--   T1 salvar canais; T2 disparo só app (avisos, termina, uma vez só); T3 pausa geral segura o app; T4 cancelar recolhe os avisos;
--   T5 WhatsApp + app; T6 prévia e lista; T7 o reverter volta tudo.
-- Resultado esperado: ERROR: P0001: TESTE CANAIS_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6 T7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_sem text; v_k uuid; v_b uuid; v_b2 uuid; v_pp uuid[]; v_n integer; v_pausa boolean;
  v_r text; v_j jsonb; v_res text := ''; v_antes text; v_depois text; v_ck_antes text; v_ck_depois text;
begin
  if to_regclass('app.msg_groups') is null then raise exception 'TESTE CANAIS_1: falta o GRUPOS_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'channels') then raise exception 'CANAIS_1 já está aplicado'; end if;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['private.atend_broadcast_run()', 'app.atend_broadcast_save(uuid,jsonb)', 'app.event_message_save(uuid,jsonb)', 'app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_broadcast_list(uuid)', 'private.evmsg_json(app.church_event_messages)', 'app.atend_broadcast_preview(uuid,text,uuid,uuid[])']) x into v_antes;
  v_ck_antes := (select string_agg(conname || pg_get_constraintdef(oid), '|' order by conname) from pg_constraint where conrelid in ('app.atend_broadcasts'::regclass, 'app.church_event_messages'::regclass));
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
  if v_master is null then raise exception 'TESTE CANAIS_1: ninguém com atend.manage'; end if;
  select id into v_k from app.atend_channels where church_id = v_ch and is_active order by created_at limit 1;
  if v_k is null then raise exception 'TESTE CANAIS_1: igreja de teste sem canal'; end if;

  execute $corpo$
-- ===== CANAIS_1 (corpo) =====
-- Comunicados e mensagens de culto/evento escolhem por onde vão: WhatsApp e/ou aviso no app (sino de Avisos, app.notifications).
--   * App: no horário do envio, cada pessoa do público que tem usuário ativo na igreja recebe o aviso (uma vez por envio).
--     Respeita o status do envio (pausado/cancelado não vai) e a pausa geral do módulo Mensagens; não depende do número conectado,
--     da janela de horário nem dos limites do WhatsApp (aviso no app não arrisca o número).
--   * Só app: o envio termina quando os avisos são criados.
--   * Cancelar um envio recolhe os avisos do app que ainda estão no sino (status cancelled; nada é apagado).
-- Padrão: só WhatsApp (como era antes). Salvar sem a chave "canais" (ex.: Enviar agora) mantém os canais gravados.
alter table app.atend_broadcasts add column channels text[] not null default '{whatsapp}', add column app_sent_at timestamptz, add column app_count integer;
alter table app.atend_broadcasts add constraint atend_broadcasts_channels_check
  check (channels <@ array['whatsapp','app']::text[] and cardinality(channels) between 1 and 2);
alter table app.church_event_messages add column channels text[] not null default '{whatsapp}';
alter table app.church_event_messages add constraint church_event_messages_channels_check
  check (channels <@ array['whatsapp','app']::text[] and cardinality(channels) between 1 and 2);

-- canais vindos da tela (sem a chave: só WhatsApp, como antes)
create function private.msg_canais(p jsonb) returns text[]
 language plpgsql immutable set search_path to 'pg_catalog'
as $f$
  declare v text[];
  begin
    if p is null or not (p ? 'canais') then return array['whatsapp']; end if;
    if jsonb_typeof(p -> 'canais') <> 'array' then raise exception 'CHANNELS_INVALID: escolha WhatsApp e/ou app'; end if;
    v := array(select distinct x from jsonb_array_elements_text(p -> 'canais') x order by x desc);
    if cardinality(v) not between 1 and 2 or not (v <@ array['whatsapp','app']) then raise exception 'CHANNELS_INVALID: escolha WhatsApp e/ou app'; end if;
    return v;
  end $f$;

create function private.msg_tem_app(p_church_id uuid, p_person uuid) returns boolean
 language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = p_person and ua.status = 'active' and cua.church_id = p_church_id and cua.status = 'active')
$f$;

-- cria os avisos do app de um envio (uma vez)
create function private.msg_app_deliver(p_id uuid) returns integer
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare b app.atend_broadcasts; v_p uuid; v_nome text; v_n integer := 0; v_tit text; v_txt text;
  begin
    select * into b from app.atend_broadcasts where id = p_id for update;
    if not found or b.app_sent_at is not null or not ('app' = any(b.channels)) or b.status not in ('scheduled','sending') then return 0; end if;
    v_tit := case when b.source_type is not null then left(b.title, 200) else 'Comunicado da igreja' end;
    for v_p in select x from private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people) x loop
      select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_nome from app.people p where p.id = v_p;
      v_txt := btrim(replace(coalesce(b.body, ''), '{nome}', coalesce(v_nome, '')));
      if v_txt = '' then v_txt := 'Veja a mensagem de ' || b.title || '.'; end if;
      v_n := v_n + private.v39_notify(b.church_id, v_p, 'comunicado', v_tit, v_txt, 'atend_broadcast', b.id,
               jsonb_build_object('comunicado', b.id, 'imagem', b.image_path, 'origem', b.source_type, 'eventoId', b.source_id), 'normal');
    end loop;
    update app.atend_broadcasts set app_sent_at = now(), app_count = v_n, started_at = coalesce(started_at, now()), updated_at = now() where id = b.id;
    perform private.atend_log(b.church_id, 'broadcast', b.id, 'app_sent', null, jsonb_build_object('avisos', v_n));
    return v_n;
  end $f$;

-- recolhe os avisos do app de um envio cancelado
create function private.msg_app_withdraw(p_id uuid) returns integer
 language plpgsql security definer set search_path to 'pg_catalog', 'app'
as $f$
  declare v_n integer;
  begin
    update app.notifications set status = 'cancelled', cancelled_at = now()
     where source_type = 'atend_broadcast' and source_id = p_id and status in ('unread','read');
    get diagnostics v_n = row_count;
    return v_n;
  end $f$;
revoke all on function private.msg_canais(jsonb), private.msg_tem_app(uuid,uuid), private.msg_app_deliver(uuid), private.msg_app_withdraw(uuid) from public, anon, authenticated;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'CANAIS_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

-- disparo: avisos do app primeiro; envio só pelo app termina aí; WhatsApp segue como antes
select pg_temp.troca('private.atend_broadcast_run()'::regprocedure, array[
  'order by scheduled_at for update skip locked loop', 'order by scheduled_at for update skip locked loop
      if ''app'' = any(b.channels) and b.app_sent_at is null and not coalesce((select st.auto_paused from app.atend_settings st where st.church_id = b.church_id), false) then   -- CANAIS_1
        perform private.msg_app_deliver(b.id);
        if not (''whatsapp'' = any(b.channels)) then
          update app.atend_broadcasts set status = ''sent'', finished_at = now(), updated_at = now() where id = b.id;
          perform private.atend_log(b.church_id, ''broadcast'', b.id, ''finished'', null, jsonb_build_object(''canal'', ''app''));
        end if;
      end if;
      continue when not (''whatsapp'' = any(b.channels));', '1']);
-- comunicado: grava os canais
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'audience_people, scheduled_at, created_by_user_account_id, updated_by_user_account_id)', 'audience_people, scheduled_at, channels, created_by_user_account_id, updated_by_user_account_id)', '1',
  'v_people, v_when, v_me, v_me) returning * into b;', 'v_people, v_when, private.msg_canais(p), v_me, v_me) returning * into b;', '1',
  'update app.atend_broadcasts set title = btrim(p ->> ''titulo''), body = btrim(p ->> ''mensagem''), audience = v_aud,', 'update app.atend_broadcasts set title = btrim(p ->> ''titulo''), body = btrim(p ->> ''mensagem''), audience = v_aud, channels = case when p ? ''canais'' then private.msg_canais(p) else channels end,', '1']);
-- mensagem do culto/evento: grava os canais na mensagem e no envio programado; desligar o envio recolhe os avisos do app
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'v_img text; m app.church_event_messages;', 'v_img text; v_canais text[] := case when p ? ''canais'' then private.msg_canais(p) end; m app.church_event_messages;', '1',
  'insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, audience_ref, audience_people,', 'insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, audience_ref, audience_people, channels,', '1',
  'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, v_me, v_me) returning * into m;', 'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, coalesce(v_canais, array[''whatsapp'']), v_me, v_me) returning * into m;', '1',
  'update app.church_event_messages set body = v_body, image_path = v_img, audience = v_aud,', 'update app.church_event_messages set body = v_body, image_path = v_img, audience = v_aud, channels = coalesce(v_canais, channels),', '1',
  'update app.atend_broadcasts set title = v_title, body = v_body, image_path = v_img, audience = v_aud,', 'update app.atend_broadcasts set title = v_title, body = v_body, image_path = v_img, audience = v_aud, channels = m.channels,', '1',
  'scheduled_at, source_type, source_id, image_path,', 'scheduled_at, source_type, source_id, image_path, channels,', '1',
  'v_when, v_type, v_src, v_img, v_me, v_me) returning * into b;', 'v_when, v_type, v_src, v_img, m.channels, v_me, v_me) returning * into b;', '1',
  'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', ''Envio programado desligado na tela do evento'',', 'perform private.msg_app_withdraw(b.id);   -- CANAIS_1
      perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', ''Envio programado desligado na tela do evento'',', '1']);
-- cancelar o comunicado recolhe os avisos do app (também depois de enviado pelo app)
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'',''paused'') and not (b.status = ''sent'' and exists', 'if b.status not in (''scheduled'',''sending'',''paused'') and not (b.status = ''sent'' and exists (select 1 from app.notifications nt where nt.source_type = ''atend_broadcast'' and nt.source_id = b.id and nt.status in (''unread'',''read''))) and not (b.status = ''sent'' and exists', '1',
  'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', btrim(p_reason), jsonb_build_object(''pendentes_canceladas'', v_n));', 'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', btrim(p_reason), jsonb_build_object(''pendentes_canceladas'', v_n, ''avisos_recolhidos'', private.msg_app_withdraw(b.id)));', '1']);
-- lista, mensagem do evento e prévia mostram os canais e quantos têm o app
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''pausadoEm'', b.paused_at,', '''pausadoEm'', b.paused_at, ''canais'', to_jsonb(b.channels), ''appEm'', b.app_sent_at, ''appQtd'', b.app_count,', '1']);
select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  '''publico'', m.audience, ''publicoRef''', '''canais'', to_jsonb(m.channels), ''publico'', m.audience, ''publicoRef''', '1',
  '''motivoCancelamento'', b.cancel_reason,', '''motivoCancelamento'', b.cancel_reason, ''canais'', to_jsonb(b.channels), ''appEm'', b.app_sent_at, ''appQtd'', b.app_count,', '1']);
select pg_temp.troca('app.atend_broadcast_preview(uuid,text,uuid,uuid[])'::regprocedure, array[
  '''alcancaveis'', count(*) filter (where digits is not null and allowed and not recusou))', '''alcancaveis'', count(*) filter (where digits is not null and allowed and not recusou),
             ''comApp'', count(*) filter (where private.msg_tem_app(p_church_id, pid)))', '1']);

  $corpo$;

  select array_agg(x) into v_pp from (select cp.person_id x from app.church_people cp join app.people p on p.id = cp.person_id
     where cp.church_id = v_ch and cp.ended_at is null and cp.status not in ('closed','transferred','inactive') and p.status = 'active' and p.anonymized_at is null
       and private.msg_tem_app(v_ch, cp.person_id) order by cp.person_id limit 3) z;
  if coalesce(cardinality(v_pp), 0) < 1 then raise exception 'TESTE CANAIS_1: ninguém com o app'; end if;
  v_n := cardinality(v_pp);
  select auto_paused into v_pausa from app.atend_settings where church_id = v_ch;

  -- T1 canais no comunicado
  if private.msg_canais('{}'::jsonb) <> array['whatsapp'] or private.msg_canais('{"canais":["app","whatsapp","app"]}'::jsonb) <> array['whatsapp','app'] then raise exception 'T1 msg_canais'; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L)::text', v_ch,
           jsonb_build_object('titulo', 'Teste CANAIS_1', 'mensagem', 'Oi {nome}', 'publico', 'people', 'pessoas', to_jsonb(v_pp), 'quando', now() + interval '1 day', 'canais', jsonb_build_array('app'))))::jsonb;
  v_b := (v_j ->> 'id')::uuid;
  if (select channels from app.atend_broadcasts where id = v_b) <> array['app'] then raise exception 'T1 salvar: %', v_j; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L)::text', v_ch,
           jsonb_build_object('id', v_b, 'titulo', 'Teste CANAIS_1', 'mensagem', 'Oi {nome}', 'publico', 'people', 'pessoas', to_jsonb(v_pp), 'quando', now() + interval '1 day')));
  if v_r like 'X:%' or (select channels from app.atend_broadcasts where id = v_b) <> array['app'] then raise exception 'T1 salvar sem canais manteve? %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L)::text', v_ch,
           jsonb_build_object('titulo', 'Teste CANAIS_1', 'mensagem', 'Oi', 'publico', 'members', 'quando', now() + interval '1 day', 'canais', jsonb_build_array('sms'))));
  if v_r not like 'X:%CHANNELS_INVALID%' then raise exception 'T1 canal inválido: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_save(%L, %L)::text', v_ch,
           jsonb_build_object('titulo', 'Teste CANAIS_1', 'mensagem', 'Oi', 'publico', 'members', 'quando', now() + interval '1 day', 'canais', '[]'::jsonb)));
  if v_r not like 'X:%CHANNELS_INVALID%' then raise exception 'T1 sem canal: %', v_r; end if;
  v_res := v_res || 'T1 ';

  -- T2 disparo só pelo app: cria os avisos, termina o envio, não manda WhatsApp e não repete
  update app.atend_settings set auto_paused = false where church_id = v_ch;
  update app.atend_broadcasts set scheduled_at = now() - interval '1 minute' where id = v_b;
  perform private.atend_broadcast_run();
  if (select count(*) from app.notifications where source_type = 'atend_broadcast' and source_id = v_b and status = 'unread' and notification_type = 'comunicado') < v_n then
    raise exception 'T2 avisos: % de %', (select count(*) from app.notifications where source_id = v_b), v_n; end if;
  if not (select status = 'sent' and app_sent_at is not null and app_count >= v_n from app.atend_broadcasts where id = v_b) then raise exception 'T2 status'; end if;
  if exists (select 1 from app.atend_messages where metadata ->> 'comunicado' = v_b::text) then raise exception 'T2 mandou WhatsApp'; end if;
  if exists (select 1 from app.notifications where source_id = v_b and body like '%{nome}%') then raise exception 'T2 {nome}'; end if;
  v_r := (select count(*)::text from app.notifications where source_id = v_b);
  perform private.atend_broadcast_run(); perform private.msg_app_deliver(v_b);
  if (select count(*)::text from app.notifications where source_id = v_b) <> v_r then raise exception 'T2 repetiu'; end if;
  v_res := v_res || 'T2 ';

  -- T3 pausa geral segura o aviso do app
  insert into app.atend_broadcasts (church_id, title, body, audience, audience_people, scheduled_at, status, channels)
  values (v_ch, 'Teste CANAIS_1 b', 'Oi', 'people', v_pp, now() - interval '1 minute', 'scheduled', array['whatsapp','app']) returning id into v_b2;
  update app.atend_settings set auto_paused = true where church_id = v_ch;
  perform private.atend_broadcast_run();
  if (select app_sent_at is not null or status <> 'scheduled' from app.atend_broadcasts where id = v_b2) or exists (select 1 from app.notifications where source_id = v_b2) then raise exception 'T3 pausa'; end if;
  v_res := v_res || 'T3 ';

  -- T4 cancelar depois de enviado pelo app recolhe os avisos
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b, 'teste canais'));
  if v_r like 'X:%' then raise exception 'T4 cancelar: %', v_r; end if;
  if exists (select 1 from app.notifications where source_id = v_b and status <> 'cancelled') or (select status from app.atend_broadcasts where id = v_b) <> 'cancelled' then raise exception 'T4 recolher'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.atend_broadcast_cancel(%L, %L, %L)::text', v_ch, v_b, 'teste canais'));
  if v_r not like 'X:%BROADCAST_LOCKED%' then raise exception 'T4 cancelar duas vezes: %', v_r; end if;
  v_res := v_res || 'T4 ';

  -- T5 WhatsApp + app: o app sai mesmo sem número conectado; o envio segue para o WhatsApp
  update app.atend_settings set auto_paused = false where church_id = v_ch;
  perform private.atend_broadcast_run();
  if not (select app_sent_at is not null and app_count >= v_n and status in ('scheduled','sending','sent') from app.atend_broadcasts where id = v_b2) then raise exception 'T5 app'; end if;
  if (select status from app.atend_broadcasts where id = v_b2) = 'sent'
     and not exists (select 1 from app.atend_broadcast_recipients where broadcast_id = v_b2) then raise exception 'T5 terminou sem o WhatsApp'; end if;
  v_res := v_res || 'T5 ';

  -- T6 prévia (quem tem o app), lista e mensagem do evento com os canais
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_preview(%L, %L, null, %L)::text', v_ch, 'people', v_pp))::jsonb;
  if (v_j ->> 'comApp')::integer <> v_n then raise exception 'T6 prévia: %', v_j; end if;
  v_j := pg_temp.g_como(v_master, format('select app.atend_broadcast_list(%L)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j) x where x ->> 'id' = v_b2::text and x -> 'canais' = '["whatsapp","app"]'::jsonb and (x ->> 'appQtd')::integer >= v_n and x ? 'appEm') then
    raise exception 'T6 lista: %', v_j; end if;
  if position('''canais'', to_jsonb(m.channels)' in pg_get_functiondef('private.evmsg_json(app.church_event_messages)'::regprocedure)) = 0 then raise exception 'T6 evento'; end if;
  update app.atend_settings set auto_paused = v_pausa where church_id = v_ch;
  v_res := v_res || 'T6 ';

  -- T7 reverter (recusa com avisos do app gravados: o teste tira os dele antes)
  update app.atend_broadcasts set channels = '{whatsapp}', app_sent_at = null, app_count = null where channels <> '{whatsapp}' or app_sent_at is not null;
  update app.church_event_messages set channels = '{whatsapp}' where channels <> '{whatsapp}';
  execute $rev$
-- ===== CANAIS_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_broadcasts where channels <> '{whatsapp}' or app_sent_at is not null)
     or exists (select 1 from app.church_event_messages where channels <> '{whatsapp}') then
    raise exception 'CANAIS_1 reverter: há envios com aviso no app; o reverter não apaga esse registro';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'CANAIS_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_run()'::regprocedure, array[
  'order by scheduled_at for update skip locked loop
      if ''app'' = any(b.channels) and b.app_sent_at is null and not coalesce((select st.auto_paused from app.atend_settings st where st.church_id = b.church_id), false) then   -- CANAIS_1
        perform private.msg_app_deliver(b.id);
        if not (''whatsapp'' = any(b.channels)) then
          update app.atend_broadcasts set status = ''sent'', finished_at = now(), updated_at = now() where id = b.id;
          perform private.atend_log(b.church_id, ''broadcast'', b.id, ''finished'', null, jsonb_build_object(''canal'', ''app''));
        end if;
      end if;
      continue when not (''whatsapp'' = any(b.channels));', 'order by scheduled_at for update skip locked loop', '1']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'update app.atend_broadcasts set title = btrim(p ->> ''titulo''), body = btrim(p ->> ''mensagem''), audience = v_aud, channels = case when p ? ''canais'' then private.msg_canais(p) else channels end,', 'update app.atend_broadcasts set title = btrim(p ->> ''titulo''), body = btrim(p ->> ''mensagem''), audience = v_aud,', '1',
  'v_people, v_when, private.msg_canais(p), v_me, v_me) returning * into b;', 'v_people, v_when, v_me, v_me) returning * into b;', '1',
  'audience_people, scheduled_at, channels, created_by_user_account_id, updated_by_user_account_id)', 'audience_people, scheduled_at, created_by_user_account_id, updated_by_user_account_id)', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'perform private.msg_app_withdraw(b.id);   -- CANAIS_1
      perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', ''Envio programado desligado na tela do evento'',', 'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', ''Envio programado desligado na tela do evento'',', '1',
  'v_when, v_type, v_src, v_img, m.channels, v_me, v_me) returning * into b;', 'v_when, v_type, v_src, v_img, v_me, v_me) returning * into b;', '1',
  'scheduled_at, source_type, source_id, image_path, channels,', 'scheduled_at, source_type, source_id, image_path,', '1',
  'update app.atend_broadcasts set title = v_title, body = v_body, image_path = v_img, audience = v_aud, channels = m.channels,', 'update app.atend_broadcasts set title = v_title, body = v_body, image_path = v_img, audience = v_aud,', '1',
  'update app.church_event_messages set body = v_body, image_path = v_img, audience = v_aud, channels = coalesce(v_canais, channels),', 'update app.church_event_messages set body = v_body, image_path = v_img, audience = v_aud,', '1',
  'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, coalesce(v_canais, array[''whatsapp'']), v_me, v_me) returning * into m;', 'values (p_church_id, v_type, v_src, v_body, v_img, v_aud, v_ref, v_people, v_me, v_me) returning * into m;', '1',
  'insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, audience_ref, audience_people, channels,', 'insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, audience_ref, audience_people,', '1',
  'v_img text; v_canais text[] := case when p ? ''canais'' then private.msg_canais(p) end; m app.church_event_messages;', 'v_img text; m app.church_event_messages;', '1']);
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', btrim(p_reason), jsonb_build_object(''pendentes_canceladas'', v_n, ''avisos_recolhidos'', private.msg_app_withdraw(b.id)));', 'perform private.atend_log(p_church_id, ''broadcast'', b.id, ''cancelled'', btrim(p_reason), jsonb_build_object(''pendentes_canceladas'', v_n));', '1',
  'if b.status not in (''scheduled'',''sending'',''paused'') and not (b.status = ''sent'' and exists (select 1 from app.notifications nt where nt.source_type = ''atend_broadcast'' and nt.source_id = b.id and nt.status in (''unread'',''read''))) and not (b.status = ''sent'' and exists', 'if b.status not in (''scheduled'',''sending'',''paused'') and not (b.status = ''sent'' and exists', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''pausadoEm'', b.paused_at, ''canais'', to_jsonb(b.channels), ''appEm'', b.app_sent_at, ''appQtd'', b.app_count,', '''pausadoEm'', b.paused_at,', '1']);
select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  '''motivoCancelamento'', b.cancel_reason, ''canais'', to_jsonb(b.channels), ''appEm'', b.app_sent_at, ''appQtd'', b.app_count,', '''motivoCancelamento'', b.cancel_reason,', '1',
  '''canais'', to_jsonb(m.channels), ''publico'', m.audience, ''publicoRef''', '''publico'', m.audience, ''publicoRef''', '1']);
select pg_temp.troca('app.atend_broadcast_preview(uuid,text,uuid,uuid[])'::regprocedure, array[
  '''alcancaveis'', count(*) filter (where digits is not null and allowed and not recusou),
             ''comApp'', count(*) filter (where private.msg_tem_app(p_church_id, pid)))', '''alcancaveis'', count(*) filter (where digits is not null and allowed and not recusou))', '1']);

drop function private.msg_app_deliver(uuid);
drop function private.msg_app_withdraw(uuid);
drop function private.msg_tem_app(uuid, uuid);
drop function private.msg_canais(jsonb);
alter table app.church_event_messages drop constraint church_event_messages_channels_check, drop column channels;
alter table app.atend_broadcasts drop constraint atend_broadcasts_channels_check, drop column channels, drop column app_sent_at, drop column app_count;

  $rev$;
  select md5(string_agg(replace(pg_get_functiondef(x::regprocedure), chr(13), ''), '|' order by x)) from unnest(array['private.atend_broadcast_run()', 'app.atend_broadcast_save(uuid,jsonb)', 'app.event_message_save(uuid,jsonb)', 'app.atend_broadcast_cancel(uuid,uuid,text)', 'app.atend_broadcast_list(uuid)', 'private.evmsg_json(app.church_event_messages)', 'app.atend_broadcast_preview(uuid,text,uuid,uuid[])']) x into v_depois;
  v_ck_depois := (select string_agg(conname || pg_get_constraintdef(oid), '|' order by conname) from pg_constraint where conrelid in ('app.atend_broadcasts'::regclass, 'app.church_event_messages'::regclass));
  if v_depois <> v_antes then raise exception 'T7: funções diferentes depois do reverter'; end if;
  if v_ck_depois <> v_ck_antes then raise exception 'T7: restrições diferentes depois do reverter'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'channels') then raise exception 'T7: coluna ficou'; end if;
  v_res := v_res || 'T7 ';

  raise exception 'TESTE CANAIS_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
