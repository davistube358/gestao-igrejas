-- AGENDA_1_aplicar: pausar e retomar um envio (comunicado ou mensagem de evento) sem cancelar, para a agenda de envios.
-- Corpo idêntico ao do teste. Rode só depois do AGENDA_1_teste_rollback passar.
begin;
do $a$
begin
  if to_regprocedure('app.atend_queue_cancel_all(uuid,text)') is null then raise exception 'AGENDA_1: falta a ATEND_FILA_1'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name = 'paused_at') then raise exception 'AGENDA_1 já está aplicado'; end if;
end $a$;
-- ===== AGENDA_1 (corpo) =====
-- Pausar e retomar um envio (comunicado ou mensagem de evento) sem cancelar. Diferente da pausa geral do módulo.
-- Pausado: o disparo não enfileira mais ninguém e as mensagens já na fila ficam seguras (send_after = infinity, marcadas "pausado").
-- Retomar: volta ao estado de antes (agendado, enviando ou enviado com mensagens esperando) e solta as mensagens seguras.
alter table app.atend_broadcasts add column paused_at timestamptz, add column paused_from text,
  add column paused_by_user_account_id uuid references app.user_accounts(id);
alter table app.atend_broadcasts drop constraint atend_broadcasts_status_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_status_check check (status in ('scheduled','sending','sent','cancelled','paused'));
alter table app.atend_broadcasts add constraint atend_broadcasts_paused_check
  check (status <> 'paused' or (paused_at is not null and paused_from in ('scheduled','sending','sent')));

create function app.atend_broadcast_pause(p_church_id uuid, p_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; v_n integer;
  begin
    select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status not in ('scheduled','sending') and not (b.status = 'sent' and exists (select 1 from app.atend_messages x where x.church_id = p_church_id
         and x.direction = 'out' and x.delivery_status = 'pending' and x.metadata ->> 'comunicado' = b.id::text)) then
      perform app.raise_domain_error('BROADCAST_LOCKED', 'Este envio nao pode ser pausado (ja terminou, foi cancelado ou ja esta pausado)'); end if;
    update app.atend_broadcasts set status = 'paused', paused_at = now(), paused_from = b.status, paused_by_user_account_id = v_me,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
    update app.atend_messages set send_after = 'infinity', metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('pausado', true)
     where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text;
    get diagnostics v_n = row_count;
    perform private.atend_log(p_church_id, 'broadcast', b.id, 'paused', null, jsonb_build_object('de', b.status, 'seguradas', v_n));
    return jsonb_build_object('ok', true, 'seguradas', v_n);
  end $f$;

create function app.atend_broadcast_resume(p_church_id uuid, p_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; v_n integer;
  begin
    select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status <> 'paused' then perform app.raise_domain_error('BROADCAST_LOCKED', 'Este envio nao esta pausado'); end if;
    update app.atend_broadcasts set status = b.paused_from, paused_at = null, paused_from = null, paused_by_user_account_id = null,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id;
    update app.atend_messages set send_after = now() + make_interval(secs => floor(random() * 60)), metadata = metadata - 'pausado'
     where church_id = p_church_id and direction = 'out' and delivery_status = 'pending' and metadata ->> 'comunicado' = b.id::text and metadata ? 'pausado';
    get diagnostics v_n = row_count;
    perform private.atend_log(p_church_id, 'broadcast', b.id, 'resumed', null, jsonb_build_object('para', b.paused_from, 'soltas', v_n, 'pausadoEm', b.paused_at));
    return jsonb_build_object('ok', true, 'soltas', v_n, 'status', b.paused_from);
  end $f$;
revoke all on function app.atend_broadcast_pause(uuid, uuid), app.atend_broadcast_resume(uuid, uuid) from public, anon;
grant execute on function app.atend_broadcast_pause(uuid, uuid), app.atend_broadcast_resume(uuid, uuid) to authenticated;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'AGENDA_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

-- cancelar e "limpar a fila" também valem para envio pausado
select pg_temp.troca('app.atend_broadcast_cancel(uuid,uuid,text)'::regprocedure, array[
  'if b.status not in (''scheduled'',''sending'') and not', 'if b.status not in (''scheduled'',''sending'',''paused'') and not', '1']);
select pg_temp.troca('app.atend_queue_cancel_all(uuid,text)'::regprocedure, array[
  '(status in (''scheduled'',''sending'') or', '(status in (''scheduled'',''sending'',''paused'') or', '1']);
-- a lista mostra a pausa e conta quem ainda falta enfileirar
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''motivoCancelamento'', b.cancel_reason,', '''motivoCancelamento'', b.cancel_reason, ''pausadoEm'', b.paused_at, ''pausadoDe'', b.paused_from,', '1',
  'case when b.status in (''scheduled'',''sending'') then greatest', 'case when b.status in (''scheduled'',''sending'',''paused'') then greatest', '1']);
-- mensagem do evento com envio pausado: salvar não cria outro envio; desligar o envio programado cancela o pausado
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'elsif b.id is not null and b.status = ''sending'' then', 'elsif b.id is not null and b.status in (''sending'',''paused'') then', '1',
  'elsif b.id is not null and b.status in (''scheduled'',''sending'') then', 'elsif b.id is not null and b.status in (''scheduled'',''sending'',''paused'') then', '1']);

commit;

select to_regprocedure('app.atend_broadcast_pause(uuid,uuid)') is not null as pausar_ok,
       to_regprocedure('app.atend_broadcast_resume(uuid,uuid)') is not null as retomar_ok,
       position('pausadoEm' in pg_get_functiondef('app.atend_broadcast_list(uuid)'::regprocedure)) > 0 as lista_ok;
