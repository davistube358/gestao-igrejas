-- =====================================================================
-- MIN_PADRAO_1 · Funções do Kids como padrão em todos os ministérios · APLICAR
-- 22/12/2026 · pedido do Diogo (chat): tudo o que o Kids ganhou, menos cadastro, receber e entregar,
--   vale para todos os ministérios já criados e é padrão para os novos.
--   A. "acompanha os cultos" ligado por padrão e nos ministérios gerais que estavam desligados (não encerrados);
--   B. passar a escala para outro voluntário (quem recebe aceita, o líder autoriza);
--   C. resumo da escala com trocas; "minhas escalas" com os pedidos de troca;
--   D. WhatsApp não pede confirmação de escala já confirmada; e-mail e WhatsApp de avisos usam o título da escala.
-- Requer MIN_ESC_1, ESC_AUTO_2.
-- =====================================================================
begin;

-- MINPADRAO1-BODY-BEGIN
do $g$
begin
  if to_regclass('app.ministry_event_staff') is null then raise exception 'MIN_PADRAO_1 ABORTADO: MIN_ESC_1 nao aplicado.'; end if;
  if to_regclass('app.ministry_staff_transfers') is not null then raise exception 'MIN_PADRAO_1 ABORTADO: ja aplicado.'; end if;
end $g$;

-- troca um trecho da definição atual de uma função; aborta tudo se o trecho não existir
create function pg_temp.mp_patch(p_fn regproc, p_de text, p_para text) returns void language plpgsql as $x$
declare v text := pg_get_functiondef(p_fn);
begin
  if position(p_de in v) = 0 then raise exception 'MIN_PADRAO_1 ABORTADO: trecho nao encontrado em %: %', p_fn, p_de; end if;
  execute replace(v, p_de, p_para);
end $x$;

-- A. acompanha os cultos ----------------------------------------------------
alter table app.ministries alter column follows_church_services set default true;
select pg_temp.mp_patch('app.v39_min_save', $a$v_kind = 'kids');$a$, $b$true);$b$);
-- o backfill roda também sem usuário logado (editor do Supabase): usa o autor do culto
select pg_temp.mp_patch('private.v39_min_backfill', $a$app.current_user_account_id(), app.current_user_account_id(), m.id, e.id$a$,
  $b$coalesce(app.current_user_account_id(), e.created_by_user_account_id), coalesce(app.current_user_account_id(), e.created_by_user_account_id), m.id, e.id$b$);
do $a$
declare r record;
begin
  for r in update app.ministries set follows_church_services = true
            where not follows_church_services and status <> 'closed' returning id loop
    perform private.v39_min_backfill(r.id);
  end loop;
end $a$;

-- B. trocas de escala --------------------------------------------------------
create table app.ministry_staff_transfers (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  staff_id uuid not null references app.ministry_event_staff(id) on update restrict on delete restrict,
  from_person_id uuid not null references app.people(id) on update restrict on delete restrict,
  to_person_id uuid not null references app.people(id) on update restrict on delete restrict,
  status text not null default 'pending_target' check (status in ('pending_target','pending_leader','approved','rejected','cancelled')),
  reason text, requested_at timestamptz not null default now(), target_responded_at timestamptz, target_decline_reason text,
  leader_responded_at timestamptz, leader_user_account_id uuid references app.user_accounts(id), leader_reason text,
  new_staff_id uuid references app.ministry_event_staff(id), cancelled_at timestamptz,
  created_by_user_account_id uuid references app.user_accounts(id), updated_at timestamptz not null default now(),
  check (from_person_id <> to_person_id)
);
create unique index ministry_staff_transfers_open_uidx on app.ministry_staff_transfers (staff_id) where status in ('pending_target','pending_leader');
create index ministry_staff_transfers_to_idx on app.ministry_staff_transfers (to_person_id, status);
create trigger ministry_staff_transfers_set_updated_at before update on app.ministry_staff_transfers for each row execute function app.set_updated_at();
create trigger trg_v39_min_transfer_no_delete before delete on app.ministry_staff_transfers for each row execute function private.v39_min_esc_no_delete();
alter table app.ministry_staff_transfers enable row level security;
revoke all on app.ministry_staff_transfers from public, anon, authenticated;

create function private.v39_min_nome(p_person uuid) returns text language sql stable security definer
set search_path to 'pg_catalog', 'app' as $f$
  select coalesce(nullif(btrim(preferred_name), ''), full_name) from app.people where id = p_person $f$;

create function private.v39_min_tem_app(p_church uuid, p_person uuid) returns boolean language sql stable security definer
set search_path to 'pg_catalog', 'app' as $f$
  select exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = p_person and ua.status = 'active' and cua.church_id = p_church and cua.status = 'active') $f$;

create function app.v39_min_transfer_request(p_church_id uuid, p jsonb) returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; s app.ministry_event_staff; e app.church_events; t app.ministry_staff_transfers;
  v_para uuid := nullif(p->>'paraPessoaId', '')::uuid; v_min text;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into s from app.ministry_event_staff where id = nullif(p->>'staffId', '')::uuid and church_id = p_church_id and status = 'active' for update;
  if s.id is null then perform app.raise_domain_error('MIN_STAFF_NOT_FOUND', 'Escala nao encontrada'); end if;
  if s.person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So a propria pessoa passa a escala'); end if;
  select * into e from app.church_events where id = s.event_id;
  if e.status in ('completed','cancelled') or e.starts_at <= now() then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'Evento encerrado, cancelado ou ja iniciado'); end if;
  if v_para is null or v_para = v_pes or not private.v39_min_esc_na_equipe(s.ministry_id, v_para) or not private.v39_min_tem_app(p_church_id, v_para) then
    perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Quem recebe precisa estar na equipe e ter acesso ao app');
  end if;
  if exists (select 1 from app.ministry_event_staff x where x.event_id = e.id and x.person_id = v_para and x.status = 'active') then
    perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Esta pessoa ja esta na escala deste evento');
  end if;
  if exists (select 1 from app.ministry_staff_transfers where staff_id = s.id and status in ('pending_target','pending_leader')) then
    perform app.raise_domain_error('MIN_TRANSFER_PENDING', 'Ja existe uma troca em andamento para esta escala');
  end if;
  insert into app.ministry_staff_transfers (church_id, staff_id, from_person_id, to_person_id, reason, created_by_user_account_id)
  values (p_church_id, s.id, v_pes, v_para, left(nullif(btrim(p->>'motivo'), ''), 500), v_me) returning * into t;
  select name into v_min from app.ministries where id = s.ministry_id;
  perform private.v39_notify(p_church_id, v_para, 'min_transferencia', 'Pedido de troca de escala em ' || v_min,
            private.v39_min_nome(v_pes) || ' quer passar para você: ' || private.v39_min_esc_label(e) || ' (' || s.staff_role || '). Aceite ou recuse em "Minhas escalas".',
            'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id), 'high');
  perform private.v39_kids_audit(p_church_id, 'data_change', 'min_transfer_requested', 'ministry_staff_transfers', t.id, v_para, 'standard', t.reason, jsonb_build_object('staff_id', s.id));
  return jsonb_build_object('ok', true, 'id', t.id, 'status', t.status);
end $f$;

create function app.v39_min_transfer_respond(p_church_id uuid, p jsonb) returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_pes uuid; t app.ministry_staff_transfers; s app.ministry_event_staff; e app.church_events;
  v_aceita boolean := coalesce((nullif(p->>'aceita', ''))::boolean, false); v_motivo text := nullif(btrim(p->>'motivo'), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into t from app.ministry_staff_transfers where id = nullif(p->>'transferenciaId', '')::uuid and church_id = p_church_id for update;
  if t.id is null or t.status <> 'pending_target' then perform app.raise_domain_error('MIN_TRANSFER_NOT_FOUND', 'Troca nao encontrada ou ja respondida'); end if;
  if t.to_person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So quem recebe responde'); end if;
  if not v_aceita and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into s from app.ministry_event_staff where id = t.staff_id;
  select * into e from app.church_events where id = s.event_id;
  if v_aceita then
    if s.status <> 'active' or e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'A escala nao esta mais ativa'); end if;
    if not private.v39_min_esc_na_equipe(s.ministry_id, v_pes) then perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Voce nao esta mais na equipe'); end if;
    update app.ministry_staff_transfers set status = 'pending_leader', target_responded_at = now() where id = t.id;
    perform private.v39_kids_notify_leaders(p_church_id, s.ministry_id, 'min_transferencia_autorizar', 'Troca de escala para autorizar',
              private.v39_min_nome(t.from_person_id) || ' → ' || private.v39_min_nome(t.to_person_id) || ': ' || private.v39_min_esc_label(e) || ' (' || s.staff_role || ').',
              'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  else
    update app.ministry_staff_transfers set status = 'rejected', target_responded_at = now(), target_decline_reason = left(v_motivo, 500) where id = t.id;
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_recusada', 'Troca de escala recusada',
              private.v39_min_nome(t.to_person_id) || ' não pode assumir ' || private.v39_min_esc_label(e) || '. Motivo: ' || v_motivo,
              'ministry_staff_transfers', t.id, jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id));
  end if;
  perform private.v39_kids_audit(p_church_id, 'status_change', case when v_aceita then 'min_transfer_target_accepted' else 'min_transfer_target_declined' end,
            'ministry_staff_transfers', t.id, v_pes, 'standard', v_motivo, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', t.id, 'status', case when v_aceita then 'pending_leader' else 'rejected' end);
end $f$;

create function app.v39_min_transfer_decide(p_church_id uuid, p jsonb) returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_me uuid := app.current_user_account_id(); t app.ministry_staff_transfers; s app.ministry_event_staff; s2 app.ministry_event_staff; e app.church_events;
  v_aprova boolean := coalesce((nullif(p->>'aprova', ''))::boolean, false); v_motivo text := nullif(btrim(p->>'motivo'), ''); v_rot text; v_meta jsonb;
begin
  select * into t from app.ministry_staff_transfers where id = nullif(p->>'transferenciaId', '')::uuid and church_id = p_church_id for update;
  if t.id is null then perform app.raise_domain_error('MIN_TRANSFER_NOT_FOUND', 'Troca nao encontrada'); end if;
  select * into s from app.ministry_event_staff where id = t.staff_id;
  perform private.v39_min_esc_need(p_church_id, s.ministry_id, 'leader');
  if t.status <> 'pending_leader' then perform app.raise_domain_error('MIN_TRANSFER_NOT_READY', 'A troca ainda nao foi aceita (ou ja foi decidida)'); end if;
  if not v_aprova and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into e from app.church_events where id = s.event_id;
  v_rot := private.v39_min_esc_label(e) || ' (' || s.staff_role || ')';
  v_meta := jsonb_build_object('event_id', e.id, 'ministry_id', s.ministry_id);
  if v_aprova then
    if s.status <> 'active' or e.status in ('completed','cancelled') then perform app.raise_domain_error('MIN_EVENT_CLOSED', 'A escala nao esta mais ativa'); end if;
    if not private.v39_min_esc_na_equipe(s.ministry_id, t.to_person_id) or not private.v39_min_tem_app(p_church_id, t.to_person_id) then
      perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Quem recebe saiu da equipe ou perdeu o acesso');
    end if;
    if exists (select 1 from app.ministry_event_staff x where x.event_id = e.id and x.person_id = t.to_person_id and x.status = 'active') then
      perform app.raise_domain_error('MIN_TRANSFER_TARGET_INVALID', 'Esta pessoa ja esta na escala deste evento');
    end if;
    -- primeiro fecha a troca: o gatilho de saída da escala cancela só as que ainda estiverem abertas
    insert into app.ministry_event_staff (church_id, ministry_id, event_id, person_id, function_id, staff_role, response_status, responded_at, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, s.ministry_id, e.id, t.to_person_id, s.function_id, s.staff_role, 'confirmed', now(), v_me, v_me) returning * into s2;
    update app.ministry_staff_transfers set status = 'approved', leader_responded_at = now(), leader_user_account_id = v_me, leader_reason = left(v_motivo, 500), new_staff_id = s2.id where id = t.id;
    update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = left('Passada para ' || private.v39_min_nome(t.to_person_id), 500), updated_by_user_account_id = v_me where id = s.id;
    perform private.v39_notify(p_church_id, t.to_person_id, 'min_transferencia_aprovada', 'Escala assumida', 'O líder autorizou: agora você está em ' || v_rot || '.', 'ministry_event_staff', s2.id, v_meta);
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_aprovada', 'Troca de escala autorizada', 'Você saiu de ' || v_rot || '.', 'ministry_staff_transfers', t.id, v_meta);
  else
    update app.ministry_staff_transfers set status = 'rejected', leader_responded_at = now(), leader_user_account_id = v_me, leader_reason = left(v_motivo, 500) where id = t.id;
    perform private.v39_notify(p_church_id, t.from_person_id, 'min_transferencia_recusada', 'Troca de escala não autorizada', v_rot || ': o líder não autorizou. Motivo: ' || v_motivo, 'ministry_staff_transfers', t.id, v_meta);
    perform private.v39_notify(p_church_id, t.to_person_id, 'min_transferencia_recusada', 'Troca de escala não autorizada', v_rot || ': o líder não autorizou. Motivo: ' || v_motivo, 'ministry_staff_transfers', t.id, v_meta);
  end if;
  perform private.v39_kids_audit(p_church_id, 'approval', case when v_aprova then 'min_transfer_approved' else 'min_transfer_rejected' end,
            'ministry_staff_transfers', t.id, t.to_person_id, 'standard', v_motivo, jsonb_build_object('new_staff_id', s2.id));
  return jsonb_build_object('ok', true, 'id', t.id, 'status', case when v_aprova then 'approved' else 'rejected' end);
end $f$;

create function app.v39_min_transfer_cancel(p_church_id uuid, p jsonb) returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id(); v_pes uuid; t app.ministry_staff_transfers;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  select * into t from app.ministry_staff_transfers where id = nullif(p->>'transferenciaId', '')::uuid and church_id = p_church_id for update;
  if t.id is null or t.status not in ('pending_target','pending_leader') then perform app.raise_domain_error('MIN_TRANSFER_NOT_FOUND', 'Troca nao encontrada ou ja decidida'); end if;
  if t.from_person_id is distinct from v_pes then perform app.raise_domain_error('PERMISSION_DENIED', 'So quem pediu cancela'); end if;
  update app.ministry_staff_transfers set status = 'cancelled', cancelled_at = now() where id = t.id;
  perform private.v39_notify(p_church_id, t.to_person_id, 'min_transferencia_cancelada', 'Pedido de troca cancelado', 'O pedido de troca de escala foi cancelado por quem pediu.', 'ministry_staff_transfers', t.id, '{}'::jsonb);
  perform private.v39_kids_audit(p_church_id, 'cancellation', 'min_transfer_cancelled', 'ministry_staff_transfers', t.id, v_pes, 'standard', null, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', t.id, 'status', 'cancelled');
end $f$;

-- escala retirada (líder, saída da equipe): encerra o pedido de troca aberto
create function private.v39_min_transfer_on_removed() returns trigger language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  if new.status = 'removed' and old.status <> 'removed' then
    update app.ministry_staff_transfers set status = 'cancelled', cancelled_at = now() where staff_id = new.id and status in ('pending_target','pending_leader');
  end if;
  return new;
end $f$;
create trigger trg_v39_min_transfer_on_removed after update of status on app.ministry_event_staff for each row execute function private.v39_min_transfer_on_removed();

-- C. minhas escalas + resumo --------------------------------------------------
create or replace function app.v39_min_my_schedule(p_church_id uuid) returns jsonb language plpgsql stable security definer
set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id(); v_pes uuid;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  v_pes := private.v39_min_esc_me();
  return jsonb_build_object(
    'escalas', coalesce((
      select jsonb_agg(jsonb_build_object('staffId', s.id, 'ministerioId', m.id, 'ministerio', m.name, 'eventoId', e.id, 'evento', e.name, 'inicio', e.starts_at, 'fim', e.ends_at,
                                          'local', e.location_text, 'funcao', s.staff_role, 'resposta', s.response_status, 'motivoRecusa', s.decline_reason,
                                          'transferencia', (select jsonb_build_object('id', t.id, 'status', t.status, 'para', private.v39_min_nome(t.to_person_id))
                                                              from app.ministry_staff_transfers t where t.staff_id = s.id and t.status in ('pending_target','pending_leader'))) order by e.starts_at)
        from app.ministry_event_staff s join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where s.church_id = p_church_id and s.person_id = v_pes and s.status = 'active' and e.status not in ('cancelled')
         and e.starts_at > now() - interval '12 hours' and e.starts_at < now() + interval '60 days'), '[]'::jsonb),
    'paraMim', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'motivo', t.reason, 'ministerio', m.name, 'ministerioId', m.id,
                                          'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.to_person_id = v_pes and t.status = 'pending_target' and e.status not in ('completed','cancelled') and e.starts_at > now()), '[]'::jsonb),
    'autorizar', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'de', private.v39_min_nome(t.from_person_id), 'para', private.v39_min_nome(t.to_person_id), 'motivo', t.reason,
                                          'ministerio', m.name, 'ministerioId', m.id, 'evento', e.name, 'inicio', e.starts_at, 'funcao', s.staff_role) order by e.starts_at)
        from app.ministry_staff_transfers t join app.ministry_event_staff s on s.id = t.staff_id join app.church_events e on e.id = s.event_id join app.ministries m on m.id = s.ministry_id
       where t.church_id = p_church_id and t.status = 'pending_leader' and e.status not in ('completed','cancelled') and e.starts_at > now()
         and private.v39_min_role(p_church_id, m.id) in ('admin','leader')), '[]'::jsonb));
end $f$;

select pg_temp.mp_patch('app.v39_min_schedule_summary', $a$'euEscalado', x.eu,$a$,
  $b$'euEscalado', x.eu, 'trocas', (select count(*) from app.ministry_staff_transfers t join app.ministry_event_staff s2 on s2.id = t.staff_id where s2.event_id = e.id and s2.status = 'active' and t.status in ('pending_target','pending_leader')),$b$);

-- D. avisos --------------------------------------------------------------------
select pg_temp.mp_patch('private.esc_notify_wa', $a$new.status = 'active' and e.starts_at > now()$a$, $b$new.status = 'active' and new.response_status = 'pending' and e.starts_at > now()$b$);
do $a$
declare r record; v text;
begin
  for r in select p.oid, pg_get_functiondef(p.oid) def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('app','private','public') and p.prokind = 'f' and p.prosrc like '%^(lar_de_vida|kids_escala)%' loop
    execute replace(r.def, '^(lar_de_vida|kids_escala)', '^(lar_de_vida|kids_escala|min_escala|min_transferencia)');
  end loop;
end $a$;

-- E. grants ----------------------------------------------------------------
revoke all on function private.v39_min_nome(uuid) from public;
revoke all on function private.v39_min_tem_app(uuid, uuid) from public;
revoke all on function private.v39_min_transfer_on_removed() from public;
revoke all on function app.v39_min_transfer_request(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_transfer_respond(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_transfer_decide(uuid, jsonb) from public, anon;
revoke all on function app.v39_min_transfer_cancel(uuid, jsonb) from public, anon;
grant execute on function app.v39_min_transfer_request(uuid, jsonb) to authenticated;
grant execute on function app.v39_min_transfer_respond(uuid, jsonb) to authenticated;
grant execute on function app.v39_min_transfer_decide(uuid, jsonb) to authenticated;
grant execute on function app.v39_min_transfer_cancel(uuid, jsonb) to authenticated;
-- MINPADRAO1-BODY-END

commit;
