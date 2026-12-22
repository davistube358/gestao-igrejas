-- MIN_PADRAO_2 · TESTE com rollback (gerado; nada é gravado)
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

do $t$
declare v_ch uuid; a app.atend_automations; v_room uuid; v_ev uuid; v_kids uuid; v_min uuid; v_pk uuid; v_pm uuid; v_ua uuid; v_sk uuid; v_sm uuid; v_n int; r record; v_res text := '';
begin
  if not exists (select 1 from app.atend_automation_catalog where code = 'min_escala' and source_module = 'escala' and listed)
     or exists (select 1 from app.atend_automation_catalog where code = 'kids_escala' and listed) then raise exception 'T1 falhou'; end if;
  v_res := v_res || 'T1 ok; ';

  select * into a from app.atend_automations where action_code = 'min_escala' and mode = 'automatic' and church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  if a.id is null or a.active_since is null then raise exception 'T2 falhou'; end if;
  v_ch := a.church_id;
  if exists (select 1 from app.atend_automations where action_code = 'kids_escala' and mode <> 'manual') then raise exception 'T2b: kids ainda ligado'; end if;
  select count(*) into v_n from app.atend_automations where action_code = 'min_escala' and mode <> 'manual';
  v_res := v_res || 'T2 ok (' || v_n || ' igreja ligada); ';

  select r2.id, e.id, e.ministry_id into v_room, v_ev, v_kids from app.kids_event_rooms r2 join app.church_events e on e.id = r2.event_id
   where r2.church_id = v_ch and e.starts_at > now() and e.status in ('planned','open') order by e.starts_at limit 1;
  select mm.person_id into v_pk from app.ministry_memberships mm where mm.ministry_id = v_kids and mm.status = 'active' limit 1;
  select m.id into v_min from app.ministries m where m.church_id = v_ch and m.status = 'active' and m.kind <> 'kids' limit 1;
  select mm.person_id into v_pm from app.ministry_memberships mm where mm.ministry_id = v_min and mm.status = 'active' and mm.person_id <> v_pk limit 1;
  select id into v_ua from app.user_accounts where id = a.updated_by_user_account_id;
  if v_room is null or v_pk is null or v_pm is null then raise exception 'sem dados para o teste: sala %, pessoa kids %, pessoa ministerio %', v_room, v_pk, v_pm; end if;

  insert into app.kids_event_room_staff (church_id, event_room_id, person_id, staff_role, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, v_room, v_pk, 'professor', v_ua, v_ua) returning id into v_sk;
  select * into r from private.atend_dispatch_candidates(a) c where c.ref = 'esc:' || v_sk;
  if r.ref is null or r.vars->>'funcao' not like 'professor · sala %' then raise exception 'T3 falhou: %', r.vars; end if;
  v_res := v_res || 'T3 ok; ';
  if replace(private.atend_render(a.template, r.vars), '{nome}', '') like '%{%' then raise exception 'T4: sobrou variavel'; end if;
  v_res := v_res || 'T4 ok, texto: "' || private.atend_render(a.template, r.vars) || '"; envio do Kids: ' ||
    private.atend_dispatch(v_ch, 'min_escala', v_pk, r.ref, r.vars, null) || '; ';

  insert into app.ministry_event_staff (church_id, event_id, ministry_id, person_id, staff_role, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, v_ev, v_min, v_pm, 'apoio', v_ua, v_ua) returning id into v_sm;
  if not exists (select 1 from private.atend_dispatch_candidates(a) c where c.ref = 'esc:' || v_sm) then raise exception 'T5 falhou'; end if;
  v_res := v_res || 'T5 ok';

  raise exception 'TESTE MIN_PADRAO_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
