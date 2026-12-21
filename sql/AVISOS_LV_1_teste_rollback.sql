-- AVISOS_LV_1: teste com rollback (nada fica gravado).
do $t$
declare v_fn regprocedure; d text; v_de text := 'not private.aviso_evento_passado(n.source_type, n.source_id, n.metadata)';
  v_w uuid; v_c uuid;
begin
  /* AVISOS_LV_1: Lar de Vida ja distribuido, visitado, decidido ou encerrado nao e cobrado por e-mail nem WhatsApp. */
  create function private.aviso_lv_resolvido(p_tipo text, p_src text, p_id uuid) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select p_src is not distinct from 'life_home_journey' and exists (select 1 from app.life_home_journeys j where j.id = p_id and case p_tipo
      when 'lar_de_vida_distribuicao' then not (j.status = 'waiting_assignment' and not exists (select 1 from app.life_home_assignments a where a.journey_id = j.id and a.ended_at is null))
      when 'lar_de_vida_atraso' then not (j.status = 'in_progress' and j.concluded_at is null
                                          and coalesce((case when j.status = 'in_progress' then private.v39_lv_prevista(j.id) end ->> 'atrasada')::boolean, false))
      when 'lar_de_vida_decisao' then j.decided_at is not null or j.status in ('completed', 'cancelled', 'refused', 'released')
      else j.status in ('completed', 'cancelled', 'refused', 'released') end) $f$;
  revoke all on function private.aviso_lv_resolvido(text, text, uuid) from public, anon, authenticated;
  foreach v_fn in array array['app.v39_email_avisos_claim(integer)'::regprocedure, 'private.wa_avisos_run()'::regprocedure] loop
    d := pg_get_functiondef(v_fn);
    if (length(d) - length(replace(d, v_de, ''))) / length(v_de) <> 1 then raise exception 'AVISOS_LV_1: trecho nao encontrado em %', v_fn; end if;
    execute replace(d, v_de, v_de || ' and not private.aviso_lv_resolvido(n.notification_type, n.source_type, n.source_id)');
  end loop;
  select j.id into v_w from app.life_home_journeys j where j.status = 'waiting_assignment' and not exists (select 1 from app.life_home_assignments a where a.journey_id = j.id and a.ended_at is null) limit 1;
  select j.id into v_c from app.life_home_journeys j where j.status = 'cancelled' limit 1;
  if v_w is null or v_c is null then raise exception 'sem dados de teste'; end if;
  if private.aviso_lv_resolvido('lar_de_vida_distribuicao', 'life_home_journey', v_w) then raise exception 'T1 aguardando deve cobrar'; end if;
  if not private.aviso_lv_resolvido('lar_de_vida_distribuicao', 'life_home_journey', v_c) then raise exception 'T2 cancelado'; end if;
  if not private.aviso_lv_resolvido('lar_de_vida_atraso', 'life_home_journey', v_w) then raise exception 'T3 sem atraso'; end if;
  if private.aviso_lv_resolvido('lar_de_vida_decisao', 'life_home_journey', v_w) or not private.aviso_lv_resolvido('lar_de_vida', 'life_home_journey', v_c) then raise exception 'T4 decisao/recebido'; end if;
  if private.aviso_lv_resolvido('kids_escala', 'kids_event_room_staff', v_c) or private.aviso_lv_resolvido('x', null, null) then raise exception 'T5 outros avisos'; end if;
  perform app.v39_email_avisos_claim(50);
  perform private.wa_avisos_run();
  if has_function_privilege('authenticated', 'private.aviso_lv_resolvido(text, text, uuid)', 'execute') then raise exception 'T7 permissao'; end if;
  raise exception 'TESTE AVISOS_LV_1 CONCLUIDO (nada foi gravado): T1 a T7';
end $t$;
