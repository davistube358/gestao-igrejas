-- KIDS_15_aplicar: aviso automático e manual na retirada do Kids; avisos do Kids fora do limite por pessoa.
-- Rode só depois do KIDS_15_teste_rollback passar. Corpo idêntico ao do teste.
begin;
do $a$
declare d text; de text;
begin
  if exists (select 1 from app.atend_automation_catalog where code = 'kids_retirada') then raise exception 'KIDS_15 já está aplicado'; end if;
  -- ===== KIDS_15 · corpo (igual no teste e no aplicar) =====
  -- 1) novo ponto de envio: aviso de retirada (manual ou automático)
  insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours, min_interval_hours, sort_order,
                                            modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, listed, variables)
  values ('kids_retirada', 'Kids: aviso de retirada', 'Avisa o responsável quando a criança é retirada do Kids.', 'kids',
          'Oi, {nome}! {crianca} foi retirada do Kids às {hora} por {quem}.', 'once', 0, 1, 62,
          array['manual','automatic'], 'manual', 'event', 'Kids › Retirada › WhatsApp ao responsável', null, true,
          array['nome','crianca','hora','quem']);

  -- 2) candidatos do disparo automático (quem trouxe a criança é avisado)
  d := pg_get_functiondef('private.atend_dispatch_candidates'::regproc);
  de := 'elsif a.action_code = ''lv_convite_visita'' then';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_15: trecho dos candidatos mudou'; end if;
  execute replace(d, de, $x$elsif a.action_code = 'kids_retirada' then
        return query select k.brought_by_person_id, 'kr:' || k.id,
            jsonb_build_object('crianca', coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)),
                               'hora', to_char(k.picked_up_at at time zone v_tz, 'HH24:MI'),
                               'quem', coalesce(nullif(btrim(q.preferred_name), ''), split_part(q.full_name, ' ', 1))), null::timestamptz
          from app.kids_checkins k
          join app.people p on p.id = k.child_person_id
          join app.people q on q.id = k.picked_up_by_person_id
         where k.church_id = a.church_id and k.status = 'picked_up' and k.brought_by_person_id is not null and k.picked_up_at >= v_since;
      $x$ || de);

  -- 3) entrada e retirada não entram no intervalo mínimo nem no limite diário por pessoa (o limite do número continua)
  d := pg_get_functiondef('app.edge_atend_enqueue_auto'::regproc);
  de := 'if exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and person_id = p_person_id';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_15: trecho da frequência mudou'; end if;
  d := replace(d, de, 'if p_action not in (''kids_lembrete'', ''kids_retirada'') and exists (select 1 from app.atend_auto_sends where church_id = p_church_id and action_code = p_action and person_id = p_person_id');
  de := 'if v_n >= coalesce(s.auto_max_per_person_day, 2) then';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_15: trecho do limite mudou'; end if;
  execute replace(d, de, 'if p_action not in (''kids_lembrete'', ''kids_retirada'') and v_n >= coalesce(s.auto_max_per_person_day, 2) then');

  -- 4) a retirada devolve o WhatsApp de quem trouxe, para o botão manual
  d := pg_get_functiondef('app.v39_kids_checkout'::regproc);
  de := 'jsonb_build_object(''ok'', true);';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_15: trecho da retirada mudou'; end if;
  execute replace(d, de, 'jsonb_build_object(''ok'', true, ''whatsapp'', private.v39_kids_whatsapp(c.brought_by_person_id), ''igreja'', (select name from app.churches where id = p_church_id));');

  -- 5) quem já usa a entrada automática passa a ter a retirada automática (vale daqui para frente)
  insert into app.atend_automations (church_id, action_code, mode, enabled, template, frequency, lead_hours, min_interval_hours, active_since, updated_by_user_account_id)
  select church_id, 'kids_retirada', 'automatic', true, 'Oi, {nome}! {crianca} foi retirada do Kids às {hora} por {quem}.', 'once', 0, 1, now(), updated_by_user_account_id
    from app.atend_automations where action_code = 'kids_lembrete' and mode = 'automatic';
end $a$;
commit;
