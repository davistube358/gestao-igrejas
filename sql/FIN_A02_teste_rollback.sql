-- FIN_A02: teste com rollback na igreja Demo. Termina SEMPRE em erro, desfazendo tudo.
create or replace function pg_temp.a02_fotos(c uuid, v_g uuid, v_m uuid, v_gr uuid) returns jsonb language plpgsql as $a$
declare q text; v text; o jsonb := '{}';
begin
  foreach q in array array[
    'app.list_active_users($1, null, null, null, 200, 0)', 'app.v39_access_request_names($1)', 'app.v39_lv_relatorio($1, null, null)',
    'app.v39_mural_list($1)', 'app.get_gc_meeting($3)', 'app.list_gc_meetings($2, null, null)', 'app.get_growth_group($2)',
    'app.v39_gc_team($1)', 'app.v39_gc_discipulos($1)', 'app.v39_list_sectors($1)', 'app.v39_message_recipients($1, ''church'', null)',
    'app.list_growth_groups($1, null, null)', 'app.v39_list_life_home($1)', 'app.v39_fin_catalogs($1)', 'app.v39_fin_campaigns($1)',
    'app.v39_fin_expenses($1, ''todas'')', 'app.v39_fin_overview($1, 2026, 12)', 'app.v39_fin_report($1, 2026, 12)',
    'app.v39_fin_grant_report($1, $4, null, null)'] loop
    begin execute 'select (' || q || ')::text' into v using c, v_g, v_m, v_gr;
    exception when others then v := 'ERRO ' || sqlerrm; end;
    o := o || jsonb_build_object(q, coalesce(v, 'null'));
  end loop;
  return o;
end $a$;

do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  u_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  outra uuid; v_g uuid; v_m uuid; v_gr uuid; antes jsonb; depois jsonb; volta jsonb; j jsonb; v text;
  pa uuid; pb uuid; ps uuid; p_demo uuid; k text; n_ok int; difs text;
begin
  select id into outra from app.churches where id <> c order by created_at limit 1;
  select m.growth_group_id, m.id into v_g, v_m from app.growth_group_meetings m where m.church_id = c order by m.meeting_date desc limit 1;
  select id into v_gr from app.v39_fin_grants where church_id = c limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u_master, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_master::text, true);
  antes := pg_temp.a02_fotos(c, v_g, v_m, v_gr);
  execute $b$create table if not exists app.v39_a02_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
alter table app.v39_a02_backup enable row level security;
revoke all on app.v39_a02_backup from public, anon, authenticated;
$b$;
  execute $h$-- FIN_A02: a máscara LGPD passa a olhar só as pessoas restritas da igreja consultada.
-- Pessoa restrita sem vínculo com nenhuma igreja continua mascarada em todas. Igreja nula = todas.
create or replace function private.v39_lgpd_mascarar_ig(p_church uuid, p jsonb)
returns jsonb language plpgsql stable security definer set search_path = 'pg_catalog', 'app', 'private' as $f$
declare t text; r record;
begin
  if p is null or not exists (select 1 from app.people where status = 'restricted' and anonymized_at is null) then return p; end if;
  t := p::text;
  for r in
    select distinct s.n from app.people x
      cross join lateral (values (x.full_name), (x.preferred_name)) s(n)
     where x.status = 'restricted' and x.anonymized_at is null and length(btrim(coalesce(s.n, ''))) >= 3
       and (p_church is null
            or exists (select 1 from app.church_people c where c.person_id = x.id and c.church_id = p_church)
            or not exists (select 1 from app.church_people c where c.person_id = x.id))
     order by s.n
  loop
    t := replace(t, to_jsonb(r.n)::text, to_jsonb('Pessoa com tratamento restrito'::text)::text);
  end loop;
  return t::jsonb;
end $f$;
revoke all on function private.v39_lgpd_mascarar_ig(uuid, jsonb) from public, anon, authenticated;
$h$;
  execute $x$do $troca$
declare r record; v_def text; v_ig text; v_n int := 0;
begin
  for r in select p.oid, p.proname, p.oid::regprocedure::text as sig from pg_proc p
            where p.pronamespace = 'app'::regnamespace and position('private.v39_lgpd_mascarar(' in p.prosrc) > 0 loop
    v_ig := case r.proname
      when 'get_gc_meeting' then '(select m.church_id from app.growth_group_meetings m where m.id = p_meeting_id)'
      when 'list_gc_meetings' then '(select g.church_id from app.growth_groups g where g.id = p_growth_group_id)'
      when 'get_growth_group' then '(select g.church_id from app.growth_groups g where g.id = p_growth_group_id)'
      else 'p_church_id' end;
    v_def := pg_get_functiondef(r.oid);
    insert into app.v39_a02_backup (fn, def) values (r.sig, v_def) on conflict (fn) do nothing;
    execute replace(v_def, 'private.v39_lgpd_mascarar(', 'private.v39_lgpd_mascarar_ig(' || v_ig || ', ');
    v_n := v_n + 1;
  end loop;
  if v_n <> 19 then raise exception 'FIN_A02: esperava 19 funcoes, achei %', v_n; end if;
end $troca$;
$x$;
  depois := pg_temp.a02_fotos(c, v_g, v_m, v_gr);
  select string_agg(key, '; ') into difs from jsonb_each_text(antes) a where a.value is distinct from depois ->> a.key;
  if difs is not null then raise exception 'FALHA: resposta mudou sem pessoa restrita: %', difs; end if;
  select count(*) filter (where value not like 'ERRO %'), coalesce(string_agg(key || ' = ' || value, '; ') filter (where value like 'ERRO %'), 'nenhuma') into n_ok, k from jsonb_each_text(depois);

  -- três pessoas restritas: outra igreja, Demo e sem igreja
  insert into app.people (full_name, status) values ('Zeta Teste Outra', 'restricted') returning id into pa;
  insert into app.people (full_name, status) values ('Zeta Teste Demo', 'restricted') returning id into pb;
  insert into app.people (full_name, status) values ('Zeta Teste Solta', 'restricted') returning id into ps;
  insert into app.church_people (church_id, person_id, status) values (outra, pa, 'active'), (c, pb, 'active');
  j := jsonb_build_array('Zeta Teste Outra', 'Zeta Teste Demo', 'Zeta Teste Solta');
  v := private.v39_lgpd_mascarar(j)::text;
  if position('Zeta' in v) > 0 then raise exception 'FALHA preparo: mascara antiga %', v; end if;
  v := private.v39_lgpd_mascarar_ig(c, j)::text;
  if position('Zeta Teste Outra' in v) = 0 or position('Zeta Teste Demo' in v) > 0 or position('Zeta Teste Solta' in v) > 0 then raise exception 'FALHA Demo: %', v; end if;
  v := private.v39_lgpd_mascarar_ig(outra, j)::text;
  if position('Zeta Teste Outra' in v) > 0 or position('Zeta Teste Demo' in v) = 0 or position('Zeta Teste Solta' in v) > 0 then raise exception 'FALHA outra: %', v; end if;

  -- ponta a ponta: uma pessoa da Demo que aparece na lista de usuários passa a restrita
  select ua.person_id into p_demo from app.user_accounts ua join app.church_user_access a on a.user_account_id = ua.id
    join app.people p on p.id = ua.person_id
   where a.church_id = c and a.status = 'active' and ua.status = 'active' and ua.auth_user_id <> u_master
     and position(p.full_name in antes ->> 'app.list_active_users($1, null, null, null, 200, 0)') > 0 limit 1;
  if p_demo is null then raise exception 'FALHA preparo: ninguem na lista de usuarios'; end if;
  update app.people set status = 'restricted' where id = p_demo;
  v := pg_temp.a02_fotos(c, v_g, v_m, v_gr) ->> 'app.list_active_users($1, null, null, null, 200, 0)';
  if position('Pessoa com tratamento restrito' in v) = 0 then raise exception 'FALHA ponta a ponta: %', left(v, 300); end if;

  -- reverter
  execute $r$do $volta$
declare r record;
begin
  for r in select def from app.v39_a02_backup loop execute r.def; end loop;
end $volta$;
$r$;
  if (select count(*) from pg_proc where pronamespace = 'app'::regnamespace and position('private.v39_lgpd_mascarar(' in prosrc) > 0) <> 19 then
    raise exception 'FALHA reverter'; end if;

  raise exception 'TESTE FIN_A02 CONCLUIDO (nada foi gravado): 19 funcoes trocadas, respostas iguais (% de 19 chamadas sem erro); outra igreja nao mascara; Demo e sem igreja mascaram; ponta a ponta ok; reverter ok. Com erro antes e depois: %', n_ok, k;
end $t$;
