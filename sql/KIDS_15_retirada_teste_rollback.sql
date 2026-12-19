-- KIDS_15_teste_rollback: aplica o corpo, confere e desfaz tudo (termina sempre em erro proposital).
do $t$
declare d text; de text; k app.kids_checkins; a app.atend_automations; r record; v_res text := ''; v_txt text;
begin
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

  -- ===== testes =====
  select * into k from app.kids_checkins where status = 'present'
     and church_id in (select church_id from app.atend_automations where action_code = 'kids_retirada') order by checked_in_at desc limit 1;
  if k.id is null then raise exception 'FALHOU T0: precisa de uma criança na sala numa igreja com o envio automático'; end if;

  -- T1: entrada sai mesmo com o limite diário da pessoa estourado
  select * into a from app.atend_automations where church_id = k.church_id and action_code = 'kids_lembrete';
  delete from app.atend_dispatch_facts where church_id = k.church_id and ref_key = 'kc:' || k.id;
  select * into r from private.atend_dispatch_candidates(a) where ref = 'kc:' || k.id;
  if r.ref is null then v_res := v_res || ' T1=sem candidato (entrada antiga)';
  else
    v_txt := private.atend_dispatch(k.church_id, a.action_code, r.pessoa, r.ref, r.vars, r.quando);
    if v_txt not in ('enfileirada', 'ja_tratado', 'duplicada') then raise exception 'FALHOU T1: %', v_txt; end if;
    v_res := v_res || ' T1=' || v_txt;
  end if;

  -- T2: retirada gera o aviso para quem trouxe, com o nome de quem retirou
  update app.kids_checkins set status = 'picked_up', picked_up_at = now(), picked_up_by_person_id = brought_by_person_id,
         picked_up_by_user_account_id = checked_in_by_user_account_id, pickup_method = 'code' where id = k.id;
  select * into a from app.atend_automations where church_id = k.church_id and action_code = 'kids_retirada';
  select * into r from private.atend_dispatch_candidates(a) where ref = 'kr:' || k.id;
  if r.ref is null or r.pessoa <> k.brought_by_person_id then raise exception 'FALHOU T2: candidato da retirada'; end if;
  v_txt := private.atend_dispatch(k.church_id, a.action_code, r.pessoa, r.ref, r.vars, r.quando);
  if v_txt <> 'enfileirada' then raise exception 'FALHOU T2: %', v_txt; end if;
  select m.body into v_txt from app.atend_auto_sends s join app.atend_messages m on m.id = s.message_id where s.church_id = k.church_id and s.ref_key = 'kr:' || k.id;
  if v_txt is null or v_txt like '%{%' then raise exception 'FALHOU T2: texto %', v_txt; end if;
  v_res := v_res || ' T2=enfileirada [' || v_txt || ']';

  -- T3: não repete
  if private.atend_dispatch(k.church_id, a.action_code, r.pessoa, r.ref, r.vars, r.quando) <> 'ja_tratado' then raise exception 'FALHOU T3: repetiu'; end if;

  -- T4: os outros envios continuam com o limite; a retirada devolve o WhatsApp
  d := pg_get_functiondef('app.edge_atend_enqueue_auto'::regproc);
  if position('limite_pessoa' in d) = 0 or position('and v_n >= coalesce(s.auto_max_per_person_day' in d) = 0 then raise exception 'FALHOU T4: limite'; end if;
  if position('v39_kids_whatsapp(c.brought_by_person_id)' in pg_get_functiondef('app.v39_kids_checkout'::regproc)) = 0 then raise exception 'FALHOU T4: retirada'; end if;

  raise exception 'TESTE KIDS_15 CONCLUIDO (nada foi gravado): OK%', v_res;
end $t$;
