-- LV_LIDER_GC_1: teste com rollback (termina em erro de proposito; nada fica gravado)
create table if not exists private.lvgc1_backup (nome text primary key, def text not null, salvo_em timestamptz not null default now());
alter table private.lvgc1_backup enable row level security;
revoke all on private.lvgc1_backup from public, anon, authenticated;
insert into private.lvgc1_backup (nome, def)
select 'v39_save_life_home', pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure)
on conflict (nome) do nothing;

-- GC(s) da casa: vinculos ativos da pessoa; sem vinculo, o GC de origem do Lar de Vida aberto
create or replace function private.v39_lv_lider_da_casa(p_church_id uuid, p_person_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  with vinc as (
    select m.growth_group_id gc from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
     where g.church_id = p_church_id and m.person_id = p_person_id and m.status = 'active' and m.ended_at is null
  ), casa as (
    select gc from vinc
    union all
    select j.source_growth_group_id from app.life_home_journeys j
     where not exists (select 1 from vinc) and j.church_id = p_church_id and j.person_id = p_person_id
       and j.source_growth_group_id is not null and j.status in ('waiting_assignment', 'assigned', 'in_progress', 'paused')
  )
  select exists (select 1 from casa where private.has_active_gc_membership(casa.gc, array['leader', 'co_leader']))
$f$;

-- GC gravado como origem de um Lar de Vida novo: o da pessoa, nao o que o app mandou
create or replace function private.v39_lv_gc_origem(p_church_id uuid, p_person_id uuid, p_gc_app uuid) returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select case when p_gc_app is null then null else coalesce((
    select m.growth_group_id from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
     where g.church_id = p_church_id and m.person_id = p_person_id and m.status = 'active' and m.ended_at is null
     order by (m.growth_group_id = p_gc_app) desc, m.created_at desc limit 1), p_gc_app) end
$f$;
revoke all on function private.v39_lv_lider_da_casa(uuid, uuid), private.v39_lv_gc_origem(uuid, uuid, uuid) from public, anon, authenticated;

do $m$
declare
  d text := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  a text := $a$v_lider := v_gc is not null and private.has_active_gc_membership(v_gc, array['leader','co_leader']);$a$;
  b text := $b$values (p_church_id, v_pid, 'direct', v_gc, true,$b$;
begin
  if position('v39_lv_lider_da_casa' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) <> length(a) or (length(d) - length(replace(d, b, ''))) <> length(b) then
    raise exception 'v39_save_life_home mudou: trechos esperados nao encontrados';
  end if;
  d := replace(d, a, 'v_lider := private.v39_lv_lider_da_casa(p_church_id, v_pid); /* LV_LIDER_GC_1: GC da casa, nao o enviado pelo app */');
  d := replace(d, b, $c$values (p_church_id, v_pid, 'direct', private.v39_lv_gc_origem(p_church_id, v_pid, v_gc), true,$c$);
  execute d;
end $m$;

do $t$
declare
  ch uuid; um uuid; am text; ul uuid; al text; pl uuid; gca uuid; gcb uuid; p uuid[]; j uuid; n int; g uuid; ok text := '';
begin
  select id into ch from app.churches where name = 'Igreja Demonstração 2Gather';
  select ua.id, ua.auth_user_id::text into um, am from app.user_accounts ua
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id and (u.valid_until is null or u.valid_until > now())
    join app.access_profiles a on a.id = u.profile_id and a.code = 'master' where ua.auth_user_id is not null and ua.status = 'active' limit 1;
  -- lider que nao e master/pastor
  select ua.id, ua.auth_user_id::text, ua.person_id, m.growth_group_id into ul, al, pl, gca
    from app.growth_group_memberships m join app.growth_groups gg on gg.id = m.growth_group_id and gg.church_id = ch and gg.status = 'active'
    join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active' and ua.auth_user_id is not null
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
   where m.role_type = 'leader' and m.status = 'active' and m.ended_at is null
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles a on a.id = u.profile_id
                      where u.church_user_access_id = c.id and a.code in ('master','pastor')) limit 1;
  select gg.id into gcb from app.growth_groups gg where gg.church_id = ch and gg.status = 'active' and gg.id <> gca
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = gg.id and m.person_id = pl and m.ended_at is null) limit 1;
  select array_agg(person_id) into p from (select cp.person_id from app.church_people cp where cp.church_id = ch and cp.ended_at is null
     and not exists (select 1 from app.life_home_journeys x where x.person_id = cp.person_id)
     and not exists (select 1 from app.user_accounts u where u.person_id = cp.person_id)
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = cp.person_id and m.ended_at is null) limit 4) x;
  if um is null or ul is null or gcb is null or coalesce(array_length(p, 1), 0) < 4 then raise exception 'sem dados para testar'; end if;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type) values (gca, p[1], 'participant'), (gcb, p[2], 'participant'), (gcb, p[3], 'participant');
  insert into app.life_home_journeys (church_id, person_id, source_type, accepts_home_visit, status)
    values (ch, p[1], 'direct', true, 'waiting_assignment'), (ch, p[2], 'direct', true, 'waiting_assignment');
  insert into app.life_home_journeys (church_id, person_id, source_type, source_growth_group_id, accepts_home_visit, status)
    values (ch, p[4], 'gc_absence', gca, true, 'waiting_assignment');

  perform set_config('request.jwt.claims', json_build_object('sub', al, 'role', 'authenticated')::text, true);
  -- T1: casa de outro GC, mandando o proprio gcId (a falha)
  begin perform app.v39_save_life_home(ch, jsonb_build_object('id', p[2], 'gcId', gca, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando')); raise exception 'FALHA T1';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; ok := ok || 'T1 outro GC recusado [' || sqlerrm || ']; '; end;
  -- T2: casa do proprio GC, mesmo com gcId errado
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[1], 'gcId', gcb, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando'));
  select count(*) into n from app.life_home_assignments a join app.life_home_journeys x on x.id = a.journey_id where x.person_id = p[1] and a.ended_at is null;
  if n <> 1 then raise exception 'FALHA T2 %', n; end if;
  ok := ok || 'T2 proprio GC libera; ';
  -- T3: pessoa sem GC, com GC de origem do lider
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[4], 'gcId', gca, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando'));
  ok := ok || 'T3 sem vinculo usa a origem; ';
  -- T4: Lar de Vida novo grava o GC da pessoa, nao o do app
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[3], 'gcId', gca, 'aceitaVisita', 'Sim', 'lvStatus', 'pendente'));
  select id, source_growth_group_id into j, g from app.life_home_journeys where person_id = p[3];
  if g is distinct from gcb then raise exception 'FALHA T4 origem %', g; end if;
  ok := ok || 'T4 origem = GC da pessoa; ';
  -- T5: Master libera casa de qualquer GC
  perform set_config('request.jwt.claims', json_build_object('sub', am, 'role', 'authenticated')::text, true);
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[2], 'gcId', gcb, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando'));
  ok := ok || 'T5 Master libera; ';
  -- T6: lider de outro GC nao encerra a casa
  perform set_config('request.jwt.claims', json_build_object('sub', (select auth_user_id::text from app.user_accounts where id = ul), 'role', 'authenticated')::text, true);
  update app.life_home_assignments a set responsible_person_id = p[3] from app.life_home_journeys x where x.id = a.journey_id and x.person_id = p[2] and a.ended_at is null;
  begin perform app.v39_save_life_home(ch, jsonb_build_object('id', p[2], 'gcId', gca, 'lvStatus', 'encerrado', 'lvResultado', 'Ficou')); raise exception 'FALHA T6';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; ok := ok || 'T6 outro GC nao encerra [' || sqlerrm || ']; '; end;

  perform set_config('request.jwt.claims', '', true);
  raise exception 'TESTE LV_LIDER_GC_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
