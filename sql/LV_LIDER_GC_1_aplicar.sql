-- LV_LIDER_GC_1: lider so age no Lar de Vida de casa do proprio GC
begin;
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
notify pgrst, 'reload schema';
commit;
