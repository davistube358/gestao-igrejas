-- MIN_PADRAO_1 · TESTE com rollback (gerado; nada é gravado)
begin;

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

do $t$
declare v_ch uuid := gen_random_uuid(); v_au_l uuid := gen_random_uuid(); v_au_a uuid := gen_random_uuid(); v_au_b uuid := gen_random_uuid(); v_au_c uuid := gen_random_uuid();
  v_p_l uuid; v_p_a uuid; v_p_b uuid; v_p_c uuid; v_ua uuid; v_min uuid; v_ev uuid; v_culto uuid; v_st uuid; v_tr uuid; v_txt text; r jsonb; v_res text := ''; v_n int;
begin
  create function pg_temp.me_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p::text, true) $x$;
  create function pg_temp.me_q(p_sql text) returns jsonb language plpgsql as $x$
    declare v jsonb; begin execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return v; end $x$;
  create function pg_temp.me_err(p_sql text) returns text language plpgsql as $x$
    declare v jsonb; begin
      execute 'set local role authenticated'; execute 'select to_jsonb((' || p_sql || '))' into v; execute 'reset role'; return 'SEM ERRO';
    exception when others then execute 'reset role'; return sqlerrm; end $x$;
  create function pg_temp.me_user(p_ch uuid, p_au uuid, p_nome text, p_user text, out o_pessoa uuid) language plpgsql as $x$
    declare v_ua uuid; v_cua uuid; v_prof uuid; begin
      insert into auth.users (id, email) values (p_au, p_user || '@teste.invalid');
      insert into app.people (full_name) values (p_nome) returning id into o_pessoa;
      insert into app.church_people (church_id, person_id, status) values (p_ch, o_pessoa, 'active');
      insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (p_au, o_pessoa, 'active', now(), p_user) returning id into v_ua;
      insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (p_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
      select id into v_prof from app.access_profiles where code = 'disciple';
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_cua, v_prof, true, now() - interval '1 day');
    end $x$;
  create function pg_temp.me_avisos(p uuid, p_tipo text) returns integer language sql as $x$
    select count(*)::int from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id where ua.person_id = p and n.notification_type = p_tipo $x$;

  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste MIN_PADRAO', 'teste-minpad-' || left(v_ch::text, 8), 'America/Sao_Paulo');
  v_p_l := (select o_pessoa from pg_temp.me_user(v_ch, v_au_l, 'MP Lider', 'mpl'));
  v_p_a := (select o_pessoa from pg_temp.me_user(v_ch, v_au_a, 'MP Membro A', 'mpa'));
  v_p_b := (select o_pessoa from pg_temp.me_user(v_ch, v_au_b, 'MP Membro B', 'mpb'));
  v_p_c := (select o_pessoa from pg_temp.me_user(v_ch, v_au_c, 'MP Fora', 'mpc'));
  select id into v_ua from app.user_accounts where person_id = v_p_l;
  insert into app.church_events (church_id, name, event_type, starts_at, status, visibility, created_by_user_account_id)
    values (v_ch, 'Culto Teste', 'Culto', now() + interval '3 days', 'planned', 'church', v_ua) returning id into v_culto;

  -- T1 ministério novo nasce acompanhando os cultos
  insert into app.ministries (church_id, name, status, kind, leader_person_id, created_by_user_account_id) values (v_ch, 'Louvor Teste', 'active', 'general', v_p_l, v_ua) returning id into v_min;
  if not (select follows_church_services from app.ministries where id = v_min) then raise exception 'T1 falhou'; end if;
  insert into app.ministry_memberships (church_id, ministry_id, person_id, membership_type, status, approved_at, approved_by_user_account_id) values
    (v_ch, v_min, v_p_a, 'volunteer', 'active', now(), v_ua), (v_ch, v_min, v_p_b, 'volunteer', 'active', now(), v_ua);
  insert into app.church_events (church_id, name, event_type, starts_at, status, ministry_id, visibility, created_by_user_account_id)
    values (v_ch, 'Ensaio Teste', 'ministry', now() + interval '5 days', 'planned', v_min, 'church', v_ua) returning id into v_ev;
  v_res := v_res || 'T1 ok; ';

  -- T2 A é escalado e pede troca para B; alvo de fora e troca repetida são recusados
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', jsonb_build_array(jsonb_build_object('pessoaId', v_p_a)))));
  select id into v_st from app.ministry_event_staff where event_id = v_ev and person_id = v_p_a;
  perform pg_temp.me_as(v_au_b);
  v_txt := pg_temp.me_err(format('app.v39_min_transfer_request(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_st, 'paraPessoaId', v_p_a)));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T2a: (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_a);
  v_txt := pg_temp.me_err(format('app.v39_min_transfer_request(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_st, 'paraPessoaId', v_p_c)));
  if v_txt <> 'MIN_TRANSFER_TARGET_INVALID' then raise exception 'T2b: (%)', v_txt; end if;
  r := pg_temp.me_q(format('app.v39_min_transfer_request(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_st, 'paraPessoaId', v_p_b, 'motivo', 'Viagem')));
  v_tr := (r->>'id')::uuid;
  v_txt := pg_temp.me_err(format('app.v39_min_transfer_request(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_st, 'paraPessoaId', v_p_b)));
  if v_txt <> 'MIN_TRANSFER_PENDING' then raise exception 'T2c: (%)', v_txt; end if;
  if pg_temp.me_avisos(v_p_b, 'min_transferencia') <> 1 then raise exception 'T2d sem aviso'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 líder não decide antes do aceite; B aceita; A não autoriza; líder vê em "autorizar" e no resumo
  perform pg_temp.me_as(v_au_l);
  v_txt := pg_temp.me_err(format('app.v39_min_transfer_decide(%L, %L::jsonb)', v_ch, jsonb_build_object('transferenciaId', v_tr, 'aprova', true)));
  if v_txt <> 'MIN_TRANSFER_NOT_READY' then raise exception 'T3a: (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_b);
  r := pg_temp.me_q(format('app.v39_min_my_schedule(%L)', v_ch));
  if jsonb_array_length(r->'paraMim') <> 1 then raise exception 'T3b: %', r; end if;
  r := pg_temp.me_q(format('app.v39_min_transfer_respond(%L, %L::jsonb)', v_ch, jsonb_build_object('transferenciaId', v_tr, 'aceita', true)));
  perform pg_temp.me_as(v_au_a);
  v_txt := pg_temp.me_err(format('app.v39_min_transfer_decide(%L, %L::jsonb)', v_ch, jsonb_build_object('transferenciaId', v_tr, 'aprova', true)));
  if v_txt <> 'PERMISSION_DENIED' then raise exception 'T3c: (%)', v_txt; end if;
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_my_schedule(%L)', v_ch));
  if jsonb_array_length(r->'autorizar') <> 1 then raise exception 'T3d: %', r; end if;
  r := pg_temp.me_q(format('app.v39_min_schedule_summary(%L, %L)', v_ch, v_min));
  if (r->0->>'trocas')::int <> 1 then raise exception 'T3e: %', r; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 autorizado: A sai, B entra confirmado com a mesma função
  r := pg_temp.me_q(format('app.v39_min_transfer_decide(%L, %L::jsonb)', v_ch, jsonb_build_object('transferenciaId', v_tr, 'aprova', true)));
  if (select status from app.ministry_event_staff where id = v_st) <> 'removed' then raise exception 'T4a'; end if;
  if not exists (select 1 from app.ministry_event_staff where event_id = v_ev and person_id = v_p_b and status = 'active' and response_status = 'confirmed') then raise exception 'T4b'; end if;
  if (select status from app.ministry_staff_transfers where id = v_tr) <> 'approved' then raise exception 'T4c'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 pedido aberto é cancelado quando o líder retira a pessoa da escala
  select id into v_st from app.ministry_event_staff where event_id = v_ev and person_id = v_p_b and status = 'active';
  perform pg_temp.me_as(v_au_b);
  r := pg_temp.me_q(format('app.v39_min_transfer_request(%L, %L::jsonb)', v_ch, jsonb_build_object('staffId', v_st, 'paraPessoaId', v_p_a)));
  v_tr := (r->>'id')::uuid;
  perform pg_temp.me_as(v_au_l);
  r := pg_temp.me_q(format('app.v39_min_event_staff_set(%L, %L::jsonb)', v_ch, jsonb_build_object('ministerioId', v_min, 'eventoId', v_ev, 'equipe', '[]'::jsonb)));
  if (select status from app.ministry_staff_transfers where id = v_tr) <> 'cancelled' then raise exception 'T5'; end if;
  v_res := v_res || 'T5 ok; ';

  select count(*) into v_n from app.ministries where status <> 'closed' and not follows_church_services and church_id <> v_ch;
  if v_n <> 0 then raise exception 'T6: % ministerios sem acompanhar cultos', v_n; end if;
  select count(*) into v_n from pg_proc where prosrc like '%min_escala|min_transferencia%';
  v_res := v_res || 'T6 ok; titulos em ' || v_n || ' funcao(oes); eventos filhos criados agora: ' ||
    (select count(*) from app.church_events where parent_event_id is not null and created_at >= now() and church_id <> v_ch);
  raise exception 'TESTE MIN_PADRAO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
