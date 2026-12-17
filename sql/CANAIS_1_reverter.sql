-- CANAIS_1_reverter: volta as funções e retira os canais. Conferido no T7 do teste.
-- Recusa se algum envio já usou o aviso no app.
begin;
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

commit;
