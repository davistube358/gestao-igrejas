-- CANAIS_1_aplicar: comunicados e mensagens de culto/evento por WhatsApp e/ou aviso no app (sino de Avisos).
-- Corpo idêntico ao do teste. Rode só depois do CANAIS_1_teste_rollback passar.
begin;
do $a$
begin
  if to_regclass('app.msg_groups') is null then raise exception 'CANAIS_1: falta o GRUPOS_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'channels') then raise exception 'CANAIS_1 já está aplicado'; end if;
end $a$;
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

commit;

select to_regprocedure('private.msg_app_deliver(uuid)') is not null as entrega_ok,
       position('msg_app_deliver' in pg_get_functiondef('private.atend_broadcast_run()'::regprocedure)) > 0 as disparo_ok,
       position('msg_app_withdraw' in pg_get_functiondef('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure)) > 0 as cancelar_ok,
       position('channels' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) > 0 as evento_ok,
       (select count(*) from app.atend_broadcasts where channels <> '{whatsapp}') as envios_com_app;
