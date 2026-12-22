-- ESC_AUTO_2 TESTE COM ROLLBACK: cole inteiro; termina em excecao e nada fica gravado.
-- ESC_AUTO_2: confirmar a escala pelo WhatsApp (1 = confirmo, 2 = nao posso). Pelo app continua igual.
-- Envio: so sai se a igreja deixar a automacao em "automatico" no modulo Mensagens (chave geral respeitada).
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours, min_interval_hours, sort_order, modes_allowed, default_mode, trigger_kind, manual_where, variables)
select 'min_escala', 'Ministérios: escala', 'Aviso a quem foi escalado, com confirmação por 1 ou 2.', c.source_module,
       'Olá, {nome}! Você está na escala de {ministerio} ({funcao}) em {data} às {hora}. Responda *1* para confirmar ou *2* se não puder.',
       'once', 24, 1, 62, array['manual','automatic'], 'manual', 'event', 'Ministérios › Escala', array['nome','ministerio','funcao','data','hora']
  from app.atend_automation_catalog c where c.code = 'kids_escala'
on conflict (code) do nothing;
update app.atend_automation_catalog set default_template = 'Olá, {nome}! Você está na escala do Kids ({sala}) em {data} às {hora}. Responda *1* para confirmar ou *2* se não puder (ou pelo app, em "Minhas escalas").'
 where code = 'kids_escala';

create or replace function private.esc_notify_wa() returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare e app.church_events; m app.ministries; v_tz text;
begin
  begin   -- o aviso nunca pode impedir a escala de ser salva
    select * into e from app.church_events where id = new.event_id;
    select * into m from app.ministries where id = new.ministry_id;
    if new.status = 'active' and e.starts_at > now() then
      v_tz := private.v39_min_tz(new.church_id);
      perform private.atend_dispatch(new.church_id, 'min_escala', new.person_id, 'esc:' || new.id,
        jsonb_build_object('ministerio', m.name, 'funcao', new.staff_role, 'data', to_char(e.starts_at at time zone v_tz, 'DD/MM'), 'hora', to_char(e.starts_at at time zone v_tz, 'HH24:MI')), null);
    end if;
  exception when others then null;
  end;
  return new;
end $f$;
drop trigger if exists esc_notify_wa on app.ministry_event_staff;
create trigger esc_notify_wa after insert on app.ministry_event_staff for each row execute function private.esc_notify_wa();

create or replace function private.esc_from_inbound(p_church_id uuid, p_channel_id uuid, p_conv uuid, p_contact uuid, p_contact_person uuid, p_msg uuid, p_body text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v text := lower(btrim(regexp_replace(coalesce(p_body, ''), '[[:space:].!,✅👍🙏😊*_]+$', ''))); v_ans text; q record; v_person uuid; v_n int; v_txt text; v_lista text; r record; v_tz text;
begin
  if v ~ '^[*_ ]*(1|sim|confirmo|confirmado|confirmada)$' then v_ans := 'confirmed';
  elsif v ~ '^[*_ ]*(2|nao|não|nao posso|não posso|nao poderei|não poderei)$' then v_ans := 'declined';
  else return null; end if;
  -- a ultima pergunta enviada a este contato tem de ser de escala (senao quem trata e a confirmacao de presenca/comunicado)
  select s.action_code, s.person_id, m.metadata into q
    from app.atend_messages m join app.atend_conversations c on c.id = m.conversation_id left join app.atend_auto_sends s on s.message_id = m.id
   where c.contact_id = p_contact and c.church_id = p_church_id and m.direction = 'out' and m.delivery_status in ('sent','delivered','read')
     and m.created_at > now() - interval '7 days' and (m.metadata ?| array['rsvp','comresp'] or s.action_code in ('kids_escala','min_escala'))
   order by m.created_at desc limit 1;
  if not found or q.action_code is null or q.action_code not in ('kids_escala','min_escala') then return null; end if;
  v_person := coalesce(q.person_id, p_contact_person);
  if v_person is null then return null; end if;
  v_tz := private.v39_min_tz(p_church_id);

  create temp table _pend on commit drop as
    select 'min'::text as tipo, s.id, s.ministry_id, e.id as ev, e.starts_at, mi.name as nome
      from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries mi on mi.id = s.ministry_id
     where s.church_id = p_church_id and s.person_id = v_person and s.status = 'active' and s.response_status = 'pending' and e.starts_at > now() and e.status not in ('completed','cancelled')
    union all
    select 'kids', s.id, e.ministry_id, e.id, e.starts_at, 'Kids · ' || kr.name
      from app.kids_event_room_staff s join app.kids_event_rooms kr on kr.id = s.event_room_id join app.church_events e on e.id = kr.event_id
     where s.church_id = p_church_id and s.person_id = v_person and s.status = 'active' and s.response_status = 'pending' and e.starts_at > now() and e.status not in ('completed','cancelled');
  select count(*), string_agg(to_char(starts_at at time zone v_tz, 'DD/MM HH24:MI') || ' ' || nome, E'\n' order by starts_at) into v_n, v_lista from _pend;
  if v_n = 0 then drop table _pend; return null; end if;

  if v_ans = 'declined' and v_n > 1 then
    v_txt := 'Você tem ' || v_n || ' escalas esperando resposta:' || E'\n' || v_lista || E'\nAbra o app 2Gather, em "Minhas escalas", e marque em qual não pode.';
  else
    for r in select * from _pend loop
      if r.tipo = 'min' then
        update app.ministry_event_staff set response_status = v_ans, responded_at = now(), decline_reason = case when v_ans = 'declined' then 'Informado pelo WhatsApp' end where id = r.id;
      else
        update app.kids_event_room_staff set response_status = v_ans, responded_at = now(), decline_reason = case when v_ans = 'declined' then 'Informado pelo WhatsApp' end where id = r.id;
      end if;
      if v_ans = 'declined' then
        perform private.v39_kids_notify_leaders(p_church_id, r.ministry_id, case r.tipo when 'min' then 'min_escala_recusa' else 'kids_escala_recusa' end, 'Voluntário não pode na escala',
          (select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = v_person) || ' respondeu pelo WhatsApp que não pode em ' || to_char(r.starts_at at time zone v_tz, 'DD/MM HH24:MI') || ' (' || r.nome || ').',
          case r.tipo when 'min' then 'ministry_event_staff' else 'kids_event_room_staff' end, r.id, jsonb_build_object('event_id', r.ev, 'ministry_id', r.ministry_id));
      end if;
    end loop;
    v_txt := case when v_ans = 'confirmed' then 'Escala confirmada. Obrigado! 🙏' || E'\n' else 'Tudo bem, avisamos a liderança que você não pode:' || E'\n' end || v_lista;
  end if;
  drop table _pend;
  update app.atend_messages set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('escResposta', v_ans) where id = p_msg;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status, send_after, metadata)
  values (p_church_id, p_channel_id, p_conv, 'out', 'system', 'text', v_txt, 'pending', now(), jsonb_build_object('escAviso', true));
  return jsonb_build_object('origem', 'escala', 'resposta', v_ans, 'pendentes', v_n, 'pessoaId', v_person);
end $f$;
revoke all on function private.esc_from_inbound(uuid, uuid, uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function private.esc_notify_wa() from public, anon, authenticated;

-- liga na entrada do WhatsApp sem reescrever a funcao: troca so a linha da confirmacao de presenca
do $p$
declare d text := pg_get_functiondef('app.edge_atend_inbound(uuid,text,text,text,text,text,text)'::regprocedure);
  alvo text := 'v_rsvp := private.rsvp_from_inbound(k.church_id, k.id, cv.id, ct.id, ct.person_id, v_msg, p_body);';
begin
  if strpos(d, 'private.esc_from_inbound(') > 0 then return; end if;
  if strpos(d, alvo) = 0 then raise exception 'ESC_AUTO_2: linha da confirmacao nao encontrada em edge_atend_inbound'; end if;
  execute replace(d, alvo, 'v_rsvp := private.esc_from_inbound(k.church_id, k.id, cv.id, ct.id, ct.person_id, v_msg, p_body);   -- ESC_AUTO_2' || E'\n    if v_rsvp is null then ' || alvo || ' end if;');
end $p$;

do $t$
declare c uuid := 'dec0de00-0000-4000-8000-000000000001'; v_adm uuid; v_p uuid; v_ch uuid; v_min uuid; e1 uuid; e2 uuid; s1 uuid; s2 uuid; r jsonb; v_conv uuid; v_ct uuid; v_out uuid; v_st text;
begin
  select ua.id, ua.person_id into v_adm, v_p from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id and a.church_id = c and a.status = 'active' where ua.status = 'active' and ua.person_id is not null limit 1;
  insert into app.atend_channels (church_id, provider, display_name) values (c, 'simulador', 'TESTE ESC') returning id into v_ch;
  insert into app.ministries (church_id, name, status, kind, created_by_user_account_id) values (c, 'TESTE ESC WA', 'active', 'general', v_adm) returning id into v_min;
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id, created_by_user_account_id) values (c, 'TESTE e1', 'Voluntários', now() + interval '10 days', v_min, v_adm) returning id into e1;
  insert into app.church_events (church_id, name, event_type, starts_at, ministry_id, created_by_user_account_id) values (c, 'TESTE e2', 'Voluntários', now() + interval '17 days', v_min, v_adm) returning id into e2;
  update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = 'teste' where church_id = c and person_id = v_p and status = 'active' and response_status = 'pending';
  update app.kids_event_room_staff set status = 'removed', removed_at = now(), removed_reason = 'teste' where church_id = c and person_id = v_p and status = 'active' and response_status = 'pending';
  insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, staff_role, created_by_user_account_id, updated_by_user_account_id) values (c, v_min, e1, v_p, 'Voluntário', v_adm, v_adm) returning id into s1;
  r := app.edge_atend_inbound(v_ch, '5516999990001', 'Teste', 'ext-a', 'text', 'oi');
  v_conv := (r->>'conversaId')::uuid; v_ct := (r->>'contatoId')::uuid;
  if coalesce(r->>'confirmacao', '') <> '' then raise exception 'T1 oi virou resposta: %', r; end if;
  r := app.edge_atend_inbound(v_ch, '5516999990001', 'Teste', 'ext-b', 'text', '1');
  if coalesce(r->>'confirmacao', '') <> '' then raise exception 'T2 1 sem pergunta de escala confirmou: %', r; end if;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status) values (c, v_ch, v_conv, 'out', 'system', 'text', 'escala', 'sent') returning id into v_out;
  insert into app.atend_auto_sends (church_id, channel_id, action_code, person_id, contact_id, ref_key, message_id) values (c, v_ch, 'min_escala', v_p, v_ct, 'esc:' || s1, v_out);
  r := app.edge_atend_inbound(v_ch, '5516999990001', 'Teste', 'ext-c', 'text', ' 1. ');
  select response_status into v_st from app.ministry_event_staff where id = s1;
  if v_st <> 'confirmed' then raise exception 'T3 nao confirmou: % %', v_st, r; end if;
  if (r->>'iaPode')::boolean then raise exception 'T3 IA nao pode responder junto'; end if;
  update app.ministry_event_staff set response_status = 'pending', responded_at = null where id = s1;
  insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, staff_role, created_by_user_account_id, updated_by_user_account_id) values (c, v_min, e2, v_p, 'Voluntário', v_adm, v_adm) returning id into s2;
  r := app.edge_atend_inbound(v_ch, '5516999990001', 'Teste', 'ext-d', 'text', '2');
  if exists (select 1 from app.ministry_event_staff where id in (s1,s2) and response_status <> 'pending') then raise exception 'T4 com duas escalas o 2 nao pode recusar'; end if;
  update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = 'teste' where id = s2;
  r := app.edge_atend_inbound(v_ch, '5516999990001', 'Teste', 'ext-e', 'text', 'não posso');
  if not exists (select 1 from app.ministry_event_staff where id = s1 and response_status = 'declined' and decline_reason = 'Informado pelo WhatsApp') then raise exception 'T5 nao recusou: %', r; end if;
  if not exists (select 1 from app.atend_messages where conversation_id = v_conv and metadata ? 'escAviso') then raise exception 'T6 sem resposta automatica'; end if;
  raise exception 'TESTE ESC_AUTO_2 CONCLUIDO (nada foi gravado): T1-T6 ok';
end $t$;
