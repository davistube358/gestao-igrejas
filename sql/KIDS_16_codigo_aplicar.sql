-- KIDS_16_aplicar: código de retirada na mensagem automática de entrada. Rode só depois do teste. Corpo idêntico ao do teste.
begin;
do $a$
declare d text; de text;
begin
  if exists (select 1 from app.atend_automation_catalog where code = 'kids_lembrete' and 'codigo' = any (variables)) then raise exception 'KIDS_16 já está aplicado'; end if;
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
end $a$;
commit;
