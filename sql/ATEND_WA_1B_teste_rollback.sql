-- ATEND_WA_1B_teste_rollback: agenda da fila do Atendimento WhatsApp (pg_net + pg_cron + chave interna no Vault).
-- Testa dentro de uma transação e desfaz tudo (o pg_net só envia depois do commit: nada sai daqui).
--   P0  ATEND_WA_1 aplicado; 1B ainda não;
--   T1  chave interna: certa = true; errada/vazia = false; usuário comum não chama a conferência;
--   T2  tick desligado (Edge ainda não publicada) não chama nada;
--   T3  tick ligado sem trabalho não chama a Edge;
--   T4  tick ligado com mensagem pendente em canal conectado chama a Edge (1 pedido no pg_net);
--   T5  canal desconectado: não chama;
--   T6  jobs do cron criados (fila a cada minuto; retenção diária) e nenhum job existente mudou.
-- Resultado esperado: ERROR: P0001: TESTE ATEND_WA_1B CONCLUIDO (nada foi gravado): P0 ... T6
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';   -- Viver Church Matão
  v_k uuid; v_ct uuid; v_cv uuid; v_key text; v_r text; v_res text := ''; v_jobs0 text; v_n0 bigint; v_au text;
begin
  -- ============================================================ P0
  if to_regclass('app.atend_channels') is null then raise exception 'TESTE ATEND_WA_1B: falta aplicar a ATEND_WA_1'; end if;
  if to_regclass('private.atend_cfg') is not null then raise exception 'ATEND_WA_1B já está aplicado'; end if;
  if exists (select 1 from app.atend_channels) then raise exception 'TESTE ATEND_WA_1B: já existe canal real (o teste cria um de mentira)'; end if;
  select string_agg(jobname || '|' || schedule || '|' || command, ';' order by jobname) into v_jobs0 from cron.job;
  select au into v_au from (select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
                             where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null limit 1) x;
  v_res := 'P0 ok; ';

  -- ============================================================ ESTRUTURA (o que seria o _aplicar)
  create extension if not exists pg_net;

  create table private.atend_cfg (
    id boolean primary key default true check (id),
    ativo boolean not null default false,                       -- liga só depois de publicar a Edge "atend"
    edge_url text not null check (edge_url ~ '^https://'),
    edge_key text not null,                                     -- chave publishable (pública por desenho, a mesma do config.js)
    ultimo_tick timestamptz, ultima_chamada timestamptz, chamadas_hoje integer not null default 0, dia date);
  alter table private.atend_cfg enable row level security;
  revoke all on private.atend_cfg from public, anon, authenticated;
  insert into private.atend_cfg (edge_url, edge_key)
  values ('https://kybrwsxvdbwjtwakczyj.supabase.co/functions/v1/atend', 'sb_publishable_eYAiKCusJIf-mBLiXflj1w_lQw6ALW1');

  -- chave interna: gerada aqui, fica só no Vault; a Edge confere pela RPC (o valor nunca sai do banco por outro caminho)
  perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'atend_chave_interna',
                              'ATEND_WA_1B: chave que o pg_cron manda para a Edge atend');

  create function app.edge_atend_check_key(p_key text) returns boolean
  language sql stable security definer set search_path to 'pg_catalog' as $f$
    select coalesce(length(p_key) >= 32 and p_key = (select decrypted_secret from vault.decrypted_secrets where name = 'atend_chave_interna' limit 1), false)
  $f$;
  revoke all on function app.edge_atend_check_key(text) from public, anon, authenticated;
  grant execute on function app.edge_atend_check_key(text) to service_role;

  -- a cada minuto: só chama a Edge se houver mensagem para sair em canal conectado (sem chamada à toa)
  create function private.atend_tick() returns text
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

  perform cron.schedule('v39-atend-fila', '* * * * *', 'select private.atend_tick()');
  perform cron.schedule('v39-atend-retencao', '27 3 * * *', 'select private.atend_retention_run()');

  -- ============================================================ T1 chave interna
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'atend_chave_interna';
  if v_key is null or length(v_key) <> 64 then raise exception 'FALHOU T1: chave não gerada'; end if;
  if not app.edge_atend_check_key(v_key) then raise exception 'FALHOU T1: chave certa recusada'; end if;
  if app.edge_atend_check_key('x' || v_key) or app.edge_atend_check_key('') or app.edge_atend_check_key(null) then raise exception 'FALHOU T1: chave errada aceita'; end if;
  if has_function_privilege('authenticated', 'app.edge_atend_check_key(text)', 'execute')
     or has_function_privilege('anon', 'app.edge_atend_check_key(text)', 'execute') then
    raise exception 'FALHOU T1: usuário comum chama a conferência';
  end if;
  v_res := v_res || 'T1 chave no Vault, conferência só service_role; ';

  -- ============================================================ T2 a T5 tick
  if private.atend_tick() <> 'desligado' then raise exception 'FALHOU T2'; end if;
  update private.atend_cfg set ativo = true where id;
  if private.atend_tick() <> 'sem_trabalho' then raise exception 'FALHOU T3'; end if;
  insert into app.atend_channels (church_id, provider, display_name, external_instance_id, connection_status,
                                  unofficial_terms_version, unofficial_terms_accepted_at)
  values (v_ch, 'zapster_qr', 'ZZ teste 1B', 'teste-1b', 'connected', 'v1', now()) returning id into v_k;
  insert into app.atend_contacts (church_id, phone_digits) values (v_ch, '5516000000777') returning id into v_ct;
  insert into app.atend_conversations (church_id, channel_id, contact_id, status) values (v_ch, v_k, v_ct, 'human') returning id into v_cv;
  insert into app.atend_messages (church_id, channel_id, conversation_id, direction, author, msg_type, body, delivery_status)
  values (v_ch, v_k, v_cv, 'out', 'system', 'text', 'teste', 'pending');
  select count(*) into v_n0 from net.http_request_queue;
  v_r := private.atend_tick();
  if v_r <> 'chamou' then raise exception 'FALHOU T4: %', v_r; end if;
  if (select count(*) from net.http_request_queue) <> v_n0 + 1 then raise exception 'FALHOU T4: pedido não entrou no pg_net'; end if;
  if (select chamadas_hoje from private.atend_cfg) <> 1 then raise exception 'FALHOU T4: contador'; end if;
  update app.atend_channels set connection_status = 'disconnected' where id = v_k;
  if private.atend_tick() <> 'sem_trabalho' then raise exception 'FALHOU T5: canal desconectado chamou'; end if;
  v_res := v_res || 'T2 desligado não chama; T3 sem trabalho não chama; T4 com mensagem chama a Edge; T5 desconectado não chama; ';

  -- ============================================================ T6 cron
  if (select count(*) from cron.job where jobname in ('v39-atend-fila', 'v39-atend-retencao')) <> 2 then raise exception 'FALHOU T6: jobs'; end if;
  if (select string_agg(jobname || '|' || schedule || '|' || command, ';' order by jobname) from cron.job
       where jobname not in ('v39-atend-fila', 'v39-atend-retencao')) is distinct from v_jobs0 then
    raise exception 'FALHOU T6: job existente mudou';
  end if;
  if private.atend_retention_run() is null then raise exception 'FALHOU T6: retenção'; end if;
  v_res := v_res || 'T6 jobs criados (fila 1 min, retenção 03:27), jobs existentes iguais';

  raise exception 'TESTE ATEND_WA_1B CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
