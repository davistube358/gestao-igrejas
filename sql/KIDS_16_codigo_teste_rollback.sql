-- KIDS_16_teste_rollback: aplica o corpo, dá uma entrada como um usuário real, confere e desfaz tudo.
do $t$
declare d text; de text; k app.kids_checkins; v_uid uuid; v_r jsonb; v_body text; v_n integer;
begin
  -- ===== KIDS_16 · corpo: o código de retirada vai na mensagem automática de entrada =====
  -- 1) variável {codigo} e texto padrão novo (só troca o texto de quem ainda usa o padrão antigo)
  update app.atend_automation_catalog
     set variables = array['nome','crianca','hora','codigo'],
         default_template = 'Oi, {nome}! A entrada de {crianca} no Kids foi registrada às {hora}. Código de retirada: *{codigo}*. Apresente este código para retirar a criança.'
   where code = 'kids_lembrete';
  update app.atend_automations
     set template = 'Oi, {nome}! A entrada de {crianca} no Kids foi registrada às {hora}. Código de retirada: *{codigo}*. Apresente este código para retirar a criança.'
   where action_code = 'kids_lembrete' and template in ('Oi, {nome}! A entrada de {crianca} no Kids foi registrada às {hora}.', 'Oi, {nome}! Aviso do Kids.');

  -- 2) o código só existe no momento da entrada: a mensagem entra na fila ali (falha no envio não desfaz a entrada)
  d := pg_get_functiondef('app.v39_kids_checkin'::regproc);
  de := 'return private.v39_kids_checkin_json(c) || jsonb_build_object(';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_16: trecho da entrada mudou'; end if;
  execute replace(d, de, $x$begin
    if exists (select 1 from app.atend_automations where church_id = p_church_id and action_code = 'kids_lembrete' and mode = 'automatic') then
      perform private.atend_dispatch(p_church_id, 'kids_lembrete', v_by, 'kc:' || c.id, jsonb_build_object(
        'crianca', coalesce(nullif(btrim(pe.preferred_name), ''), split_part(pe.full_name, ' ', 1)),
        'hora', to_char(c.checked_in_at at time zone coalesce((select nullif(timezone, '') from app.churches where id = p_church_id), 'America/Sao_Paulo'), 'HH24:MI'),
        'codigo', v_cod), null);
    end if;
  exception when others then
    raise warning 'KIDS_16: aviso de entrada (%)', sqlerrm;
  end;
  $x$ || de);

  -- 3) se a mensagem só sair depois (número fora do ar, envio pausado), o código já não é conhecido
  d := pg_get_functiondef('private.atend_dispatch_candidates'::regproc);
  de := '''hora'', to_char(k.checked_in_at at time zone v_tz, ''HH24:MI''))';
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then raise exception 'KIDS_16: trecho dos candidatos mudou'; end if;
  execute replace(d, de, '''hora'', to_char(k.checked_in_at at time zone v_tz, ''HH24:MI''), ''codigo'', ''o da etiqueta'')');

  -- ===== teste: cancela a última entrada presente e dá entrada de novo =====
  select * into k from app.kids_checkins where status = 'present'
     and church_id in (select church_id from app.atend_automations where action_code = 'kids_lembrete' and mode = 'automatic') order by checked_in_at desc limit 1;
  if k.id is null then raise exception 'FALHOU T0: precisa de uma criança na sala numa igreja com o envio automático'; end if;
  select auth_user_id into v_uid from app.user_accounts where id = k.checked_in_by_user_account_id;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  update app.kids_checkins set status = 'cancelled', cancelled_at = now(), cancel_reason = 'teste', cancelled_by_user_account_id = k.checked_in_by_user_account_id where id = k.id;

  v_r := app.v39_kids_checkin(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'eventoId', k.event_id, 'criancaId', k.child_person_id, 'trazidoPorId', k.brought_by_person_id));
  select m.body into v_body from app.atend_auto_sends s join app.atend_messages m on m.id = s.message_id where s.church_id = k.church_id and s.ref_key = 'kc:' || (v_r->>'id');
  if v_body is null then raise exception 'FALHOU T1: a mensagem não entrou na fila'; end if;
  if position('*' || (v_r->>'codigo') || '*' in v_body) = 0 then raise exception 'FALHOU T1: sem o código: %', v_body; end if;
  select count(*) into v_n from private.atend_dispatch_candidates((select a from app.atend_automations a where a.church_id = k.church_id and a.action_code = 'kids_lembrete')) x
   where x.ref = 'kc:' || (v_r->>'id') and not exists (select 1 from app.atend_dispatch_facts f where f.church_id = k.church_id and f.action_code = 'kids_lembrete' and f.ref_key = x.ref);
  if v_n <> 0 then raise exception 'FALHOU T2: o disparo mandaria de novo'; end if;

  raise exception 'TESTE KIDS_16 CONCLUIDO (nada foi gravado): OK [%]', replace(v_body, v_r->>'codigo', '####');
end $t$;
