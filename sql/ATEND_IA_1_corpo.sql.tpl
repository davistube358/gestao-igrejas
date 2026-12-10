  -- ATEND_IA_1: chave da IA dos atendimentos.
  --   app.atend_ai_toggle liga/desliga a IA (ajustes da igreja + canais ativos, as duas chaves que a entrada confere).
  --   Desligar pede motivo e passa para a equipe as conversas que estavam com a IA (nada fica parado sem ninguém ver).
  --   A entrada de mensagem passa para a equipe a conversa que estava com a IA quando a IA está desligada.
  --   Salvar os ajustes com a IA desligada faz o mesmo; o canal novo nasce com a escolha já feita nos ajustes.

  -- conversas abertas com a IA vão para "aguardando equipe"
  create or replace function private.atend_ai_handoff(p_church_id uuid, p_reason text) returns integer
  language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare v_n integer;
  begin
    with m as (
      update app.atend_conversations
         set status = 'waiting', waiting_team_since = coalesce(waiting_team_since, now()), ai_running_until = null, updated_at = now()
       where church_id = p_church_id and status = 'ai'
      returning id)
    select count(*) into v_n from m;
    if v_n > 0 then
      perform private.atend_log(p_church_id, 'settings', p_church_id, 'ai_handoff', p_reason, jsonb_build_object('conversas', v_n));
    end if;
    return v_n;
  end $f$;
  revoke all on function private.atend_ai_handoff(uuid, text) from public, anon, authenticated;

  create or replace function app.atend_ai_toggle(p_church_id uuid, p_on boolean, p_reason text default null) returns jsonb
  language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_motivo text := nullif(left(btrim(coalesce(p_reason, '')), 300), ''); v_n integer := 0;
  begin
    if p_on is null then perform app.raise_domain_error('INVALID_INPUT', 'Informe ligar ou desligar'); end if;
    if not p_on and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo para desligar a IA'); end if;
    insert into app.atend_settings (church_id) values (p_church_id) on conflict do nothing;
    update app.atend_settings set ai_enabled = p_on, updated_at = now(), updated_by_user_account_id = v_me where church_id = p_church_id;
    update app.atend_channels set ai_enabled = p_on, updated_at = now(), updated_by_user_account_id = v_me where church_id = p_church_id and is_active;
    if not p_on then v_n := private.atend_ai_handoff(p_church_id, v_motivo); end if;
    perform private.atend_log(p_church_id, 'settings', p_church_id, case when p_on then 'ai_on' else 'ai_off' end, v_motivo, jsonb_build_object('conversasParaEquipe', v_n));
    return app.atend_settings_get(p_church_id) || jsonb_build_object('iaLigada', p_on, 'conversasParaEquipe', v_n);
  end $f$;
  revoke all on function app.atend_ai_toggle(uuid, boolean, text) from public, anon;
  grant execute on function app.atend_ai_toggle(uuid, boolean, text) to authenticated;

@@SAVE@@

@@CREATE@@

@@INBOUND@@
