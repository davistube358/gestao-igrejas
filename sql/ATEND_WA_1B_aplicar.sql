-- ATEND_WA_1B_aplicar (06/12/2026): agenda da fila do Atendimento WhatsApp. Código idêntico ao testado em
-- sql/ATEND_WA_1B_teste_rollback.sql (P0–T6 passaram em 06/12/2026).
--   - instala pg_net (o ALERTA_1 também usa; "if not exists" serve aos dois);
--   - private.atend_cfg: endereço da Edge "atend" + chave publishable (pública por desenho). Começa DESLIGADO (ativo = false):
--     ligue só depois de publicar a Edge:  update private.atend_cfg set ativo = true;
--   - chave interna gerada no próprio banco e guardada só no Vault (atend_chave_interna); a Edge confere com
--     app.edge_atend_check_key (só service_role). O valor não aparece em arquivo, chat ou commit;
--   - pg_cron: v39-atend-fila (a cada minuto; só chama a Edge se houver mensagem para sair em canal conectado)
--     e v39-atend-retencao (03:27, apaga o texto de conversas encerradas além do prazo da igreja).
-- Não altera nenhum job, tabela ou função existente. Reverter: sql/ATEND_WA_1B_reverter.sql.

begin;

do $a$
begin
  if to_regclass('app.atend_channels') is null then raise exception 'ATEND_WA_1B ABORTADO: falta aplicar a ATEND_WA_1'; end if;
  if to_regclass('private.atend_cfg') is not null then raise exception 'ATEND_WA_1B já está aplicado'; end if;
  if exists (select 1 from cron.job where jobname in ('v39-atend-fila', 'v39-atend-retencao')) then raise exception 'ATEND_WA_1B: jobs já existem'; end if;
  if exists (select 1 from vault.secrets where name = 'atend_chave_interna') then raise exception 'ATEND_WA_1B: segredo já existe no Vault'; end if;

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

end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select exists (select 1 from pg_extension where extname = 'pg_net') as pg_net_instalado,
       (select not ativo from private.atend_cfg) as comeca_desligado,
       exists (select 1 from vault.secrets where name = 'atend_chave_interna') as chave_no_vault,
       not has_function_privilege('authenticated', 'app.edge_atend_check_key(text)', 'execute') as conferencia_fechada,
       (select count(*) from cron.job where jobname in ('v39-atend-fila', 'v39-atend-retencao')) = 2 as jobs_criados;
