-- LV_PERM_1_teste_rollback: aplica a LV_PERM_1 dentro de uma transação, confere com os usuários reais da igreja e desfaz tudo.
--   T1 master e pastor continuam vendo todas as casas (igual a antes);
--   T2 ninguém passa a ver casa que não via;
--   T3 quem visita vê as casas em que é o responsável;
--   T4 líder e co-líder veem as casas do seu GC;
--   T5 quem não é líder, supervisor, pastor, master nem visita não recebe nenhuma casa (antes recebia);
--   T6 rodar 2x é recusado;
--   T7 o reverter volta tudo como era.
-- Resultado esperado: ERROR: P0001: TESTE LV_PERM_1 CONCLUIDO (nada foi gravado): T1 ... T7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; u record; v_res text := ''; v_n int; v_m int; v_x text;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;

  -- usuários ativos da igreja e o que cada um recebe hoje (lista de pessoas com casa)
  create temp table t_u (au text primary key, pid uuid, adm boolean, lider boolean, visita boolean, antes text, depois text) on commit drop;
  insert into t_u (au, pid, adm, lider, visita)
  select distinct on (ua.auth_user_id) ua.auth_user_id::text, ua.person_id,
         exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                  where upa.church_user_access_id = cua.id and ap.code in ('master', 'pastor') and ap.church_id is null
                    and (upa.valid_until is null or upa.valid_until > now())),
         exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                  where m.person_id = ua.person_id and g.church_id = v_ch and m.status = 'active'
                    and lower(m.role_type) in ('leader', 'co_leader', 'supervisor'))
           or exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                       where upa.church_user_access_id = cua.id and ap.code = 'supervisor'
                         and (upa.valid_until is null or upa.valid_until > now())),
         exists (select 1 from app.life_home_assignments x join app.life_home_journeys j on j.id = x.journey_id
                  where j.church_id = v_ch and x.responsible_person_id = ua.person_id)
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
   where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  if (select count(*) from t_u) < 3 then raise exception 'TESTE LV_PERM_1: poucos usuários ativos'; end if;

  update t_u set antes = pg_temp.g_como(au, format(
    $s$select coalesce(string_agg(x->>'personId', ',' order by x->>'personId'), '') from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x$s$, v_ch));
  if exists (select 1 from t_u where antes like 'X:%') then
    raise exception 'TESTE LV_PERM_1: leitura antiga falhou: %', (select antes from t_u where antes like 'X:%' limit 1);
  end if;

  execute $q$do $a$
declare
  v_def text; v_novo text;
  v_de   text := $p$left join app.people rp on rp.id = a.responsible_person_id), '[]'::jsonb);$p$;
  v_para text := $p$left join app.people rp on rp.id = a.responsible_person_id where private.v39_lv_pode_ver(p_church_id, j.id)), '[]'::jsonb); /* LV_PERM_1 */$p$;
begin
  if to_regclass('private.lvperm1_backup') is not null then raise exception 'LV_PERM_1 já está aplicado'; end if;
  v_def := pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_de, ''))) / length(v_de) <> 1 then
    raise exception 'LV_PERM_1: private.v39_list_life_home__d5raw mudou (trecho do final não encontrado uma única vez)';
  end if;

  create table private.lvperm1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvperm1_backup from public, anon, authenticated;
  insert into private.lvperm1_backup (fname, def) values ('private.v39_list_life_home__d5raw(uuid)', v_def);

  -- 1. regra: quem pode ver esta casa do Lar de Vida
  execute $ddl$
    create function private.v39_lv_pode_ver(p_church_id uuid, p_journey_id uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
      select exists (
        select 1 from app.life_home_journeys j
         where j.id = p_journey_id and j.church_id = p_church_id
           and app.v39_has_church_access(p_church_id)
           and (
             private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
             or private.v39_lv_supervisor_can(p_church_id, j.person_id)
             or (j.source_growth_group_id is not null
                 and (private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader'])
                      or private.v39_gc_supervisor_can(j.source_growth_group_id)))
             or exists (select 1 from app.growth_group_memberships m
                         where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                           and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
             or exists (select 1 from app.life_home_assignments x
                         where x.journey_id = j.id and x.responsible_person_id = private.current_person_id())
           ))
    $f$
  $ddl$;
  execute 'revoke all on function private.v39_lv_pode_ver(uuid, uuid) from public, anon, authenticated';
  execute $ddl$ comment on function private.v39_lv_pode_ver(uuid, uuid) is
    'LV_PERM_1: master/pastor todas; supervisor do setor; líder/co-líder do GC; quem visita só as suas casas.' $ddl$;

  -- 2. a leitura passa a filtrar pela regra (depois de pegar a casa mais recente de cada pessoa)
  v_novo := replace(v_def, v_de, v_para);
  execute v_novo;
end $a$;$q$;

  update t_u set depois = pg_temp.g_como(au, format(
    $s$select coalesce(string_agg(x->>'personId', ',' order by x->>'personId'), '') from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x$s$, v_ch));
  if exists (select 1 from t_u where depois like 'X:%') then
    raise exception 'FALHOU: leitura nova deu erro: %', (select depois from t_u where depois like 'X:%' limit 1);
  end if;

  -- T1
  select count(*) into v_n from t_u where adm;
  if v_n = 0 then raise exception 'FALHOU T1: nenhum master/pastor ativo'; end if;
  if exists (select 1 from t_u where adm and depois <> antes) then raise exception 'FALHOU T1: master/pastor deixou de ver casas'; end if;
  v_res := v_res || 'T1 ' || v_n || ' master/pastor iguais (' || (select count(*) from app.life_home_journeys where church_id = v_ch) || ' jornadas); ';

  -- T2
  for u in select * from t_u loop
    if exists (select 1 from unnest(string_to_array(nullif(u.depois, ''), ',')) d(x)
                where d.x <> all (coalesce(string_to_array(nullif(u.antes, ''), ','), '{}'))) then
      raise exception 'FALHOU T2: usuário passou a ver casa que não via';
    end if;
  end loop;
  v_res := v_res || 'T2 ninguém ganhou casa; ';

  -- T3
  v_n := 0;
  for u in select t.au, j.person_id::text pj from app.life_home_journeys j
             join app.life_home_assignments x on x.journey_id = j.id and x.status = 'active'
             join app.user_accounts ua on ua.person_id = x.responsible_person_id
             join t_u t on t.au = ua.auth_user_id::text
            where j.church_id = v_ch loop
    if u.pj <> all (coalesce(string_to_array(nullif((select depois from t_u where au = u.au), ''), ','), '{}')) then
      raise exception 'FALHOU T3: quem visita não vê a própria casa';
    end if;
    v_n := v_n + 1;
  end loop;
  v_res := v_res || 'T3 ' || v_n || ' responsável(is) veem a casa; ';

  -- T4
  v_n := 0;
  for u in select t.au, j.person_id::text pj from app.life_home_journeys j
             join app.growth_group_memberships m on m.growth_group_id = j.source_growth_group_id and m.status = 'active'
                  and lower(m.role_type) in ('leader', 'co_leader')
             join app.user_accounts ua on ua.person_id = m.person_id
             join t_u t on t.au = ua.auth_user_id::text
            where j.church_id = v_ch
              and j.created_at = (select max(j2.created_at) from app.life_home_journeys j2 where j2.church_id = v_ch and j2.person_id = j.person_id) loop
    if u.pj <> all (coalesce(string_to_array(nullif((select depois from t_u where au = u.au), ''), ','), '{}')) then
      raise exception 'FALHOU T4: líder não vê casa do seu GC';
    end if;
    v_n := v_n + 1;
  end loop;
  v_res := v_res || 'T4 ' || v_n || ' casa(s) vista(s) pelo líder do GC; ';

  -- T5
  select count(*), count(*) filter (where antes <> '') into v_n, v_m from t_u where not adm and not lider and not visita;
  if exists (select 1 from t_u where not adm and not lider and not visita and depois <> '') then
    raise exception 'FALHOU T5: usuário sem papel no Lar de Vida ainda recebe casa';
  end if;
  v_res := v_res || 'T5 ' || v_n || ' usuário(s) sem papel não recebem casa (antes ' || v_m || ' recebiam); ';

  -- T6
  begin
    execute $q$do $a$
declare
  v_def text; v_novo text;
  v_de   text := $p$left join app.people rp on rp.id = a.responsible_person_id), '[]'::jsonb);$p$;
  v_para text := $p$left join app.people rp on rp.id = a.responsible_person_id where private.v39_lv_pode_ver(p_church_id, j.id)), '[]'::jsonb); /* LV_PERM_1 */$p$;
begin
  if to_regclass('private.lvperm1_backup') is not null then raise exception 'LV_PERM_1 já está aplicado'; end if;
  v_def := pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_de, ''))) / length(v_de) <> 1 then
    raise exception 'LV_PERM_1: private.v39_list_life_home__d5raw mudou (trecho do final não encontrado uma única vez)';
  end if;

  create table private.lvperm1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvperm1_backup from public, anon, authenticated;
  insert into private.lvperm1_backup (fname, def) values ('private.v39_list_life_home__d5raw(uuid)', v_def);

  -- 1. regra: quem pode ver esta casa do Lar de Vida
  execute $ddl$
    create function private.v39_lv_pode_ver(p_church_id uuid, p_journey_id uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
      select exists (
        select 1 from app.life_home_journeys j
         where j.id = p_journey_id and j.church_id = p_church_id
           and app.v39_has_church_access(p_church_id)
           and (
             private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
             or private.v39_lv_supervisor_can(p_church_id, j.person_id)
             or (j.source_growth_group_id is not null
                 and (private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader'])
                      or private.v39_gc_supervisor_can(j.source_growth_group_id)))
             or exists (select 1 from app.growth_group_memberships m
                         where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                           and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
             or exists (select 1 from app.life_home_assignments x
                         where x.journey_id = j.id and x.responsible_person_id = private.current_person_id())
           ))
    $f$
  $ddl$;
  execute 'revoke all on function private.v39_lv_pode_ver(uuid, uuid) from public, anon, authenticated';
  execute $ddl$ comment on function private.v39_lv_pode_ver(uuid, uuid) is
    'LV_PERM_1: master/pastor todas; supervisor do setor; líder/co-líder do GC; quem visita só as suas casas.' $ddl$;

  -- 2. a leitura passa a filtrar pela regra (depois de pegar a casa mais recente de cada pessoa)
  v_novo := replace(v_def, v_de, v_para);
  execute v_novo;
end $a$;$q$;
    raise exception 'FALHOU T6: rodou 2x';
  exception when others then
    if sqlerrm not like '%já está aplicado%' then raise exception 'FALHOU T6: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T6 rodar 2x recusado; ';

  -- T7
  execute $q$do $r$
declare v_def text;
begin
  if to_regclass('private.lvperm1_backup') is null then raise exception 'LV_PERM_1 não está aplicado'; end if;
  select def into v_def from private.lvperm1_backup where fname = 'private.v39_list_life_home__d5raw(uuid)';
  if v_def is null then raise exception 'LV_PERM_1_reverter: cópia não encontrada'; end if;
  execute v_def;                                                -- a leitura volta como era (antes de tirar a regra que ela usa)
  drop function private.v39_lv_pode_ver(uuid, uuid);
  drop table private.lvperm1_backup;
end $r$;$q$;
  update t_u set depois = pg_temp.g_como(au, format(
    $s$select coalesce(string_agg(x->>'personId', ',' order by x->>'personId'), '') from jsonb_array_elements(app.v39_list_life_home(%L::uuid)) x$s$, v_ch));
  if exists (select 1 from t_u where depois <> antes) then raise exception 'FALHOU T7: reverter não voltou como era'; end if;
  if to_regprocedure('private.v39_lv_pode_ver(uuid,uuid)') is not null then raise exception 'FALHOU T7: regra ficou'; end if;
  v_res := v_res || 'T7 reverter volta como era (' || (select count(*) from t_u) || ' usuários)';

  raise exception 'TESTE LV_PERM_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
