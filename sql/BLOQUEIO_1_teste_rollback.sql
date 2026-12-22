-- BLOQUEIO_1 · teste com rollback (gerado do aplicar). Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; u uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  r jsonb; l jsonb; g uuid; g2 uuid; bid uuid; n int; ok text := '';
begin
  execute $cmd$
create table app.church_calendar_blocks (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  starts_on date not null,
  ends_on date not null,
  reason text not null check (length(btrim(reason)) between 1 and 120),
  blocks_worship boolean not null default false,
  gc_scope text not null default 'none' check (gc_scope in ('none','all','selected')),
  gc_ids uuid[] not null default '{}',
  ministry_scope text not null default 'none' check (ministry_scope in ('none','all','selected')),
  ministry_ids uuid[] not null default '{}',
  status text not null default 'active' check (status in ('active','cancelled')),
  cancelled_at timestamptz,
  cancelled_by_user_account_id uuid references app.user_accounts(id),
  cancellation_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id),
  check (ends_on >= starts_on and ends_on - starts_on <= 366),
  check (blocks_worship or gc_scope <> 'none' or ministry_scope <> 'none')
)
  $cmd$;
  execute $cmd$
create index church_calendar_blocks_periodo_idx on app.church_calendar_blocks (church_id, starts_on, ends_on) where status = 'active'
  $cmd$;
  execute $cmd$
alter table app.church_calendar_blocks enable row level security;   -- sem policy: acesso só por RPC
  $cmd$;
  execute $cmd$
revoke all on app.church_calendar_blocks from public, anon, authenticated
  $cmd$;
  execute $cmd$
create function private.v39_bloqueio(p_church uuid, p_data date, p_gc uuid default null, p_min uuid default null)
returns text language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select b.reason from app.church_calendar_blocks b
   where b.church_id = p_church and b.status = 'active' and p_data between b.starts_on and b.ends_on
     and case when p_gc is not null then b.gc_scope = 'all' or (b.gc_scope = 'selected' and p_gc = any(b.gc_ids))
              when p_min is not null then b.ministry_scope = 'all' or (b.ministry_scope = 'selected' and p_min = any(b.ministry_ids))
              else b.blocks_worship end
   order by b.starts_on limit 1
$f$
  $cmd$;
  execute $cmd$
create function private.v39_gc_dias_bloqueados(p_church uuid, p_gc uuid, p_de date, p_ate date)
returns integer language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select count(*)::int from generate_series(p_de::timestamp, p_ate::timestamp, interval '1 day') d
   where private.v39_bloqueio(p_church, d::date, p_gc) is not null
$f$
  $cmd$;
  execute $cmd$
revoke all on function private.v39_bloqueio(uuid, date, uuid, uuid) from public, anon, authenticated
  $cmd$;
  execute $cmd$
revoke all on function private.v39_gc_dias_bloqueados(uuid, uuid, date, date) from public, anon, authenticated
  $cmd$;
  execute $cmd$
create function app.v39_block_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object(
    'podeGerir', coalesce(private.v39_pode(p_church_id, 'worship.create'), false),
    'itens', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'inicio', b.starts_on, 'fim', b.ends_on, 'motivo', b.reason,
                'cultos', b.blocks_worship, 'gcEscopo', b.gc_scope, 'gcIds', b.gc_ids, 'minEscopo', b.ministry_scope, 'minIds', b.ministry_ids) order by b.starts_on)
              from app.church_calendar_blocks b
             where b.church_id = p_church_id and b.status = 'active' and b.ends_on >= current_date - 400), '[]'::jsonb));
end $f$
  $cmd$;
  execute $cmd$
create function app.v39_block_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid;
  v_de date := nullif(p->>'inicio', '')::date; v_ate date := coalesce(nullif(p->>'fim', '')::date, nullif(p->>'inicio', '')::date);
  v_motivo text := nullif(btrim(p->>'motivo'), ''); v_cultos boolean := coalesce((p->>'cultos')::boolean, false);
  v_gce text := coalesce(nullif(p->>'gcEscopo', ''), 'none'); v_mine text := coalesce(nullif(p->>'minEscopo', ''), 'none');
  v_gcs uuid[] := '{}'; v_mins uuid[] := '{}'; b app.church_calendar_blocks; v_ev jsonb;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if not coalesce(private.v39_pode(p_church_id, 'worship.create'), false) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para bloquear a agenda'); end if;
  if v_de is null then perform app.raise_domain_error('BLOCK_DATE_REQUIRED', 'Informe a data de inicio'); end if;
  if v_ate < v_de or v_ate - v_de > 366 then perform app.raise_domain_error('BLOCK_PERIOD_INVALID', 'Periodo invalido (ate 1 ano)'); end if;
  if v_motivo is null or length(v_motivo) > 120 then perform app.raise_domain_error('BLOCK_REASON_REQUIRED', 'Informe o motivo (ate 120 caracteres)'); end if;
  if v_gce not in ('none','all','selected') or v_mine not in ('none','all','selected') then perform app.raise_domain_error('BLOCK_SCOPE_INVALID', 'Abrangencia invalida'); end if;
  if v_gce = 'selected' then
    select coalesce(array_agg(g.id), '{}') into v_gcs from app.growth_groups g
     where g.church_id = p_church_id and g.id in (select x::uuid from jsonb_array_elements_text(coalesce(p->'gcIds', '[]'::jsonb)) x);
    if cardinality(v_gcs) = 0 then perform app.raise_domain_error('BLOCK_SCOPE_EMPTY', 'Escolha pelo menos um GC'); end if;
  end if;
  if v_mine = 'selected' then
    select coalesce(array_agg(m.id), '{}') into v_mins from app.ministries m
     where m.church_id = p_church_id and m.id in (select x::uuid from jsonb_array_elements_text(coalesce(p->'minIds', '[]'::jsonb)) x);
    if cardinality(v_mins) = 0 then perform app.raise_domain_error('BLOCK_SCOPE_EMPTY', 'Escolha pelo menos um ministerio'); end if;
  end if;
  if not v_cultos and v_gce = 'none' and v_mine = 'none' then perform app.raise_domain_error('BLOCK_SCOPE_EMPTY', 'Escolha o que fica sem atividade'); end if;

  if v_id is null then
    insert into app.church_calendar_blocks (church_id, starts_on, ends_on, reason, blocks_worship, gc_scope, gc_ids, ministry_scope, ministry_ids, created_by_user_account_id, updated_by_user_account_id)
    values (p_church_id, v_de, v_ate, v_motivo, v_cultos, v_gce, v_gcs, v_mine, v_mins, v_me, v_me) returning * into b;
  else
    update app.church_calendar_blocks set starts_on = v_de, ends_on = v_ate, reason = v_motivo, blocks_worship = v_cultos, gc_scope = v_gce, gc_ids = v_gcs,
           ministry_scope = v_mine, ministry_ids = v_mins, updated_at = now(), updated_by_user_account_id = v_me
     where id = v_id and church_id = p_church_id and status = 'active' returning * into b;
    if b.id is null then perform app.raise_domain_error('BLOCK_NOT_FOUND', 'Bloqueio nao encontrado'); end if;
  end if;
  perform private.v39_audit_log(p_church_id, 'data_change', case when v_id is null then 'calendar_block_created' else 'calendar_block_updated' end, 'app', 'church_calendar_blocks', b.id::text,
                                null, 'standard', 'success', null, jsonb_build_object('inicio', b.starts_on, 'fim', b.ends_on, 'motivo', b.reason));

  -- eventos já marcados no período: não são alterados, só listados para a pessoa decidir
  select coalesce(jsonb_agg(jsonb_build_object('nome', x.nome, 'data', x.data) order by x.data), '[]'::jsonb) into v_ev from (
    select e.name nome, (e.starts_at at time zone private.v39_cal_tz(p_church_id))::date data
      from app.church_events e
     where e.church_id = p_church_id and e.status not in ('cancelled','completed')
       and (e.starts_at at time zone private.v39_cal_tz(p_church_id))::date between v_de and v_ate
       and private.v39_bloqueio(p_church_id, (e.starts_at at time zone private.v39_cal_tz(p_church_id))::date, null, e.ministry_id) is not null
    union all
    select coalesce(nullif(m.title, ''), nullif(m.theme, ''), 'Encontro do GC'), m.meeting_date
      from app.growth_group_meetings m
     where m.church_id = p_church_id and m.status not in ('cancelled','completed') and m.meeting_date between v_de and v_ate
       and private.v39_bloqueio(p_church_id, m.meeting_date, m.growth_group_id) is not null
    limit 30) x;
  return jsonb_build_object('ok', true, 'id', b.id, 'eventos', v_ev);
end $f$
  $cmd$;
  execute $cmd$
create function app.v39_block_cancel(p_church_id uuid, p_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := app.current_user_account_id(); v_motivo text := nullif(btrim(p_motivo), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if not coalesce(private.v39_pode(p_church_id, 'worship.create'), false) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para bloquear a agenda'); end if;
  if v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.church_calendar_blocks set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = left(v_motivo, 300),
         updated_at = now(), updated_by_user_account_id = v_me
   where id = p_id and church_id = p_church_id and status = 'active';
  if not found then perform app.raise_domain_error('BLOCK_NOT_FOUND', 'Bloqueio nao encontrado'); end if;
  perform private.v39_audit_log(p_church_id, 'data_change', 'calendar_block_cancelled', 'app', 'church_calendar_blocks', p_id::text, null, 'standard', 'success', left(v_motivo, 300), '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$
  $cmd$;
  execute $cmd$
revoke all on function app.v39_block_list(uuid) from public, anon
  $cmd$;
  execute $cmd$
revoke all on function app.v39_block_save(uuid, jsonb) from public, anon
  $cmd$;
  execute $cmd$
revoke all on function app.v39_block_cancel(uuid, uuid, text) from public, anon
  $cmd$;
  execute $cmd$
grant execute on function app.v39_block_list(uuid) to authenticated
  $cmd$;
  execute $cmd$
grant execute on function app.v39_block_save(uuid, jsonb) to authenticated
  $cmd$;
  execute $cmd$
grant execute on function app.v39_block_cancel(uuid, uuid, text) to authenticated
  $cmd$;
  execute $cmd$
do $m$
declare d text := pg_get_functiondef('private.v39_gc_falta_encaminhar(uuid)'::regprocedure);
        v text := 'v_dias := current_date - v_ref;';
begin
  if position(v in d) = 0 then raise exception 'BLOQUEIO_1: linha esperada nao encontrada em v39_gc_falta_encaminhar'; end if;
  execute replace(d, v, 'v_dias := current_date - v_ref - private.v39_gc_dias_bloqueados(v_f.church_id, v_f.growth_group_id, v_ref + 1, current_date);');
end $m$
  $cmd$;
  select id into g from app.growth_groups where church_id = c order by name limit 1;
  select id into g2 from app.growth_groups where church_id = c and id <> g order by name limit 1;
  perform set_config('request.jwt.claim.sub', u::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);

  -- T1 salvar só um GC
  r := app.v39_block_save(c, jsonb_build_object('inicio', current_date - 10, 'fim', current_date + 4, 'motivo', 'Recesso teste', 'gcEscopo', 'selected', 'gcIds', jsonb_build_array(g)));
  bid := (r->>'id')::uuid;
  if private.v39_bloqueio(c, current_date, g) is distinct from 'Recesso teste' then raise exception 'T1 gc bloqueado'; end if;
  if private.v39_bloqueio(c, current_date, g2) is not null then raise exception 'T1 outro gc livre'; end if;
  if private.v39_bloqueio(c, current_date) is not null then raise exception 'T1 cultos livres'; end if;
  ok := ok || 'T1 ';
  -- T2 dias descontados (sobreposição conta uma vez)
  perform app.v39_block_save(c, jsonb_build_object('inicio', current_date - 3, 'fim', current_date, 'motivo', 'Sobreposto', 'gcEscopo', 'all', 'cultos', true));
  n := private.v39_gc_dias_bloqueados(c, g, current_date - 29, current_date);
  if n <> 11 then raise exception 'T2 esperado 11, veio %', n; end if;
  if private.v39_bloqueio(c, current_date) is null then raise exception 'T2 cultos'; end if;
  ok := ok || 'T2 ';
  -- T3 listar
  l := app.v39_block_list(c);
  if jsonb_array_length(l->'itens') <> 2 or not (l->>'podeGerir')::boolean then raise exception 'T3 %', l; end if;
  ok := ok || 'T3 ';
  -- T4 negativos
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x')); raise exception 'T4a passou';
  exception when others then if sqlerrm = 'T4a passou' then raise; end if; end;
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'fim', current_date - 1, 'motivo', 'x', 'cultos', true)); raise exception 'T4b passou';
  exception when others then if sqlerrm = 'T4b passou' then raise; end if; end;
  begin perform app.v39_block_cancel(c, bid, ' '); raise exception 'T4c passou';
  exception when others then if sqlerrm = 'T4c passou' then raise; end if; end;
  begin perform app.v39_block_list(gen_random_uuid()); raise exception 'T4d passou';
  exception when others then if sqlerrm = 'T4d passou' then raise; end if; end;
  perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  perform set_config('request.jwt.claims', '{}', true);
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'cultos', true)); raise exception 'T4e passou';
  exception when others then if sqlerrm = 'T4e passou' then raise; end if; end;
  perform set_config('request.jwt.claim.sub', u::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  ok := ok || 'T4 ';
  -- T5 cancelar libera
  perform app.v39_block_cancel(c, bid, 'teste');
  if (select status from app.church_calendar_blocks where id = bid) <> 'cancelled' or private.v39_bloqueio(c, current_date - 8, g) is not null then raise exception 'T5'; end if;
  ok := ok || 'T5 ';
  -- T6 função de faltas alterada e executável
  if position('v39_gc_dias_bloqueados' in pg_get_functiondef('private.v39_gc_falta_encaminhar(uuid)'::regprocedure)) = 0 then raise exception 'T6'; end if;
  if private.v39_gc_falta_encaminhar(gen_random_uuid()) <> 'ignorado' then raise exception 'T6 exec'; end if;
  if has_table_privilege('authenticated', 'app.church_calendar_blocks', 'select') or has_function_privilege('anon', 'app.v39_block_list(uuid)', 'execute') then raise exception 'T6 grants'; end if;
  ok := ok || 'T6';
  raise exception 'TESTE BLOQUEIO_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
