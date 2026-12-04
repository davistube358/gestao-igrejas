-- PERFIS_FIM_A_teste_rollback: aplica a PERFIS_FIM_A e prova que NINGUÉM muda de acesso, e que o ajuste em Módulos e níveis passa a valer:
--   R1  cada usuário da igreja (mais um voluntário que recebe, só nesta transação, Secretaria, Tesouraria e Profissional de saúde)
--       × cada permissão ativa: app.has_permission, private.v39_pode e (Financeiro) private.v39_fin_has antes e depois: idênticos;
--       exceção esperada: nas 11 funções que já estavam em Módulos e níveis, app.has_permission passa a responder igual à regra única
--       (private.v39_pode, que as telas já usam). Ex.: Criar/Editar culto para Pastor e Secretaria;
--       nos módulos da tela Início (app.v39_my_module_access), o "do perfil" passa a ser: perfil nas funções fora de Módulos e níveis
--       ou regra única nas de dentro (igual ao menu, v39_my_menu); o resto do menu (equipe, exceção) fica idêntico;
--       e os módulos do menu (app.v39_my_module_access) iguais;
--   R2  59 funções novas em Módulos e níveis, padrão para 5 níveis e 3 adicionais, Financeiro e Usuários prontos;
--   R3  a tela Módulos e níveis (master) mostra as funções do Financeiro;
--   R4  o ajuste em Módulos e níveis vale na hora (has_permission, v39_fin_has e v39_pode): ligar o Financeiro e uma função dele
--       no nível Líder; desligar uma função do Financeiro na Secretaria — cada um num bloco que se desfaz;
--   R5  rodar 2x é recusado;
--   R6  o reverter volta idêntico (mesmas respostas do R1 antes).
-- Gerado a partir de PERFIS_FIM_A_aplicar.sql e PERFIS_FIM_A_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE PERFIS_FIM_A CONCLUIDO (nada foi gravado): R1 ... R6
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_vol record; v_pas record; v_lid record; v_sec record; v_res text := ''; v_n int; v_d int; v_x text; v_cod text;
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
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;

  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.id uid, cua.id cua,
           (select string_agg(ap.code, ',' order by ap.code) from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())) perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  if v_master is null then raise exception 'TESTE PERFIS_FIM_A: nenhum master com conta na igreja'; end if;
  select * into v_vol from t_us where perfis like '%volunteer_level%' and perfis not similar to '%(master|pastor|secretary|treasury|health_professional)%' limit 1;
  if v_vol.au is null then raise exception 'TESTE PERFIS_FIM_A: nenhum voluntário sem adicional para simular'; end if;
  select * into v_pas from t_us where perfis like '%pastor%' and perfis not like '%master%' limit 1;

  -- voluntário com os 3 adicionais (só nesta transação), para o R1 cobrir Tesouraria e Profissional de saúde
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
  select v_vol.cua, id, 'teste PERFIS_FIM_A' from app.access_profiles where church_id is null and code in ('secretary', 'treasury', 'health_professional');

  create temp table t_perm on commit drop as select code, module_code from app.permissions where is_active;
  create temp table t_sonda (au text, p text, hp text, vp text, fh text) on commit drop;
  create temp table t_antes on commit drop as select * from t_sonda where false;
  create temp table t_ja on commit drop as select p.code from app.access_module_functions f join app.permissions p on p.id = f.permission_id;

  -- ANTES

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), Financeiro também por v39_fin_has, e os módulos do menu
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp, fh)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code)),
         case when p.module_code = 'financial' then pg_temp.g_sub(u.au, format('select private.v39_fin_has(%L::uuid, %L)::text', v_ch, p.code)) end
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#mod:' || (e->>'modulo'), e->>'doPerfil', coalesce(e->>'doMinisterio', '') || '|' || coalesce(e->>'excecao', '')
    from t_us u cross join lateral jsonb_array_elements(pg_temp.g_sub(u.au, format('select app.v39_my_module_access(%L::uuid)::text', v_ch))::jsonb) e;

  if exists (select 1 from t_sonda where hp like 'X:%' or vp like 'X:%' or fh like 'X:%') then
    raise exception 'TESTE PERFIS_FIM_A: sonda antes falhou: %', (select coalesce(hp, '') || ' ' || coalesce(vp, '') || ' ' || coalesce(fh, '') from t_sonda where hp like 'X:%' or vp like 'X:%' or fh like 'X:%' limit 1);
  end if;
  insert into t_antes select * from t_sonda;

  execute $q$do $a$
declare
  v_def text; v_novo text; v_n int;
  v_lv text[] := array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor'];
  v_ad text[] := array['secretary', 'treasury', 'health_professional'];
  v_hp_de   text := $p$  if v_override_allow then$p$;
  v_hp_para text := $p$  if not v_override_allow and exists (select 1 from app.access_module_functions f where f.permission_id = v_permission_id) then return private.v39_pode(p_church_id, p_permission_code); end if;   -- PERFIS_FIM_A: função de Módulos e níveis
  if v_override_allow then$p$;
  v_ma_de   text := $p$and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,$p$;
  v_ma_para text := $p$and (upa.valid_until is null or upa.valid_until > now())) and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id) or (exists (select 1 from app.access_module_functions f where f.permission_id = p.id) and private.v39_pode(p_church_id, p.code))) do_perfil,   -- PERFIS_FIM_A$p$;
begin
  if to_regclass('private.perfis_fim_a_backup') is not null then raise exception 'PERFIS_FIM_A já está aplicado'; end if;
  if to_regclass('app.access_module_functions') is null or to_regprocedure('private.v39_adic_permite(uuid,text,uuid)') is null then
    raise exception 'PERFIS_FIM_A precisa da ACESSO_MOD_2 e da ADIC_1 aplicadas';
  end if;
  if exists (select 1 from app.level_modules where church_id is not null) then
    raise exception 'PERFIS_FIM_A: há módulo ligado/desligado por igreja; conferir antes (o padrão foi calculado sem isso)';
  end if;

  create table private.perfis_fim_a_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.perfis_fim_a_backup from public, anon, authenticated;

  -- 1. funções que entram em Módulos e níveis
  create temp table t_pfa on commit drop as
  select p.id, p.code,
         case when p.module_code = 'financial' then 'financial' when p.module_code = 'people' then 'pessoas'
              when p.module_code = 'events' then 'cultos' else 'access' end as module_code,
         (p.module_code in ('access', 'auth') or p.code = 'people.merge') as critical   -- Financeiro não é crítico: a Tesouraria segue ajustável (ADIC_1)
    from app.permissions p
   where p.is_active and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id)
     and (p.module_code = 'financial'
          or p.code in ('people.create', 'people.merge', 'people.photo.manage', 'people.view',
                        'events.create', 'events.financial.report', 'events.participants.manage', 'events.update', 'events.view',
                        'access.approve', 'access.manage', 'access.request.view', 'access.user.change_profile', 'access.user.reactivate',
                        'access.user.suspend', 'access.user.view', 'auth.user.correct_login', 'auth.user.reset_password'));
  select count(*) into v_n from t_pfa;
  if v_n <> 59 then raise exception 'PERFIS_FIM_A: esperava 59 funções, achei %', v_n; end if;

  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select module_code, id, null, 100 + 10 * row_number() over (partition by module_code order by code), critical from t_pfa;

  -- 2. padrão do sistema por nível e por módulo adicional = o perfil antigo (nível: + Voluntário base)
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, t.id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = t.id and pp.effect = 'allow' and ap.church_id is null
                    and (ap.code = l.code or (l.code = any (v_lv) and ap.code = 'volunteer'))),
         'PERFIS_FIM_A: padrão = o que o perfil antigo dava'
    from t_pfa t cross join unnest(v_lv || v_ad) l(code)
   where not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = t.id);

  -- 3. módulo ligado no nível quando o nível passa a ter alguma função dele (hoje: só confere; nenhum nível muda)
  insert into private.perfis_fim_a_backup (fname, def)
  select 'level_modules', coalesce(jsonb_agg(jsonb_build_object('level', x.level_code, 'module', x.module_code)), '[]'::jsonb)::text
    from app.level_modules x
   where x.church_id is null and not x.enabled and x.level_code = any (v_lv)
     and exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                  where d.church_id is null and d.level_code = x.level_code and t.module_code = x.module_code and d.allowed);
  update app.level_modules x set enabled = true
   where x.church_id is null and not x.enabled and x.level_code = any (v_lv)
     and exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                  where d.church_id is null and d.level_code = x.level_code and t.module_code = x.module_code and d.allowed);

  insert into private.perfis_fim_a_backup (fname, def)
  select 'access_modules_ready', coalesce(jsonb_agg(code), '[]'::jsonb)::text from app.access_modules where code in ('financial', 'access') and not ready;
  update app.access_modules set ready = true where code in ('financial', 'access');

  -- 4a. app.has_permission responde por v39_pode nas funções de Módulos e níveis
  v_def := pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_hp_de, ''))) / length(v_hp_de) <> 1 then raise exception 'PERFIS_FIM_A: app.has_permission mudou'; end if;
  insert into private.perfis_fim_a_backup (fname, def) values ('app.has_permission(text,uuid,text,uuid)', v_def);
  execute replace(v_def, v_hp_de, v_hp_para);

  -- 4b. Financeiro: private.v39_fin_has vira porta da regra única (a regra antiga fica como private.v39_fin_has__pfa)
  v_def := pg_get_functiondef('private.v39_fin_has(uuid,text)'::regprocedure);
  insert into private.perfis_fim_a_backup (fname, def) values ('private.v39_fin_has(uuid,text)', v_def);
  v_novo := replace(v_def, 'FUNCTION private.v39_fin_has(', 'FUNCTION private.v39_fin_has__pfa(');
  if v_novo = v_def then raise exception 'PERFIS_FIM_A: private.v39_fin_has mudou'; end if;
  execute v_novo;
  execute 'revoke all on function private.v39_fin_has__pfa(uuid, text) from public, anon, authenticated';
  execute $ddl$
    create or replace function private.v39_fin_has(p_church_id uuid, p_code text) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
      select case when exists (select 1 from app.access_module_functions f join app.permissions p on p.id = f.permission_id where p.code = p_code)
                  then private.v39_pode(p_church_id, p_code)          -- PERFIS_FIM_A: Financeiro em Módulos e níveis
                  else private.v39_fin_has__pfa(p_church_id, p_code) end
    $f$
  $ddl$;

  -- 4c. módulos do menu (app.v39_my_module_access)
  v_def := pg_get_functiondef('app.v39_my_module_access(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_ma_de, ''))) / length(v_ma_de) <> 1 then raise exception 'PERFIS_FIM_A: app.v39_my_module_access mudou'; end if;
  insert into private.perfis_fim_a_backup (fname, def) values ('app.v39_my_module_access(uuid)', v_def);
  execute replace(v_def, v_ma_de, v_ma_para);
  drop table t_pfa;
end $a$;$q$;

  -- R1

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), Financeiro também por v39_fin_has, e os módulos do menu
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp, fh)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code)),
         case when p.module_code = 'financial' then pg_temp.g_sub(u.au, format('select private.v39_fin_has(%L::uuid, %L)::text', v_ch, p.code)) end
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#mod:' || (e->>'modulo'), e->>'doPerfil', coalesce(e->>'doMinisterio', '') || '|' || coalesce(e->>'excecao', '')
    from t_us u cross join lateral jsonb_array_elements(pg_temp.g_sub(u.au, format('select app.v39_my_module_access(%L::uuid)::text', v_ch))::jsonb) e;

  create temp table t_esp on commit drop as
  select u.au, '#mod:' || m.module_code as p,
         (exists (select 1 from app.profile_permissions pp join app.user_profile_assignments upa on upa.profile_id = pp.profile_id
                    join app.permissions p on p.id = pp.permission_id
                   where upa.church_user_access_id = u.cua and p.module_code = m.module_code and coalesce(p.is_active, true)
                     and coalesce(pp.effect, 'allow') <> 'deny' and (upa.valid_until is null or upa.valid_until > now())
                     and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id))
          or exists (select 1 from t_sonda x join app.permissions p on p.code = x.p join app.access_module_functions f on f.permission_id = p.id
                      where x.au = u.au and p.module_code = m.module_code and x.vp = 'true'))::text as esperado
    from t_us u cross join (select distinct module_code from app.permissions where coalesce(is_active, true) and module_code is not null) m;
  select count(*) into v_n from t_sonda;
  select count(*) into v_d from t_sonda s join t_antes a on a.au = s.au and a.p = s.p
   where s.hp is distinct from (case when s.p like '#mod:%' then (select e.esperado from t_esp e where e.au = s.au and e.p = s.p) when s.p in (select code from t_ja) then a.vp else a.hp end) or s.vp is distinct from a.vp or s.fh is distinct from a.fh;
  if v_d > 0 or v_n <> (select count(*) from t_antes) then
    select string_agg(s.p || ' [' || coalesce(t.perfis, '') || '] hp ' || coalesce(a.hp, '-') || '>' || coalesce(s.hp, '-') || ' vp ' || coalesce(a.vp, '-') || '>' || coalesce(s.vp, '-')
                      || ' fh ' || coalesce(a.fh, '-') || '>' || coalesce(s.fh, '-'), ' | ')
      into v_x from (select s.* from t_sonda s join t_antes a on a.au = s.au and a.p = s.p
                      where s.hp is distinct from (case when s.p like '#mod:%' then (select e.esperado from t_esp e where e.au = s.au and e.p = s.p) when s.p in (select code from t_ja) then a.vp else a.hp end) or s.vp is distinct from a.vp or s.fh is distinct from a.fh limit 6) s
      join t_antes a on a.au = s.au and a.p = s.p join t_us t on t.au = s.au;
    raise exception 'FALHOU R1: % resposta(s) mudaram: %', v_d, v_x;
  end if;
  v_res := v_res || 'R1 ' || v_n || ' respostas iguais (' || (select count(*) from t_us) || ' usuários; ' ||
    (select count(*) from t_sonda s join t_antes a on a.au = s.au and a.p = s.p where s.p in (select code from t_ja) and s.hp is distinct from a.hp) ||
    ' resposta(s) da regra antiga e ' ||
    (select count(*) from t_sonda s join t_antes a on a.au = s.au and a.p = s.p where s.p like '#mod:%' and s.hp is distinct from a.hp) ||
    ' módulo(s) da tela Início passaram a seguir a regra única, como o menu); ';

  -- R2
  if (select count(*) from app.access_module_functions) <> 70
     or (select count(*) from app.level_permission_defaults where reason like 'PERFIS_FIM_A%') <> 59 * 8
     or not (select bool_and(ready) from app.access_modules where code in ('financial', 'access')) then
    raise exception 'FALHOU R2: funções %, padrão %', (select count(*) from app.access_module_functions), (select count(*) from app.level_permission_defaults where reason like 'PERFIS_FIM_A%');
  end if;
  v_res := v_res || 'R2 59 funções novas, padrão de 8 níveis/adicionais (pastor ' ||
    (select count(*) from app.level_permission_defaults d where d.reason like 'PERFIS_FIM_A%' and d.level_code = 'pastor' and d.allowed) || ', tesouraria ' ||
    (select count(*) from app.level_permission_defaults d where d.reason like 'PERFIS_FIM_A%' and d.level_code = 'treasury' and d.allowed) || ', voluntário ' ||
    (select count(*) from app.level_permission_defaults d where d.reason like 'PERFIS_FIM_A%' and d.level_code = 'volunteer_level' and d.allowed) || ' ligadas); ';

  -- R3
  v_x := pg_temp.g_como(v_master, format('select app.v39_level_functions_get(%L::uuid)::text', v_ch));
  if v_x like 'X:%' or v_x not like '%financial.reports.view%' then raise exception 'FALHOU R3: tela sem o Financeiro: %', left(v_x, 200); end if;
  v_res := v_res || 'R3 tela mostra o Financeiro; ';

  -- R4 (desfeito no fim de cada bloco). O nível Pastor é travado em Módulos e níveis (LEVEL_LOCKED), como na tela.
  -- R4a: o master liga o Financeiro e uma função dele para o nível Líder; o líder passa a ter na hora.
  select * into v_lid from t_us where perfis like '%leader%' and perfis not similar to '%(master|pastor|secretary|treasury)%' limit 1;
  if v_lid.au is null then
    v_res := v_res || 'R4a pulado (sem líder sem adicional); ';
  else
    select a.p into v_cod from t_antes a join app.permissions p on p.code = a.p
     where a.au = v_lid.au and p.module_code = 'financial' and a.fh = 'false' order by (a.p = 'financial.reports.view') desc, a.p limit 1;
    begin
      v_x := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', 'financial', 'teste PERFIS_FIM_A'));
      if v_x like 'X:%' then raise exception 'FALHOU R4a: ligar o Financeiro no Líder recusado: %', v_x; end if;
      v_x := pg_temp.g_como(v_master, format('select app.v39_level_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'leader', v_cod, 'teste PERFIS_FIM_A'));
      if v_x like 'X:%' then raise exception 'FALHOU R4a: ligar % no Líder recusado: %', v_cod, v_x; end if;
      if pg_temp.g_sub(v_lid.au, format('select app.has_permission(%L, %L::uuid)::text', v_cod, v_ch)) <> 'true'
         or pg_temp.g_sub(v_lid.au, format('select private.v39_fin_has(%L::uuid, %L)::text', v_ch, v_cod)) <> 'true'
         or pg_temp.g_sub(v_lid.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, v_cod)) <> 'true' then
        raise exception 'FALHOU R4a: ligar % no Líder em Módulos e níveis não valeu', v_cod;
      end if;
      raise exception 'R4_OK';
    exception when others then
      if sqlerrm <> 'R4_OK' then raise; end if;
    end;
    v_res := v_res || 'R4a ligar ' || v_cod || ' no Líder vale na hora; ';
  end if;
  -- R4b: o master desliga uma função do Financeiro na Secretaria (módulo adicional); quem é só Secretaria perde na hora.
  select * into v_sec from t_us where perfis like '%secretary%' and perfis not similar to '%(master|pastor|treasury)%' and au <> v_vol.au limit 1;
  v_cod := null;
  if v_sec.au is not null then
    select a.p into v_cod from t_antes a join app.permissions p on p.code = a.p
     where a.au = v_sec.au and p.module_code = 'financial' and a.fh = 'true' order by a.p limit 1;
  end if;
  if v_cod is null then
    v_res := v_res || 'R4b pulado (sem secretaria com função do Financeiro); ';
  else
    begin
      v_x := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'secretary', v_cod, 'teste PERFIS_FIM_A'));
      if v_x like 'X:%' then raise exception 'FALHOU R4b: desligar % na Secretaria recusado: %', v_cod, v_x; end if;
      if pg_temp.g_sub(v_sec.au, format('select app.has_permission(%L, %L::uuid)::text', v_cod, v_ch)) <> 'false'
         or pg_temp.g_sub(v_sec.au, format('select private.v39_fin_has(%L::uuid, %L)::text', v_ch, v_cod)) <> 'false'
         or pg_temp.g_sub(v_sec.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, v_cod)) <> 'false' then
        raise exception 'FALHOU R4b: desligar % na Secretaria não valeu', v_cod;
      end if;
      raise exception 'R4_OK';
    exception when others then
      if sqlerrm <> 'R4_OK' then raise; end if;
    end;
    v_res := v_res || 'R4b desligar ' || v_cod || ' na Secretaria vale na hora; ';
  end if;

  -- R5
  begin
    execute $q$do $a$
declare
  v_def text; v_novo text; v_n int;
  v_lv text[] := array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor'];
  v_ad text[] := array['secretary', 'treasury', 'health_professional'];
  v_hp_de   text := $p$  if v_override_allow then$p$;
  v_hp_para text := $p$  if not v_override_allow and exists (select 1 from app.access_module_functions f where f.permission_id = v_permission_id) then return private.v39_pode(p_church_id, p_permission_code); end if;   -- PERFIS_FIM_A: função de Módulos e níveis
  if v_override_allow then$p$;
  v_ma_de   text := $p$and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,$p$;
  v_ma_para text := $p$and (upa.valid_until is null or upa.valid_until > now())) and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id) or (exists (select 1 from app.access_module_functions f where f.permission_id = p.id) and private.v39_pode(p_church_id, p.code))) do_perfil,   -- PERFIS_FIM_A$p$;
begin
  if to_regclass('private.perfis_fim_a_backup') is not null then raise exception 'PERFIS_FIM_A já está aplicado'; end if;
  if to_regclass('app.access_module_functions') is null or to_regprocedure('private.v39_adic_permite(uuid,text,uuid)') is null then
    raise exception 'PERFIS_FIM_A precisa da ACESSO_MOD_2 e da ADIC_1 aplicadas';
  end if;
  if exists (select 1 from app.level_modules where church_id is not null) then
    raise exception 'PERFIS_FIM_A: há módulo ligado/desligado por igreja; conferir antes (o padrão foi calculado sem isso)';
  end if;

  create table private.perfis_fim_a_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.perfis_fim_a_backup from public, anon, authenticated;

  -- 1. funções que entram em Módulos e níveis
  create temp table t_pfa on commit drop as
  select p.id, p.code,
         case when p.module_code = 'financial' then 'financial' when p.module_code = 'people' then 'pessoas'
              when p.module_code = 'events' then 'cultos' else 'access' end as module_code,
         (p.module_code in ('access', 'auth') or p.code = 'people.merge') as critical   -- Financeiro não é crítico: a Tesouraria segue ajustável (ADIC_1)
    from app.permissions p
   where p.is_active and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id)
     and (p.module_code = 'financial'
          or p.code in ('people.create', 'people.merge', 'people.photo.manage', 'people.view',
                        'events.create', 'events.financial.report', 'events.participants.manage', 'events.update', 'events.view',
                        'access.approve', 'access.manage', 'access.request.view', 'access.user.change_profile', 'access.user.reactivate',
                        'access.user.suspend', 'access.user.view', 'auth.user.correct_login', 'auth.user.reset_password'));
  select count(*) into v_n from t_pfa;
  if v_n <> 59 then raise exception 'PERFIS_FIM_A: esperava 59 funções, achei %', v_n; end if;

  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select module_code, id, null, 100 + 10 * row_number() over (partition by module_code order by code), critical from t_pfa;

  -- 2. padrão do sistema por nível e por módulo adicional = o perfil antigo (nível: + Voluntário base)
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, t.id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = t.id and pp.effect = 'allow' and ap.church_id is null
                    and (ap.code = l.code or (l.code = any (v_lv) and ap.code = 'volunteer'))),
         'PERFIS_FIM_A: padrão = o que o perfil antigo dava'
    from t_pfa t cross join unnest(v_lv || v_ad) l(code)
   where not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = t.id);

  -- 3. módulo ligado no nível quando o nível passa a ter alguma função dele (hoje: só confere; nenhum nível muda)
  insert into private.perfis_fim_a_backup (fname, def)
  select 'level_modules', coalesce(jsonb_agg(jsonb_build_object('level', x.level_code, 'module', x.module_code)), '[]'::jsonb)::text
    from app.level_modules x
   where x.church_id is null and not x.enabled and x.level_code = any (v_lv)
     and exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                  where d.church_id is null and d.level_code = x.level_code and t.module_code = x.module_code and d.allowed);
  update app.level_modules x set enabled = true
   where x.church_id is null and not x.enabled and x.level_code = any (v_lv)
     and exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                  where d.church_id is null and d.level_code = x.level_code and t.module_code = x.module_code and d.allowed);

  insert into private.perfis_fim_a_backup (fname, def)
  select 'access_modules_ready', coalesce(jsonb_agg(code), '[]'::jsonb)::text from app.access_modules where code in ('financial', 'access') and not ready;
  update app.access_modules set ready = true where code in ('financial', 'access');

  -- 4a. app.has_permission responde por v39_pode nas funções de Módulos e níveis
  v_def := pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_hp_de, ''))) / length(v_hp_de) <> 1 then raise exception 'PERFIS_FIM_A: app.has_permission mudou'; end if;
  insert into private.perfis_fim_a_backup (fname, def) values ('app.has_permission(text,uuid,text,uuid)', v_def);
  execute replace(v_def, v_hp_de, v_hp_para);

  -- 4b. Financeiro: private.v39_fin_has vira porta da regra única (a regra antiga fica como private.v39_fin_has__pfa)
  v_def := pg_get_functiondef('private.v39_fin_has(uuid,text)'::regprocedure);
  insert into private.perfis_fim_a_backup (fname, def) values ('private.v39_fin_has(uuid,text)', v_def);
  v_novo := replace(v_def, 'FUNCTION private.v39_fin_has(', 'FUNCTION private.v39_fin_has__pfa(');
  if v_novo = v_def then raise exception 'PERFIS_FIM_A: private.v39_fin_has mudou'; end if;
  execute v_novo;
  execute 'revoke all on function private.v39_fin_has__pfa(uuid, text) from public, anon, authenticated';
  execute $ddl$
    create or replace function private.v39_fin_has(p_church_id uuid, p_code text) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
      select case when exists (select 1 from app.access_module_functions f join app.permissions p on p.id = f.permission_id where p.code = p_code)
                  then private.v39_pode(p_church_id, p_code)          -- PERFIS_FIM_A: Financeiro em Módulos e níveis
                  else private.v39_fin_has__pfa(p_church_id, p_code) end
    $f$
  $ddl$;

  -- 4c. módulos do menu (app.v39_my_module_access)
  v_def := pg_get_functiondef('app.v39_my_module_access(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_ma_de, ''))) / length(v_ma_de) <> 1 then raise exception 'PERFIS_FIM_A: app.v39_my_module_access mudou'; end if;
  insert into private.perfis_fim_a_backup (fname, def) values ('app.v39_my_module_access(uuid)', v_def);
  execute replace(v_def, v_ma_de, v_ma_para);
  drop table t_pfa;
end $a$;$q$;
    raise exception 'FALHOU R5: rodou 2x';
  exception when others then
    if sqlerrm not like '%já está aplicado%' then raise exception 'FALHOU R5: %', sqlerrm; end if;
  end;
  v_res := v_res || 'R5 rodar 2x recusado; ';

  -- R6
  execute $q$do $r$
declare r record; v_lm jsonb; v_ready jsonb;
begin
  if to_regclass('private.perfis_fim_a_backup') is null then raise exception 'PERFIS_FIM_A não está aplicado'; end if;
  if (select count(*) from private.perfis_fim_a_backup where fname like '%(%') <> 3 then raise exception 'PERFIS_FIM_A_reverter: cópia incompleta'; end if;

  create temp table t_pfa on commit drop as
  select permission_id id from app.level_permission_defaults where church_id is null and reason like 'PERFIS_FIM_A%' group by permission_id;
  if (select count(*) from t_pfa) <> 59 then raise exception 'PERFIS_FIM_A_reverter: esperava 59 funções, achei %', (select count(*) from t_pfa); end if;
  if exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
              where d.church_id is not null and coalesce(d.reason, '') not like 'ADIC_1%'
                and d.updated_at > (select min(saved_at) from private.perfis_fim_a_backup))
     or exists (select 1 from app.level_permission_defaults d join t_pfa t on t.id = d.permission_id
                 where d.church_id is null and coalesce(d.reason, '') not like 'PERFIS_FIM_A%')
     or exists (select 1 from app.level_permission_changes c join t_pfa t on t.id = c.permission_id
                 where c.changed_at > (select min(saved_at) from private.perfis_fim_a_backup)) then
    raise exception 'PERFIS_FIM_A_reverter: o master já ajustou alguma dessas funções em Módulos e níveis. Reverter apagaria esse ajuste.';
  end if;

  -- 1. funções como eram (a porta nova do Financeiro sai antes da cópia da regra antiga)
  for r in select * from private.perfis_fim_a_backup where fname like '%(%' order by fname loop
    execute r.def;
  end loop;
  drop function private.v39_fin_has__pfa(uuid, text);

  -- 2. módulos ligados e "pronto" como eram
  select def::jsonb into v_lm from private.perfis_fim_a_backup where fname = 'level_modules';
  update app.level_modules x set enabled = false
   where x.church_id is null and exists (select 1 from jsonb_array_elements(v_lm) e where e->>'level' = x.level_code and e->>'module' = x.module_code);
  select def::jsonb into v_ready from private.perfis_fim_a_backup where fname = 'access_modules_ready';
  update app.access_modules set ready = false where code in (select jsonb_array_elements_text(v_ready));

  -- 3. padrão por nível e funções que a PERFIS_FIM_A criou
  delete from app.level_permission_defaults d using t_pfa t where d.permission_id = t.id and d.church_id is null and d.reason like 'PERFIS_FIM_A%';
  delete from app.access_module_functions f using t_pfa t where f.permission_id = t.id;

  drop table private.perfis_fim_a_backup;
  drop table t_pfa;
end $r$;$q$;

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), Financeiro também por v39_fin_has, e os módulos do menu
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp, fh)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code)),
         case when p.module_code = 'financial' then pg_temp.g_sub(u.au, format('select private.v39_fin_has(%L::uuid, %L)::text', v_ch, p.code)) end
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#mod:' || (e->>'modulo'), e->>'doPerfil', coalesce(e->>'doMinisterio', '') || '|' || coalesce(e->>'excecao', '')
    from t_us u cross join lateral jsonb_array_elements(pg_temp.g_sub(u.au, format('select app.v39_my_module_access(%L::uuid)::text', v_ch))::jsonb) e;

  select count(*) into v_d from t_sonda s join t_antes a on a.au = s.au and a.p = s.p
   where s.hp is distinct from a.hp or s.vp is distinct from a.vp or s.fh is distinct from a.fh;
  if v_d > 0 then raise exception 'FALHOU R6: reverter mudou % resposta(s)', v_d; end if;
  if (select count(*) from app.access_module_functions) <> 11 then raise exception 'FALHOU R6: funções não voltaram'; end if;
  v_res := v_res || 'R6 reverter volta idêntico';

  raise exception 'TESTE PERFIS_FIM_A CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
