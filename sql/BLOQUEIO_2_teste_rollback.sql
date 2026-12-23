-- BLOQUEIO_2 · teste com rollback. Termina sempre em erro: nada é gravado.
do $t$
declare
  c uuid; u uuid; pid uuid; g uuid; g2 uuid; m uuid; m2 uuid; bid uuid; geral uuid; r jsonb; l jsonb; rec record; achou boolean := false; ok text := '';
begin
  execute $cmd$
create function private.v39_bloqueio_pode(p_church uuid, p_cultos boolean, p_gce text, p_gcs uuid[], p_mine text, p_mins uuid[])
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select coalesce(private.v39_pode(p_church, 'worship.create'), false) or (
    not p_cultos and p_gce <> 'all' and p_mine <> 'all' and (p_gce = 'selected' or p_mine = 'selected')
    and not exists (select 1 from unnest(p_gcs) g where p_gce = 'selected' and not coalesce(private.has_active_gc_membership(g, array['leader','co_leader']), false))
    and not exists (select 1 from unnest(p_mins) m where p_mine = 'selected' and coalesce(private.v39_min_role(p_church, m), '') not in ('leader','admin')))
$f$
  $cmd$;
  execute $cmd$
revoke all on function private.v39_bloqueio_pode(uuid, boolean, text, uuid[], text, uuid[]) from public, anon, authenticated
  $cmd$;
  execute $cmd$
create or replace function app.v39_block_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  return jsonb_build_object(
    'podeGerir', coalesce(private.v39_pode(p_church_id, 'worship.create'), false),
    'meusGcs', coalesce((select jsonb_agg(g.id) from app.growth_groups g where g.church_id = p_church_id
                  and private.has_active_gc_membership(g.id, array['leader','co_leader'])), '[]'::jsonb),
    'meusMins', coalesce((select jsonb_agg(m.id) from app.ministries m where m.church_id = p_church_id
                  and private.v39_min_role(p_church_id, m.id) in ('leader','admin')), '[]'::jsonb),
    'itens', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'inicio', b.starts_on, 'fim', b.ends_on, 'motivo', b.reason,
                'cultos', b.blocks_worship, 'gcEscopo', b.gc_scope, 'gcIds', b.gc_ids, 'minEscopo', b.ministry_scope, 'minIds', b.ministry_ids,
                'podeEditar', private.v39_bloqueio_pode(p_church_id, b.blocks_worship, b.gc_scope, b.gc_ids, b.ministry_scope, b.ministry_ids)) order by b.starts_on)
              from app.church_calendar_blocks b
             where b.church_id = p_church_id and b.status = 'active' and b.ends_on >= current_date - 400), '[]'::jsonb));
end $f$
  $cmd$;
  execute $cmd$
create or replace function app.v39_block_save(p_church_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare
  v_me uuid := app.current_user_account_id(); v_id uuid := nullif(p->>'id', '')::uuid;
  v_de date := nullif(p->>'inicio', '')::date; v_ate date := coalesce(nullif(p->>'fim', '')::date, nullif(p->>'inicio', '')::date);
  v_motivo text := nullif(btrim(p->>'motivo'), ''); v_cultos boolean := coalesce((p->>'cultos')::boolean, false);
  v_gce text := coalesce(nullif(p->>'gcEscopo', ''), 'none'); v_mine text := coalesce(nullif(p->>'minEscopo', ''), 'none');
  v_gcs uuid[] := '{}'; v_mins uuid[] := '{}'; b app.church_calendar_blocks; v_ev jsonb;
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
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
  if not private.v39_bloqueio_pode(p_church_id, v_cultos, v_gce, v_gcs, v_mine, v_mins) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Voce so pode bloquear o seu GC ou ministerio'); end if;
  if v_id is not null and exists (select 1 from app.church_calendar_blocks x where x.id = v_id and x.church_id = p_church_id
       and not private.v39_bloqueio_pode(p_church_id, x.blocks_worship, x.gc_scope, x.gc_ids, x.ministry_scope, x.ministry_ids)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Este bloqueio foi criado com abrangencia maior'); end if;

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
       and ((e.ministry_id is null and b.blocks_worship) or (e.ministry_id is not null and (b.ministry_scope = 'all' or e.ministry_id = any(b.ministry_ids))))
    union all
    select coalesce(nullif(m.title, ''), nullif(m.theme, ''), 'Encontro do GC'), m.meeting_date
      from app.growth_group_meetings m
     where m.church_id = p_church_id and m.status not in ('cancelled','completed') and m.meeting_date between v_de and v_ate
       and (b.gc_scope = 'all' or m.growth_group_id = any(b.gc_ids))
    limit 30) x;
  return jsonb_build_object('ok', true, 'id', b.id, 'eventos', v_ev);
end $f$
  $cmd$;
  execute $cmd$
create or replace function app.v39_block_cancel(p_church_id uuid, p_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_me uuid := app.current_user_account_id(); v_motivo text := nullif(btrim(p_motivo), '');
begin
  if v_me is null or not coalesce(app.v39_has_church_access(p_church_id), false) then perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja'); end if;
  if exists (select 1 from app.church_calendar_blocks x where x.id = p_id and x.church_id = p_church_id
       and not private.v39_bloqueio_pode(p_church_id, x.blocks_worship, x.gc_scope, x.gc_ids, x.ministry_scope, x.ministry_ids)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para cancelar este bloqueio'); end if;
  if v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.church_calendar_blocks set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_me, cancellation_reason = left(v_motivo, 300),
         updated_at = now(), updated_by_user_account_id = v_me
   where id = p_id and church_id = p_church_id and status = 'active';
  if not found then perform app.raise_domain_error('BLOCK_NOT_FOUND', 'Bloqueio nao encontrado'); end if;
  perform private.v39_audit_log(p_church_id, 'data_change', 'calendar_block_cancelled', 'app', 'church_calendar_blocks', p_id::text, null, 'standard', 'success', left(v_motivo, 300), '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $f$
  $cmd$;
  -- um líder de GC que NÃO cria cultos
  for rec in select gm.growth_group_id gid, gm.person_id, ua.auth_user_id, g1.church_id
               from app.growth_group_memberships gm join app.growth_groups g1 on g1.id = gm.growth_group_id
               join app.user_accounts ua on ua.person_id = gm.person_id and ua.status = 'active'
              where gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null
              order by (g1.church_id = 'dec0de00-0000-4000-8000-000000000001') desc limit 60 loop
    perform set_config('request.jwt.claim.sub', rec.auth_user_id::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', rec.auth_user_id, 'role', 'authenticated')::text, true);
    if app.v39_has_church_access(rec.church_id) and not coalesce(private.v39_pode(rec.church_id, 'worship.create'), false)
       and private.has_active_gc_membership(rec.gid, array['leader','co_leader'])
       and not coalesce(app.has_permission('ministries.manage', rec.church_id), false) then
      c := rec.church_id; u := rec.auth_user_id; pid := rec.person_id; g := rec.gid; achou := true; exit;
    end if;
  end loop;
  if not achou then raise exception 'SEM LIDER DE TESTE'; end if;
  select id into g2 from app.growth_groups where church_id = c and id <> g and not private.has_active_gc_membership(id, array['leader','co_leader']) limit 1;
  select id into m from app.ministries where church_id = c and status = 'active' and private.v39_min_role(c, id) is null limit 1;
  select id into m2 from app.ministries where church_id = c and status = 'active' and id <> m and private.v39_min_role(c, id) is null limit 1;
  r := app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'so meu gc', 'gcEscopo', 'selected', 'gcIds', jsonb_build_array(g)));
  bid := (r->>'id')::uuid; ok := ok || 'T1 ';
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'gcEscopo', 'selected', 'gcIds', jsonb_build_array(g, g2))); raise exception 'T2a passou';
  exception when others then if sqlerrm = 'T2a passou' then raise; end if; end;
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'gcEscopo', 'all')); raise exception 'T2b passou';
  exception when others then if sqlerrm = 'T2b passou' then raise; end if; end;
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'cultos', true, 'gcEscopo', 'selected', 'gcIds', jsonb_build_array(g))); raise exception 'T2c passou';
  exception when others then if sqlerrm = 'T2c passou' then raise; end if; end;
  begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'minEscopo', 'selected', 'minIds', jsonb_build_array(m))); raise exception 'T2d passou';
  exception when others then if sqlerrm = 'T2d passou' then raise; end if; end;
  ok := ok || 'T2 ';
  insert into app.church_calendar_blocks (church_id, starts_on, ends_on, reason, blocks_worship, gc_scope) values (c, current_date, current_date, 'geral', true, 'all') returning id into geral;
  begin perform app.v39_block_cancel(c, geral, 'x'); raise exception 'T3a passou';
  exception when others then if sqlerrm = 'T3a passou' then raise; end if; end;
  begin perform app.v39_block_save(c, jsonb_build_object('id', geral, 'inicio', current_date, 'motivo', 'x', 'gcEscopo', 'selected', 'gcIds', jsonb_build_array(g))); raise exception 'T3b passou';
  exception when others then if sqlerrm = 'T3b passou' then raise; end if; end;
  l := app.v39_block_list(c);
  if (l->>'podeGerir')::boolean or not (l->'meusGcs' ? g::text) or (l->'meusGcs' ? g2::text)
     or exists (select 1 from jsonb_array_elements(l->'itens') i where i->>'id' = geral::text and (i->>'podeEditar')::boolean)
     or not exists (select 1 from jsonb_array_elements(l->'itens') i where i->>'id' = bid::text and (i->>'podeEditar')::boolean) then raise exception 'T3 lista %', l; end if;
  ok := ok || 'T3 ';
  if m is not null then
    update app.ministries set leader_person_id = pid where id = m;
    perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'meu min', 'minEscopo', 'selected', 'minIds', jsonb_build_array(m)));
    if m2 is not null then
      begin perform app.v39_block_save(c, jsonb_build_object('inicio', current_date, 'motivo', 'x', 'minEscopo', 'selected', 'minIds', jsonb_build_array(m2))); raise exception 'T4a passou';
      exception when others then if sqlerrm = 'T4a passou' then raise; end if; end;
    end if;
    ok := ok || 'T4 ';
  end if;
  perform app.v39_block_cancel(c, bid, 'teste');
  ok := ok || 'T5';
  if has_function_privilege('anon', 'app.v39_block_save(uuid,jsonb)', 'execute') or has_function_privilege('authenticated', 'private.v39_bloqueio_pode(uuid,boolean,text,uuid[],text,uuid[])', 'execute') then raise exception 'T6 grants'; end if;
  ok := ok || ' T6';
  raise exception 'TESTE BLOQUEIO_2 CONCLUIDO (nada foi gravado): % (igreja %)', ok, c;
end $t$;
