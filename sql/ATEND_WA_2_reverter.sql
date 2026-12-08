-- ATEND_WA_2_reverter (06/12/2026): desfaz a ATEND_WA_2 (envios por módulo com modo manual/automático/agendado e painel de Comunicados).
-- Não apaga dados de envio. Aborta se já houver comunicado criado, envio registrado ou ponto configurado com os códigos novos:
-- nesses casos a estrutura antiga não comporta o que já foi gravado.
-- Antes de reverter, desligue a fila (update private.atend_cfg set ativo = false).

begin;

do $r$
declare v_novos text[] := array['lv_convite_visita','lv_cheguei','kids_escala','treinamento_convite','evento_mensagem',
                                'inst_agendamento','inst_acesso_profissional','est_comprovante','comunicado_igreja'];
begin
  if to_regclass('app.atend_broadcasts') is null then raise exception 'ATEND_WA_2 não está aplicado'; end if;
  if exists (select 1 from app.atend_broadcasts) then
    raise exception 'ATEND_WA_2_reverter: já existem comunicados gravados; cancele-os e mantenha a ATEND_WA_2.'; end if;
  if exists (select 1 from app.atend_auto_sends where action_code = any (v_novos)) then
    raise exception 'ATEND_WA_2_reverter: já há envios registrados com os pontos novos.'; end if;
  if exists (select 1 from app.atend_automations where action_code = any (v_novos)) then
    raise exception 'ATEND_WA_2_reverter: há igreja com configuração gravada para os pontos novos.'; end if;

  -- agendador volta ao da ATEND_WA_1B
  create or replace function private.atend_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'extensions' as $f$
  declare c private.atend_cfg; v_key text;
  begin
    select * into c from private.atend_cfg where id for update;
    if not found or not c.ativo then return 'desligado'; end if;
    update private.atend_cfg set ultimo_tick = now(), dia = current_date,
           chamadas_hoje = case when dia = current_date then chamadas_hoje else 0 end where id;
    if not exists (select 1 from app.atend_messages m join app.atend_channels k on k.id = m.channel_id
                    where m.direction = 'out' and not m.is_internal and m.delivery_status = 'pending' and m.send_after <= now()
                      and k.is_active and k.connection_status = 'connected' and (k.next_send_at is null or k.next_send_at <= now())) then
      return 'sem_trabalho';
    end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'atend_chave_interna' limit 1;
    begin
      perform net.http_post(url := c.edge_url, body := jsonb_build_object('acao', 'processarFila'),
                            headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key,
                                                          'Authorization', 'Bearer ' || c.edge_key, 'x-atend-chave', v_key),
                            timeout_milliseconds := 25000);
    exception when others then
      raise warning 'ATEND_WA_1B: pg_net indisponivel (%)', sqlerrm;
      return 'erro_pg_net';
    end;
    update private.atend_cfg set ultima_chamada = now(), chamadas_hoje = chamadas_hoje + 1 where id;
    return 'chamou';
  end $f$;
  revoke all on function private.atend_tick() from public, anon, authenticated;

  -- funções novas
  drop function app.atend_broadcast_audiences(uuid);
  drop function app.atend_broadcast_preview(uuid, text, uuid);
  drop function app.atend_broadcast_list(uuid);
  drop function app.atend_broadcast_save(uuid, jsonb);
  drop function app.atend_broadcast_cancel(uuid, uuid, text);
  drop function private.atend_broadcast_run();
  drop function private.atend_broadcast_enqueue(app.atend_broadcasts, app.atend_channels, app.atend_settings, uuid);
  drop function private.atend_broadcast_check_audience(uuid, text, uuid);
  drop function private.atend_broadcast_people(uuid, text, uuid);
  drop function private.atend_person_phone(uuid);

  -- tabelas novas (vazias, conferido acima)
  drop table app.atend_broadcast_recipients;
  drop table app.atend_broadcasts;

  -- histórico volta a aceitar só os tipos da ATEND_WA_1 (nenhum 'broadcast' existe sem comunicado)
  alter table app.atend_history drop constraint atend_history_entity_type_check;
  alter table app.atend_history add constraint atend_history_entity_type_check
    check (entity_type in ('channel', 'contact', 'conversation', 'message', 'knowledge', 'settings', 'automation'));

  -- lista e gravação voltam às da ATEND_WA_1
  create or replace function app.atend_automations_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return coalesce((
      select jsonb_agg(jsonb_build_object('acao', c.code, 'nome', c.name, 'descricao', c.description, 'modulo', c.source_module,
               'ligada', coalesce(a.enabled, false), 'mensagem', coalesce(a.template, c.default_template),
               'frequencia', coalesce(a.frequency, c.default_frequency), 'antecedenciaHoras', coalesce(a.lead_hours, c.default_lead_hours),
               'intervaloMinimoHoras', coalesce(a.min_interval_hours, c.min_interval_hours), 'pisoIntervaloHoras', c.min_interval_hours,
               'enviadas30d', (select count(*) from app.atend_auto_sends s where s.church_id = p_church_id and s.action_code = c.code
                                 and s.created_at > now() - interval '30 days')) order by c.sort_order)
        from app.atend_automation_catalog c
        left join app.atend_automations a on a.church_id = p_church_id and a.action_code = c.code
       where c.is_active), '[]'::jsonb);
  end $f$;

  create or replace function app.atend_automation_save(p_church_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); c app.atend_automation_catalog; a app.atend_automations;
          v_freq text; v_int integer; v_lead integer; v_tpl text;
  begin
    select * into c from app.atend_automation_catalog where code = p ->> 'acao' and is_active;
    if not found then perform app.raise_domain_error('ACTION_NOT_FOUND', 'Acao nao encontrada'); end if;
    select * into a from app.atend_automations where church_id = p_church_id and action_code = c.code for update;
    v_freq := coalesce(nullif(p ->> 'frequencia', ''), a.frequency, c.default_frequency);
    v_int  := coalesce((p ->> 'intervaloMinimoHoras')::integer, a.min_interval_hours, c.min_interval_hours);
    v_lead := coalesce((p ->> 'antecedenciaHoras')::integer, a.lead_hours, c.default_lead_hours);
    v_tpl  := coalesce(nullif(btrim(p ->> 'mensagem'), ''), a.template, c.default_template);
    if v_freq not in ('once', 'daily', 'weekly', 'monthly') then perform app.raise_domain_error('FREQUENCY_INVALID', 'Frequencia invalida'); end if;
    if v_int < c.min_interval_hours then
      perform app.raise_domain_error('INTERVAL_TOO_SHORT', 'Intervalo minimo desta acao: ' || c.min_interval_hours || ' h (protege o numero contra bloqueio)');
    end if;
    if v_lead not between 0 and 336 then perform app.raise_domain_error('LEAD_INVALID', 'Antecedencia invalida'); end if;
    insert into app.atend_automations (church_id, action_code, enabled, template, frequency, lead_hours, min_interval_hours, updated_by_user_account_id)
    values (p_church_id, c.code, coalesce((p ->> 'ligada')::boolean, false), v_tpl, v_freq, v_lead, v_int, v_me)
    on conflict (church_id, action_code) do update set enabled = coalesce((p ->> 'ligada')::boolean, app.atend_automations.enabled),
       template = excluded.template, frequency = excluded.frequency, lead_hours = excluded.lead_hours,
       min_interval_hours = excluded.min_interval_hours, updated_at = now(), updated_by_user_account_id = v_me
    returning * into a;
    perform private.atend_log(p_church_id, 'automation', a.id, 'saved', null,
                              jsonb_build_object('acao', c.code, 'ligada', a.enabled, 'frequencia', a.frequency, 'intervalo_h', a.min_interval_hours));
    return jsonb_build_object('id', a.id, 'ligada', a.enabled);
  end $f$;
  revoke all on function app.atend_automations_list(uuid), app.atend_automation_save(uuid, jsonb) from public, anon;
  grant execute on function app.atend_automations_list(uuid), app.atend_automation_save(uuid, jsonb) to authenticated;

  -- colunas novas das configurações (o "ligada" de cada igreja é mantido)
  alter table app.atend_automations
    drop constraint atend_automations_mode_chk,
    drop constraint atend_automations_mode_enabled_chk,
    drop constraint atend_automations_hour_chk,
    drop column mode,
    drop column send_hour;

  -- pontos novos do catálogo (sem uso, conferido acima) e colunas novas
  delete from app.atend_automation_catalog where code = any (v_novos);
  alter table app.atend_automation_catalog
    drop constraint atend_catalog_modes_chk,
    drop constraint atend_catalog_default_mode_chk,
    drop constraint atend_catalog_trigger_chk,
    drop constraint atend_catalog_hour_chk,
    drop column modes_allowed,
    drop column default_mode,
    drop column trigger_kind,
    drop column manual_where,
    drop column default_send_hour,
    drop column listed;
end $r$;

commit;

select (select count(*) from app.atend_automation_catalog) = 9 as catalogo_9,
       to_regclass('app.atend_broadcasts') is null as sem_comunicados,
       position('broadcast' in pg_get_functiondef('private.atend_tick()'::regprocedure)) = 0 as tick_antigo;
