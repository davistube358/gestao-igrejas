-- MIN_PADRAO_2 · um ponto só de escala no WhatsApp (ministérios + salas do Kids)
begin;

-- MINPADRAO2-BODY-BEGIN
do $g$
begin
  if not exists (select 1 from app.atend_automation_catalog where code = 'min_escala') then raise exception 'MIN_PADRAO_2 ABORTADO: ponto min_escala nao existe.'; end if;
  if position($a$a.action_code = 'min_escala'$a$ in pg_get_functiondef('private.atend_dispatch_candidates'::regproc)) > 0 then raise exception 'MIN_PADRAO_2 ABORTADO: ja aplicado.'; end if;
end $g$;

-- A. a fila automática/reenvio passa a olhar ministérios e salas do Kids no mesmo ponto
do $p$
declare v text := pg_get_functiondef('private.atend_dispatch_candidates'::regproc);
  v_de text := $a$if a.action_code = 'visitante_boas_vindas' then$a$;
  v_para text := $b$if a.action_code = 'min_escala' then   -- MIN_PADRAO_2
        return query select x.person_id, 'esc:' || x.id,
            jsonb_build_object('ministerio', x.ministerio, 'funcao', x.funcao, 'data', to_char(x.ts at time zone v_tz, 'DD/MM'), 'hora', to_char(x.ts at time zone v_tz, 'HH24:MI')), null::timestamptz
          from (select s.id, s.person_id, mi.name ministerio, s.staff_role funcao, e.starts_at ts
                  from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries mi on mi.id = s.ministry_id
                 where s.church_id = a.church_id and s.status = 'active' and s.response_status = 'pending' and e.status not in ('completed','cancelled')
                   and e.starts_at > now() and s.created_at >= v_since
                union all
                select st.id, st.person_id, mi.name, st.staff_role || ' · sala ' || r.name, e.starts_at
                  from app.kids_event_room_staff st join app.kids_event_rooms r on r.id = st.event_room_id
                  join app.church_events e on e.id = r.event_id join app.ministries mi on mi.id = e.ministry_id
                 where st.church_id = a.church_id and st.status = 'active' and st.response_status = 'pending' and e.status in ('planned','open')
                   and e.starts_at > now() and st.created_at >= v_since) x;
      elsif a.action_code = 'visitante_boas_vindas' then$b$;
begin
  if position(v_de in v) = 0 then raise exception 'MIN_PADRAO_2 ABORTADO: trecho nao encontrado.'; end if;
  execute replace(v, v_de, v_para);
end $p$;

-- B. um ponto só na tela Mensagens (o antigo fica guardado, fora da lista)
update app.atend_automation_catalog set name = 'Escala dos ministérios', source_module = 'escala',
       description = 'Aviso a quem foi escalado em qualquer ministério (no Kids, por sala), com confirmação por 1 ou 2.',
       manual_where = 'Ministérios › Escala (no Kids, por sala)'
 where code = 'min_escala';
update app.atend_automation_catalog set listed = false where code = 'kids_escala';

-- C. quem tinha o do Kids ligado passa a ter o ponto único ligado
insert into app.atend_automations (church_id, action_code, enabled, mode, send_hour, template, frequency, lead_hours, min_interval_hours, updated_by_user_account_id)
select a.church_id, 'min_escala', true, 'automatic', a.send_hour, c.default_template, c.default_frequency, c.default_lead_hours, c.min_interval_hours, a.updated_by_user_account_id
  from app.atend_automations a join app.atend_automation_catalog c on c.code = 'min_escala'
 where a.action_code = 'kids_escala' and a.mode <> 'manual'
on conflict (church_id, action_code) do update set enabled = true, mode = 'automatic', updated_at = now();
update app.atend_automations set enabled = false, mode = 'manual', updated_at = now() where action_code = 'kids_escala' and mode <> 'manual';
-- MINPADRAO2-BODY-END

commit;
