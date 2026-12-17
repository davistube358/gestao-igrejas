-- CONFIRMA_1_reverter: volta a mensagem e o webhook como eram e retira a confirmação de presença. Conferido no T7 do teste.
-- Recusa se já houver confirmações gravadas.
begin;
-- ===== CONFIRMA_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.event_rsvps) then
    raise exception 'CONFIRMA_1 reverter: já há confirmações gravadas; elas não podem ser apagadas (desligue a confirmação nos eventos em vez de reverter)';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'CONFIRMA_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure, array[
  'v_body := replace(p_b.body, ''{nome}'', coalesce(v_name, '''')) || private.rsvp_texto(p_b);   -- CONFIRMA_1', 'v_body := replace(p_b.body, ''{nome}'', coalesce(v_name, ''''));', '1',
  'jsonb_build_object(''comunicado'', p_b.id) || private.rsvp_meta(p_b))', 'jsonb_build_object(''comunicado'', p_b.id))', '1']);
select pg_temp.troca('app.edge_atend_inbound(uuid,text,text,text,text,text,text)'::regprocedure, array[
  'v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb; v_rsvp jsonb;', 'v_msg uuid; v_p uuid; v_n integer; v_ai boolean; v_sit jsonb;', '1',
  'v_rsvp := private.rsvp_from_inbound(k.church_id, k.id, cv.id, ct.id, ct.person_id, v_msg, p_body);   -- CONFIRMA_1
    v_sit := private.atend_ai_situation(k.church_id);', 'v_sit := private.atend_ai_situation(k.church_id);', '1',
  '
    if v_rsvp is not null then v_ai := false; end if;', '', '1',
  '''ultimaEntrada'', cv.last_inbound_at, ''confirmacao'', v_rsvp);', '''ultimaEntrada'', cv.last_inbound_at);', '1']);

drop function app.event_rsvp_config_save(uuid, jsonb);
drop function app.event_rsvp_configs_list(uuid);
drop function app.event_rsvp_answer(uuid, text, uuid, text);
drop function app.event_rsvp_list(uuid, text, uuid);
drop function app.event_rsvp_set(uuid, text, uuid, uuid, text);
drop function private.rsvp_from_inbound(uuid, uuid, uuid, uuid, uuid, uuid, text);
drop function private.rsvp_meta(app.atend_broadcasts);
drop function private.rsvp_texto(app.atend_broadcasts);
drop function private.rsvp_record(uuid, text, uuid, uuid, text, text, uuid, uuid);
drop function private.rsvp_config(text, uuid);
drop function private.rsvp_start(text, uuid);
drop table app.event_rsvp_history;
drop table app.event_rsvps;
drop table app.event_rsvp_configs;

commit;
