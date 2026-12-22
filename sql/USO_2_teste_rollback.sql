-- USO_2: importa o uso anterior ao USO_1 (renovações de sessão + log de acessos) para app.v39_app_uso. Estimativa mínima.
-- Linhas importadas têm aberturas = 0 (é assim que se distinguem das contadas pelo app).
begin;
do $a$
declare v_n integer; v_res text;
begin
  insert into app.v39_app_uso (church_id, user_account_id, dia, primeiro_em, ultimo_em, aberturas, instalado, build, device)
  with ev as (
    select e.church_id, e.user_account_id u, e.occurred_at em, e.build, e.device from app.v39_app_events e
     where e.user_account_id is not null and e.kind in ('login','logout','erro')
  ), t as (
    select u, em, church_id, build, device from ev
    union all
    select ua.id, r.created_at, null::uuid, null, null from auth.refresh_tokens r join app.user_accounts ua on ua.auth_user_id::text = r.user_id
  ), d as (
    select u, (em at time zone 'America/Sao_Paulo')::date dia, min(em) a, max(em) b,
           bool_or(coalesce(device like '%app instalado%', false)) inst,
           (array_agg(build order by em desc) filter (where build is not null))[1] build,
           (array_agg(device order by em desc) filter (where device is not null))[1] device,
           array_agg(distinct church_id) filter (where church_id is not null) igrejas
      from t where em > now() - interval '90 days' group by 1, 2
  )
  select c.church_id, d.u, d.dia, d.a, d.b, 0, d.inst, left(d.build, 60), left(d.device, 120)
    from d cross join lateral (
      select unnest(coalesce(d.igrejas,
        (select array[x.church_id] from ev x where x.u = d.u order by x.em desc limit 1),
        (select array_agg(cua.church_id) from app.church_user_access cua where cua.user_account_id = d.u and cua.status = 'active'))) church_id) c
  on conflict (church_id, user_account_id, dia) do nothing;
  get diagnostics v_n = row_count;
  if exists (select 1 from app.v39_app_uso u where u.aberturas = 0 and not exists (select 1 from app.church_user_access c where c.church_id = u.church_id and c.user_account_id = u.user_account_id))
    then raise exception 'FALHOU (linha em igreja sem vinculo)'; end if;
  select string_agg(dia || '=' || n, ', ' order by dia) into v_res from (select dia, count(distinct user_account_id) n from app.v39_app_uso group by dia) x;
  raise exception 'TESTE USO_2 CONCLUIDO (nada foi gravado): inseridas %; %', v_n, v_res;
end
$a$;
rollback;
