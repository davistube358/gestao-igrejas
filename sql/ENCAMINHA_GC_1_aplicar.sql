-- =====================================================================
-- ENCAMINHA_GC_1 · GC sugerido pelo sistema e liberado pelo supervisor · APLICAR
-- 30/11/2026 · decisão do Diogo: "durante o cadastro não deve ter direcionamento de GC para novos visitantes ou membros.
-- O sistema recebe as informações cadastradas (idade, sexo, endereço), analisa o GC mais compatível e direciona para o
-- Supervisor analisar e liberar. O restante das regras para GC e Lar de Vida serão mantidas."
-- O que faz:
--  1. app.person_gc_routing: para cada pessoa sem GC, o GC sugerido, o supervisor responsável (ou a fila do pastor), o motivo
--     e a situação (pending, released, redirected, returned, rerouted). Nada é apagado: cada decisão fecha a linha e,
--     quando é o caso, abre outra.
--  2. private.v39_gc_route_pick: mesmas regras do app (gcCompativel): tipo do GC (Homens/Mulheres/Jovens e adolescentes),
--     sexo, faixa etária (jovens sem faixa: até 25 anos), jovem vai ao GC de jovens e adulto ao de Homens/Mulheres.
--     Proximidade sem coordenadas no banco: mesmo bairro -> mesma cidade -> demais. Supervisor do SETOR do GC
--     (growth_group_sector_supervisors); na falta, o supervisor do GC; sem supervisor ou sem GC compatível: fila do pastor.
--  3. RPCs: v39_gc_route_pending (encaminha quem está sem GC e ainda não foi encaminhado), v39_gc_routing_list (fila com
--     GC sugerido e supervisor, para master/pastor/supervisor), v39_gc_routing_return (devolver ao pastor),
--     v39_gc_routing_reroute (pastor/master recalcula).
--  4. Gatilho: quando a pessoa entra num GC (membership ativa), a sugestão pendente fecha como released (mesmo GC) ou
--     redirected (outro GC), com quem decidiu.
-- Não altera quem vê GCs, a gravação de pessoas nem as regras do Lar de Vida.
-- VALIDACAO: ENCAMINHA_GC_1_teste_rollback.sql · Reverter: ENCAMINHA_GC_1_reverter.sql
-- =====================================================================
begin;

-- ENCAMINHA1-BODY-BEGIN
do $g$
begin
  if to_regclass('app.person_gc_routing') is not null then
    raise exception 'ENCAMINHA_GC_1 ABORTADO: ja aplicado (app.person_gc_routing existe). Nada foi alterado.';
  end if;
end $g$;

create table app.person_gc_routing (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  person_id uuid not null references app.people(id) on update restrict on delete restrict,
  suggested_growth_group_id uuid references app.growth_groups(id) on update restrict on delete restrict,
  supervisor_person_id uuid references app.people(id) on update restrict on delete restrict,
  supervisor_user_account_id uuid references app.user_accounts(id) on update restrict on delete restrict,
  queue text not null check (queue in ('supervisor', 'pastor')),
  reason text not null,
  status text not null default 'pending' check (status in ('pending', 'released', 'redirected', 'returned', 'rerouted')),
  created_at timestamptz not null default now(),
  created_by uuid references app.user_accounts(id) on update restrict on delete restrict,
  decided_at timestamptz,
  decided_by uuid references app.user_accounts(id) on update restrict on delete restrict,
  decided_growth_group_id uuid references app.growth_groups(id) on update restrict on delete restrict,
  decision_note text
);
create unique index person_gc_routing_one_pending on app.person_gc_routing (church_id, person_id) where status = 'pending';
create index person_gc_routing_church_status on app.person_gc_routing (church_id, status);
alter table app.person_gc_routing enable row level security;
revoke all on table app.person_gc_routing from public, anon, authenticated;

-- tipo do GC como o app entende (v39TipoGC)
create or replace function private.v39_gc_tipo(p text)
returns text language sql immutable set search_path = pg_catalog as $f$
  select case when lower(btrim(coalesce(p, ''))) ~ '^(homens|men|male|masculino|m)$' then 'Homens'
              when lower(btrim(coalesce(p, ''))) ~ '^(mulheres|women|female|feminino|f)$' then 'Mulheres'
              when lower(coalesce(p, '')) ~ '(jovem|jovens|youth|teen|adolesc)' then 'Jovens'
              else coalesce(p, '') end
$f$;
create or replace function private.v39_sexo(p text)
returns text language sql immutable set search_path = pg_catalog as $f$
  select case when lower(btrim(coalesce(p, ''))) ~ '^(m|male|masc|masculino|homem)$' then 'Masculino'
              when lower(btrim(coalesce(p, ''))) ~ '^(f|female|fem|feminino|mulher)$' then 'Feminino'
              else '' end
$f$;
create or replace function private.v39_cidade_chave(p text)
returns text language sql immutable set search_path = pg_catalog as $f$
  select lower(btrim(split_part(coalesce(p, ''), '/', 1)))
$f$;

-- escolhe o GC e o responsável para uma pessoa (não grava nada)
create or replace function private.v39_gc_route_pick(p_church_id uuid, p_person_id uuid)
returns table (gc_id uuid, sup_person uuid, sup_ua uuid, fila text, motivo text)
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare v_sexo text; v_idade int; v_bairro text; v_cidade text; v_jovem boolean; g record; v_gc uuid; v_sector uuid; v_sp uuid; v_ua uuid;
begin
  select private.v39_sexo(p.sex), case when p.birth_date is null then null else extract(year from age(current_date, p.birth_date))::int end
    into v_sexo, v_idade from app.people p where p.id = p_person_id;
  select lower(btrim(coalesce(a.district, ''))), private.v39_cidade_chave(a.city) into v_bairro, v_cidade
    from app.person_addresses a where a.person_id = p_person_id and (a.valid_until is null or a.valid_until > current_date)
   order by a.is_primary desc, a.created_at desc limit 1;
  -- jovem: na faixa de algum GC de jovens ativo; sem GC de jovens, até 25 anos
  if v_idade is null then v_jovem := false;
  elsif exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens') then
    v_jovem := exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens'
                        and (coalesce(x.age_range_min, x.age_range_max) is null and v_idade <= 25
                             or coalesce(x.age_range_min, x.age_range_max) is not null
                                and (x.age_range_min is null or v_idade >= x.age_range_min) and (x.age_range_max is null or v_idade <= x.age_range_max)));
  else v_jovem := v_idade <= 25;
  end if;
  if v_sexo = '' and not v_jovem then
    return query select null::uuid, null::uuid, null::uuid, 'pastor'::text, 'Sexo não informado: complete o cadastro'::text; return;
  end if;
  select x.id, x.sector_id into v_gc, v_sector
    from app.growth_groups x
   where x.church_id = p_church_id and x.status = 'active'
     and (case private.v39_gc_tipo(x.group_type) when 'Homens' then v_sexo = 'Masculino' and not v_jovem
                                               when 'Mulheres' then v_sexo = 'Feminino' and not v_jovem
                                               when 'Jovens' then v_jovem and (private.v39_sexo(x.audience) = '' or private.v39_sexo(x.audience) = v_sexo)
                                               else false end)
     and (x.age_range_min is null or (v_idade is not null and v_idade >= x.age_range_min))
     and (case when private.v39_gc_tipo(x.group_type) = 'Jovens' and x.age_range_min is null and x.age_range_max is null then v_idade is not null and v_idade <= 25
               else x.age_range_max is null or (v_idade is not null and v_idade <= x.age_range_max) end)
   order by (private.v39_gc_tipo(x.group_type) = 'Jovens') desc,
            (v_bairro <> '' and lower(btrim(coalesce(x.district, ''))) = v_bairro) desc,
            (v_cidade <> '' and private.v39_cidade_chave(x.city) = v_cidade) desc,
            x.name
   limit 1;
  if v_gc is null then
    return query select null::uuid, null::uuid, null::uuid, 'pastor'::text, 'Nenhum GC compatível (sexo e idade)'::text; return;
  end if;
  -- supervisor do setor do GC; na falta, o supervisor do GC
  select s.person_id into v_sp from app.growth_group_sector_supervisors s
   where s.sector_id = v_sector and (s.ended_at is null or s.ended_at > now()) order by s.started_at desc nulls last, s.created_at desc limit 1;
  if v_sp is null then
    select m.person_id into v_sp from app.growth_group_memberships m
     where m.growth_group_id = v_gc and m.role_type = 'supervisor' and m.status = 'active' order by m.started_at desc nulls last limit 1;
  end if;
  if v_sp is not null then
    select ua.id into v_ua from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
     where ua.person_id = v_sp and ua.status = 'active' and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
     order by ua.created_at limit 1;
  end if;
  if v_ua is null then
    return query select v_gc, v_sp, null::uuid, 'pastor'::text, 'GC sugerido sem supervisor com acesso ao app'::text; return;
  end if;
  return query select v_gc, v_sp, v_ua, 'supervisor'::text, 'GC compatível mais próximo'::text;
end $f$;

-- abre o encaminhamento de uma pessoa (quem chama já validou)
create or replace function private.v39_gc_route_open(p_church_id uuid, p_person_id uuid, p_actor uuid, p_motivo_extra text)
returns uuid language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare r record; v_id uuid;
begin
  select * into r from private.v39_gc_route_pick(p_church_id, p_person_id);
  insert into app.person_gc_routing (church_id, person_id, suggested_growth_group_id, supervisor_person_id, supervisor_user_account_id, queue, reason, created_by)
  values (p_church_id, p_person_id, r.gc_id, r.sup_person, r.sup_ua, r.fila, coalesce(nullif(btrim(p_motivo_extra), '') || ' · ', '') || r.motivo, p_actor)
  on conflict do nothing returning id into v_id;
  return v_id;
end $f$;

-- quem está sem GC e entra na fila (mesmo critério da fila do app: sem GC, não encerrado, não Instituto, não Kids,
-- não é usuário do app)
create or replace function private.v39_gc_route_candidates(p_church_id uuid)
returns table (person_id uuid) language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select cp.person_id from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = p_church_id and cp.status in ('active', 'visiting')
     and coalesce(cp.source, '') not in ('kids', 'instituto')
     and p.merged_into_person_id is null and p.anonymized_at is null and p.deactivated_at is null
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id)
     and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                      where m.person_id = cp.person_id and m.status = 'active' and g.church_id = p_church_id)
$f$;

-- 3a. encaminha quem está sem GC e ainda não tem encaminhamento pendente (quem cadastra chama depois de salvar)
create or replace function app.v39_gc_route_pending(p_church_id uuid)
returns integer language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); c record; v_n integer := 0;
begin
  if v_actor is null or not private.has_active_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x
            where not exists (select 1 from app.person_gc_routing r where r.church_id = p_church_id and r.person_id = x.person_id and r.status = 'pending') loop
    if private.v39_gc_route_open(p_church_id, c.person_id, v_actor, null) is not null then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end $f$;

-- 3b. fila: encaminhamentos pendentes (master, pastor e supervisor)
create or replace function app.v39_gc_routing_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((select jsonb_object_agg(r.person_id, jsonb_build_object(
            'gcSugeridoId', r.suggested_growth_group_id,
            'supRespId', case when r.queue = 'pastor' then '__pastor__' else r.supervisor_user_account_id::text end,
            'supRespNome', case when r.queue = 'pastor' then 'Pastor' else coalesce(sp.preferred_name, sp.full_name) end,
            'filaMotivo', r.reason, 'desde', r.created_at))
     from app.person_gc_routing r left join app.people sp on sp.id = r.supervisor_person_id
    where r.church_id = p_church_id and r.status = 'pending'), '{}'::jsonb);
end $f$;

-- 3c. devolver ao pastor (supervisor responsável, pastor ou master)
create or replace function app.v39_gc_routing_return(p_church_id uuid, p_person_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); r app.person_gc_routing; v_nome text;
begin
  select * into r from app.person_gc_routing where church_id = p_church_id and person_id = p_person_id and status = 'pending' for update;
  if v_actor is null or not (private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
       or (r.id is not null and r.supervisor_user_account_id = v_actor)
       or (r.id is null and private.has_active_profile_in_church(p_church_id, array['supervisor']))) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  select coalesce(p.preferred_name, p.full_name) into v_nome from app.user_accounts ua join app.people p on p.id = ua.person_id where ua.id = v_actor;
  if r.id is not null then
    update app.person_gc_routing set status = 'returned', decided_at = now(), decided_by = v_actor, decision_note = nullif(btrim(p_motivo), '') where id = r.id;
  end if;
  insert into app.person_gc_routing (church_id, person_id, suggested_growth_group_id, queue, reason, created_by)
  values (p_church_id, p_person_id, r.suggested_growth_group_id, 'pastor',
          'Devolvido por ' || coalesce(v_nome, 'supervisor') || coalesce(': ' || nullif(btrim(p_motivo), ''), ''), v_actor);
  return jsonb_build_object('ok', true);
end $f$;

-- 3d. recalcular (pastor ou master)
create or replace function app.v39_gc_routing_reroute(p_church_id uuid, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id();
begin
  if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if not exists (select 1 from private.v39_gc_route_candidates(p_church_id) x where x.person_id = p_person_id) then
    perform app.raise_domain_error('PERSON_NOT_IN_QUEUE', 'Pessoa fora da fila (ja tem GC ou nao se aplica)');
  end if;
  update app.person_gc_routing set status = 'rerouted', decided_at = now(), decided_by = v_actor
   where church_id = p_church_id and person_id = p_person_id and status = 'pending';
  perform private.v39_gc_route_open(p_church_id, p_person_id, v_actor, 'Reencaminhado');
  return jsonb_build_object('ok', true);
end $f$;

-- 4. entrou num GC: fecha a sugestão pendente
create or replace function private.v39_gc_routing_close_on_member()
returns trigger language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    update app.person_gc_routing r
       set status = case when r.suggested_growth_group_id = new.growth_group_id then 'released' else 'redirected' end,
           decided_at = now(), decided_by = app.current_user_account_id(), decided_growth_group_id = new.growth_group_id
     where r.person_id = new.person_id and r.status = 'pending'
       and r.church_id = (select g.church_id from app.growth_groups g where g.id = new.growth_group_id);
  end if;
  return new;
end $f$;
create trigger trg_v39_gc_routing_close after insert or update of status on app.growth_group_memberships
  for each row execute function private.v39_gc_routing_close_on_member();

revoke all on function private.v39_gc_tipo(text) from public;
revoke all on function private.v39_sexo(text) from public;
revoke all on function private.v39_cidade_chave(text) from public;
revoke all on function private.v39_gc_route_pick(uuid, uuid) from public;
revoke all on function private.v39_gc_route_open(uuid, uuid, uuid, text) from public;
revoke all on function private.v39_gc_route_candidates(uuid) from public;
revoke all on function private.v39_gc_routing_close_on_member() from public;
revoke all on function app.v39_gc_route_pending(uuid) from public, anon;
revoke all on function app.v39_gc_routing_list(uuid) from public, anon;
revoke all on function app.v39_gc_routing_return(uuid, uuid, text) from public, anon;
revoke all on function app.v39_gc_routing_reroute(uuid, uuid) from public, anon;
grant execute on function app.v39_gc_route_pending(uuid) to authenticated;
grant execute on function app.v39_gc_routing_list(uuid) to authenticated;
grant execute on function app.v39_gc_routing_return(uuid, uuid, text) to authenticated;
grant execute on function app.v39_gc_routing_reroute(uuid, uuid) to authenticated;
-- ENCAMINHA1-BODY-END

commit;

-- VERIFICACAO (deve dar tudo true)
select to_regclass('app.person_gc_routing') is not null as tabela,
  (select count(*) = 4 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
     and p.proname in ('v39_gc_route_pending', 'v39_gc_routing_list', 'v39_gc_routing_return', 'v39_gc_routing_reroute')) as rpcs,
  exists (select 1 from pg_trigger where tgname = 'trg_v39_gc_routing_close') as gatilho;
