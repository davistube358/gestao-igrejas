-- PERFIS_FIM_B_teste_rollback: aplica a PERFIS_FIM_B e prova:
--   R1  cada usuário ativo da igreja × cada permissão ativa: app.has_permission e private.v39_pode iguais antes e depois;
--       chaves do menu e funções (v39_my_functions) iguais, salvo em quem tinha um dos perfis retirados (listado);
--   R2  as atribuições de Músico, Professor, Mídia, Intercessão e Líder de GC à mão foram encerradas, cada uma com registro em
--       access_history e na auditoria; os 4 perfis inativos; nenhum perfil padrão de ministério ativo;
--   R3  tela antiga, "+ Novo perfil" e perfis padrão recusam; Líder de GC à mão recusado; cadastro e liberação ignoram p_perfis;
--   R4  ficha de outro usuário (v39_user_module_access, master) = o que o próprio usuário vê (v39_my_module_access), módulo a módulo;
--   R5  rodar 2x é recusado;
--   R6  o reverter volta idêntico (respostas, atribuições, perfis, perfis padrão e as 7 funções).
-- Gerado a partir de PERFIS_FIM_B_aplicar.sql e PERFIS_FIM_B_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE PERFIS_FIM_B CONCLUIDO (nada foi gravado): R1 ... R6
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_alvo record; v_res text := ''; v_n0 int; v_mdp0 int; v_d int; v_x text; v_y text;
begin
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 200); end;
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
  if v_master is null then raise exception 'TESTE PERFIS_FIM_B: nenhum master com conta na igreja'; end if;
  select * into v_alvo from t_us where perfis not like '%master%' order by (perfis like '%gc_area%') limit 1;

  -- o que existe antes
  create temp table t_upa0 on commit drop as
    select upa.id, upa.valid_until, cua.user_account_id uid from app.user_profile_assignments upa
      join app.access_profiles ap on ap.id = upa.profile_id and ap.church_id is null join app.church_user_access cua on cua.id = upa.church_user_access_id
     where ap.code in ('musician', 'teacher', 'media', 'intercession', 'gc_area') and (upa.valid_until is null or upa.valid_until > now());
  select count(*) into v_n0 from t_upa0;
  select count(*) into v_mdp0 from app.ministry_default_profiles where is_active;
  create temp table t_fn0 on commit drop as
    select f, md5(pg_get_functiondef(f::regprocedure)) h from unnest(array['app.v39_access_approve_v2(uuid,uuid,text,uuid,uuid,text,text,jsonb)', 'private.v39_signup_profiles_apply(uuid,uuid,jsonb)',
      'app.v39_ministry_default_profiles_set(uuid,uuid,text[],text[])', 'app.v39_profile_custom_save(uuid,jsonb)',
      'app.v39_set_profile_permissions(uuid,text,jsonb,text)', 'app.v39_user_profile_set(uuid,uuid,text,uuid,boolean,text)', 'app.v39_user_module_access(uuid,uuid)']) f;

  create temp table t_perm on commit drop as select code from app.permissions where is_active;
  create temp table t_sonda (au text, p text, hp text, vp text) on commit drop;
  create temp table t_antes on commit drop as select * from t_sonda where false;

  -- ANTES

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), chaves do menu e funções (Líder de GC etc.)
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code))
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#menu:' || e.key, e.value::text, null
    from t_us u cross join lateral jsonb_each(coalesce(nullif(pg_temp.g_sub(u.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)), 'OK'), '{}')::jsonb -> 'chaves') e;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#funcoes', pg_temp.g_sub(u.au, format('select app.v39_my_functions(%L::uuid)::text', v_ch)), null from t_us u;

  if exists (select 1 from t_sonda where hp like 'X:%' or vp like 'X:%') then
    raise exception 'TESTE PERFIS_FIM_B: sonda antes falhou: %', (select p || ' ' || coalesce(hp, '') || ' ' || coalesce(vp, '') from t_sonda where hp like 'X:%' or vp like 'X:%' limit 1);
  end if;
  insert into t_antes select * from t_sonda;

  execute $q$do $a$
declare
  v_def text; v_novo text; v_n int; r record;
  v_mot text := 'PERFIS_FIM_B: perfil retirado (o acesso vem da equipe do ministério, do vínculo com o GC ou de Módulos e níveis). Decisão do Diogo, 03-04/12/2026';
begin
  if to_regclass('private.perfis_fim_b_backup') is not null then raise exception 'PERFIS_FIM_B já está aplicado'; end if;
  if to_regprocedure('private.v39_pode_conta(uuid,uuid,text)') is null then raise exception 'PERFIS_FIM_B precisa da INST_PERM_1 aplicada'; end if;

  create table private.perfis_fim_b_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.perfis_fim_b_backup from public, anon, authenticated;

  -- 1. encerrar as atribuições (com motivo)
  create temp table t_fim on commit drop as
  select upa.id, upa.church_user_access_id cua, cua.church_id, cua.user_account_id uid, ap.code, upa.valid_until
    from app.user_profile_assignments upa
    join app.access_profiles ap on ap.id = upa.profile_id and ap.church_id is null
    join app.church_user_access cua on cua.id = upa.church_user_access_id
   where ap.code in ('musician', 'teacher', 'media', 'intercession', 'gc_area')
     and (upa.valid_until is null or upa.valid_until > now());
  select count(*) into v_n from t_fim;
  if v_n > 20 then raise exception 'PERFIS_FIM_B: % atribuições para encerrar (esperado até 8); conferir antes', v_n; end if;
  insert into private.perfis_fim_b_backup (fname, def)
  select 'assignments', coalesce(jsonb_agg(jsonb_build_object('id', id, 'valid_until', valid_until)), '[]'::jsonb)::text from t_fim;
  update app.user_profile_assignments upa set valid_until = now() from t_fim t where t.id = upa.id;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_removed', t.church_id, t.cua, t.uid, null, v_mot,
         jsonb_build_object('profile', t.code, 'assignment_id', t.id, 'origem', 'PERFIS_FIM_B')
    from t_fim t;

  -- 2. perfis inativos
  insert into private.perfis_fim_b_backup (fname, def)
  select 'profiles', coalesce(jsonb_agg(code), '[]'::jsonb)::text from app.access_profiles
   where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active;
  update app.access_profiles set is_active = false,
         description = left(coalesce(description, '') || ' [Inativado na PERFIS_FIM_B (04/12/2026): o acesso vem da equipe do ministério.]', 500)
   where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active;

  -- 3. perfis padrão do ministério
  insert into private.perfis_fim_b_backup (fname, def)
  select 'ministry_default_profiles', coalesce(jsonb_agg(id), '[]'::jsonb)::text from app.ministry_default_profiles where is_active;
  update app.ministry_default_profiles set is_active = false where is_active;

  -- 4. funções (troca de texto conferida: cada trecho aparece uma vez)
  for r in select * from (values
      ('app.v39_access_approve_v2(uuid,uuid,text,uuid,uuid,text,text,jsonb)',
       $p$if p_perfis is not null and jsonb_typeof(p_perfis) = 'array' then$p$,
       $p$if false and p_perfis is not null and jsonb_typeof(p_perfis) = 'array' then   /* PERFIS_FIM_B: perfis padrão do ministério saíram */$p$),
      ('private.v39_signup_profiles_apply(uuid,uuid,jsonb)',
       $p$if p_perfis is null or jsonb_typeof(p_perfis) <> 'array' then return 0; end if;$p$,
       $p$if true then return 0; end if;   /* PERFIS_FIM_B: o cadastro não soma perfis ("Como você serve?" saiu) */$p$),
      ('app.v39_ministry_default_profiles_set(uuid,uuid,text[],text[])',
       $p$if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;$p$,
       $p$if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  perform app.raise_domain_error('DEFAULT_PROFILES_RETIRED', 'Os perfis padrao do ministerio sairam: a equipe da o acesso do ministerio e o adicional e dado na ficha do usuario');   /* PERFIS_FIM_B */$p$),
      ('app.v39_profile_custom_save(uuid,jsonb)',
       $p$if v_nome is null or length(v_nome) < 2 then$p$,
       $p$perform app.raise_domain_error('PROFILE_CUSTOM_RETIRED', 'Perfil novo saiu: necessidade nova vira funcao num modulo (Modulos e niveis) ou no ministerio');   /* PERFIS_FIM_B */
 if v_nome is null or length(v_nome) < 2 then$p$),
      ('app.v39_set_profile_permissions(uuid,text,jsonb,text)',
       $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$,
       $p$perform app.raise_domain_error('PROFILES_SCREEN_RETIRED', 'A tela Niveis e perfis saiu: niveis e modulos adicionais se ajustam em Modulos e niveis');   /* PERFIS_FIM_B */
  if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$),
      ('app.v39_user_profile_set(uuid,uuid,text,uuid,boolean,text)',
       $p$if v_ap.id is null or v_ap.role_group <> 'funcao' then$p$,
       $p$if v_ap.id is null or v_ap.role_group <> 'funcao' or (v_ap.code = 'gc_area' and p_ligar) then   /* PERFIS_FIM_B: Líder de GC só pelo vínculo */$p$),
      ('app.v39_user_module_access(uuid,uuid)',
       $p$and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,$p$,
       $p$and (upa.valid_until is null or upa.valid_until > now())) and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id) or (exists (select 1 from app.access_module_functions f where f.permission_id = p.id) and private.v39_pode_conta(p_church_id, p_user_account_id, p.code))) do_perfil,   -- PERFIS_FIM_B: regra única, como o menu$p$)
    ) x(f, de, para) loop
    v_def := pg_get_functiondef(r.f::regprocedure);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'PERFIS_FIM_B: % mudou', r.f; end if;
    insert into private.perfis_fim_b_backup (fname, def) values (r.f, v_def);
    execute replace(v_def, r.de, r.para);
  end loop;

  perform private.v39_audit_log(t.church_id, 'authorization', 'user_function_removed', 'app', 'user_profile_assignments', t.cua::text, null,
           'standard', 'success', v_mot, jsonb_build_object('user_account_id', t.uid, 'profile', t.code, 'origem', 'PERFIS_FIM_B'))
    from t_fim t;
  drop table t_fim;
end $a$;$q$;

  -- R1 (esperado: só menu e funções de quem tinha um perfil retirado podem mudar)

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), chaves do menu e funções (Líder de GC etc.)
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code))
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#menu:' || e.key, e.value::text, null
    from t_us u cross join lateral jsonb_each(coalesce(nullif(pg_temp.g_sub(u.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)), 'OK'), '{}')::jsonb -> 'chaves') e;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#funcoes', pg_temp.g_sub(u.au, format('select app.v39_my_functions(%L::uuid)::text', v_ch)), null from t_us u;

  create temp table t_dif on commit drop as
  select coalesce(s.au, a.au) au, coalesce(s.p, a.p) p, a.hp ahp, s.hp shp, a.vp avp, s.vp svp,
         (coalesce(s.p, a.p) like '#%' and exists (select 1 from t_upa0 x join t_us u on u.uid = x.uid where u.au = coalesce(s.au, a.au))) esperado
    from t_sonda s full join t_antes a on a.au = s.au and a.p = s.p
   where s.au is null or a.au is null or s.hp is distinct from a.hp or s.vp is distinct from a.vp;
  select count(*) into v_d from t_dif where not coalesce(esperado, false);
  if v_d > 0 then
    select string_agg(coalesce(d.p, '?') || ' [' || coalesce(t.perfis, '') || '] ' || coalesce(d.ahp, '-') || '>' || coalesce(d.shp, '-') || ' vp ' || coalesce(d.avp, '-') || '>' || coalesce(d.svp, '-'), ' | ')
      into v_x from (select * from t_dif where not coalesce(esperado, false) limit 6) d left join t_us t on t.au = d.au;
    raise exception 'FALHOU R1: % resposta(s) mudaram: %', v_d, left(v_x, 600);
  end if;
  select string_agg(x, '; ') into v_y from (
    select '[' || coalesce(t.perfis, '') || '] ' || string_agg(case when d.p = '#funcoes' then 'funções ' || coalesce(d.ahp, '-') || ' > ' || coalesce(d.shp, '-')
                                                                   else replace(d.p, '#menu:', 'menu ') || ' ' || coalesce(d.ahp, '-') || '>' || coalesce(d.shp, '-') end, ', ') x
      from t_dif d left join t_us t on t.au = d.au where d.esperado group by t.perfis) q;
  v_res := v_res || 'R1 ' || (select count(*) from t_antes where p not like '#%') || ' respostas de permissão iguais (' || (select count(*) from t_us) ||
    ' usuários); mudanças em quem tinha perfil retirado: ' || coalesce(left(v_y, 700), 'nenhuma') || '; ';

  -- R2
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
              where ap.code in ('musician', 'teacher', 'media', 'intercession', 'gc_area') and (upa.valid_until is null or upa.valid_until > now()))
     or (select count(*) from app.access_history where metadata ->> 'origem' = 'PERFIS_FIM_B' and action = 'profile_removed' and reason like 'PERFIS_FIM_B:%') <> v_n0
     or (select count(*) from audit.events where metadata ->> 'origem' = 'PERFIS_FIM_B' and action = 'user_function_removed' and reason like 'PERFIS_FIM_B:%') <> v_n0
     or exists (select 1 from app.access_profiles where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active)
     or exists (select 1 from app.ministry_default_profiles where is_active) then
    raise exception 'FALHOU R2: histórico %, auditoria % (esperado %), perfis ativos %, perfis padrão ativos %',
      (select count(*) from app.access_history where metadata ->> 'origem' = 'PERFIS_FIM_B'), (select count(*) from audit.events where metadata ->> 'origem' = 'PERFIS_FIM_B'), v_n0,
      (select count(*) from app.access_profiles where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active),
      (select count(*) from app.ministry_default_profiles where is_active);
  end if;
  v_res := v_res || 'R2 ' || v_n0 || ' atribuições encerradas com histórico e auditoria (' ||
    (select string_agg(c || ' ' || n, ', ') from (select ap.code c, count(*) n from t_upa0 x join app.user_profile_assignments upa on upa.id = x.id join app.access_profiles ap on ap.id = upa.profile_id group by ap.code order by ap.code) q) ||
    '); 4 perfis inativos; ' || v_mdp0 || ' perfis padrão inativos; ';

  -- R3
  v_x := pg_temp.g_sub(v_master, format('select app.v39_set_profile_permissions(%L::uuid, %L, %L::jsonb, %L)::text', v_ch, 'leader', '[]', 'teste'));
  if v_x !~ '(PROFILES_SCREEN_RETIRED|Niveis e perfis saiu)' then raise exception 'FALHOU R3: tela antiga não recusou: %', v_x; end if;
  v_x := pg_temp.g_sub(v_master, format('select app.v39_profile_custom_save(%L::uuid, %L::jsonb)::text', v_ch, '{"nome":"Perfil teste"}'));
  if v_x !~ '(PROFILE_CUSTOM_RETIRED|Perfil novo saiu)' then raise exception 'FALHOU R3: + Novo perfil não recusou: %', v_x; end if;
  v_x := pg_temp.g_sub(v_master, format('select app.v39_ministry_default_profiles_set(%L::uuid, %L::uuid, %L::text[], %L::text[])::text', v_ch, gen_random_uuid(), '{volunteer}', '{}'));
  if v_x !~ '(DEFAULT_PROFILES_RETIRED|sairam)' then raise exception 'FALHOU R3: perfis padrão não recusou: %', v_x; end if;
  v_y := pg_temp.g_sub(v_master, format('select app.v39_user_profile_set(%L::uuid, %L::uuid, %L, null, true, %L)::text', v_ch, v_alvo.uid, 'gc_area', 'teste'));
  if v_y not like 'X:%' then raise exception 'FALHOU R3: Líder de GC dado à mão: %', v_y; end if;
  v_x := private.v39_signup_profiles_apply(gen_random_uuid(), v_ch, '["musician","volunteer"]'::jsonb)::text;
  if v_x <> '0' then raise exception 'FALHOU R3: cadastro somou perfis: %', v_x; end if;
  if pg_get_functiondef('app.v39_access_approve_v2(uuid,uuid,text,uuid,uuid,text,text,jsonb)'::regprocedure) not like '%if false and p_perfis%' then
    raise exception 'FALHOU R3: liberação ainda soma p_perfis';
  end if;
  v_res := v_res || 'R3 tela antiga, + Novo perfil e perfis padrão recusam; Líder de GC à mão recusado (' || left(v_y, 90) || '); cadastro e liberação ignoram p_perfis; ';

  -- R4 ficha de outro usuário = o que ele mesmo vê
  create temp table t_r4 on commit drop as
  select u.au, u.perfis, a.e ->> 'modulo' modulo, a.e ->> 'doPerfil' outro, b.e ->> 'doPerfil' proprio
    from t_us u
    cross join lateral (select jsonb_array_elements(pg_temp.g_sub(v_master, format('select app.v39_user_module_access(%L::uuid, %L::uuid)::text', v_ch, u.uid))::jsonb -> 'modulos') e) a
    left join lateral (select e from jsonb_array_elements(pg_temp.g_sub(u.au, format('select app.v39_my_module_access(%L::uuid)::text', v_ch))::jsonb) e) b
      on b.e ->> 'modulo' = a.e ->> 'modulo';
  select count(*) into v_d from t_r4 where outro is distinct from proprio;
  if v_d > 0 or (select count(*) from t_r4) = 0 then
    select string_agg(modulo || ' [' || coalesce(perfis, '') || '] ficha ' || coalesce(outro, '-') || ' / própria ' || coalesce(proprio, '-'), ' | ') into v_x
      from (select * from t_r4 where outro is distinct from proprio limit 6) q;
    raise exception 'FALHOU R4: % módulo(s) diferentes entre a ficha e o próprio usuário: %', v_d, coalesce(v_x, 'sem linhas');
  end if;
  v_res := v_res || 'R4 ficha = visão do próprio usuário em ' || (select count(*) from t_r4) || ' módulo×usuário (' ||
    (select count(*) from t_r4 where outro = 'true') || ' com acesso); ';

  -- R5
  begin
    execute $q$do $a$
declare
  v_def text; v_novo text; v_n int; r record;
  v_mot text := 'PERFIS_FIM_B: perfil retirado (o acesso vem da equipe do ministério, do vínculo com o GC ou de Módulos e níveis). Decisão do Diogo, 03-04/12/2026';
begin
  if to_regclass('private.perfis_fim_b_backup') is not null then raise exception 'PERFIS_FIM_B já está aplicado'; end if;
  if to_regprocedure('private.v39_pode_conta(uuid,uuid,text)') is null then raise exception 'PERFIS_FIM_B precisa da INST_PERM_1 aplicada'; end if;

  create table private.perfis_fim_b_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.perfis_fim_b_backup from public, anon, authenticated;

  -- 1. encerrar as atribuições (com motivo)
  create temp table t_fim on commit drop as
  select upa.id, upa.church_user_access_id cua, cua.church_id, cua.user_account_id uid, ap.code, upa.valid_until
    from app.user_profile_assignments upa
    join app.access_profiles ap on ap.id = upa.profile_id and ap.church_id is null
    join app.church_user_access cua on cua.id = upa.church_user_access_id
   where ap.code in ('musician', 'teacher', 'media', 'intercession', 'gc_area')
     and (upa.valid_until is null or upa.valid_until > now());
  select count(*) into v_n from t_fim;
  if v_n > 20 then raise exception 'PERFIS_FIM_B: % atribuições para encerrar (esperado até 8); conferir antes', v_n; end if;
  insert into private.perfis_fim_b_backup (fname, def)
  select 'assignments', coalesce(jsonb_agg(jsonb_build_object('id', id, 'valid_until', valid_until)), '[]'::jsonb)::text from t_fim;
  update app.user_profile_assignments upa set valid_until = now() from t_fim t where t.id = upa.id;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_removed', t.church_id, t.cua, t.uid, null, v_mot,
         jsonb_build_object('profile', t.code, 'assignment_id', t.id, 'origem', 'PERFIS_FIM_B')
    from t_fim t;

  -- 2. perfis inativos
  insert into private.perfis_fim_b_backup (fname, def)
  select 'profiles', coalesce(jsonb_agg(code), '[]'::jsonb)::text from app.access_profiles
   where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active;
  update app.access_profiles set is_active = false,
         description = left(coalesce(description, '') || ' [Inativado na PERFIS_FIM_B (04/12/2026): o acesso vem da equipe do ministério.]', 500)
   where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active;

  -- 3. perfis padrão do ministério
  insert into private.perfis_fim_b_backup (fname, def)
  select 'ministry_default_profiles', coalesce(jsonb_agg(id), '[]'::jsonb)::text from app.ministry_default_profiles where is_active;
  update app.ministry_default_profiles set is_active = false where is_active;

  -- 4. funções (troca de texto conferida: cada trecho aparece uma vez)
  for r in select * from (values
      ('app.v39_access_approve_v2(uuid,uuid,text,uuid,uuid,text,text,jsonb)',
       $p$if p_perfis is not null and jsonb_typeof(p_perfis) = 'array' then$p$,
       $p$if false and p_perfis is not null and jsonb_typeof(p_perfis) = 'array' then   /* PERFIS_FIM_B: perfis padrão do ministério saíram */$p$),
      ('private.v39_signup_profiles_apply(uuid,uuid,jsonb)',
       $p$if p_perfis is null or jsonb_typeof(p_perfis) <> 'array' then return 0; end if;$p$,
       $p$if true then return 0; end if;   /* PERFIS_FIM_B: o cadastro não soma perfis ("Como você serve?" saiu) */$p$),
      ('app.v39_ministry_default_profiles_set(uuid,uuid,text[],text[])',
       $p$if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;$p$,
       $p$if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  perform app.raise_domain_error('DEFAULT_PROFILES_RETIRED', 'Os perfis padrao do ministerio sairam: a equipe da o acesso do ministerio e o adicional e dado na ficha do usuario');   /* PERFIS_FIM_B */$p$),
      ('app.v39_profile_custom_save(uuid,jsonb)',
       $p$if v_nome is null or length(v_nome) < 2 then$p$,
       $p$perform app.raise_domain_error('PROFILE_CUSTOM_RETIRED', 'Perfil novo saiu: necessidade nova vira funcao num modulo (Modulos e niveis) ou no ministerio');   /* PERFIS_FIM_B */
 if v_nome is null or length(v_nome) < 2 then$p$),
      ('app.v39_set_profile_permissions(uuid,text,jsonb,text)',
       $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$,
       $p$perform app.raise_domain_error('PROFILES_SCREEN_RETIRED', 'A tela Niveis e perfis saiu: niveis e modulos adicionais se ajustam em Modulos e niveis');   /* PERFIS_FIM_B */
  if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$),
      ('app.v39_user_profile_set(uuid,uuid,text,uuid,boolean,text)',
       $p$if v_ap.id is null or v_ap.role_group <> 'funcao' then$p$,
       $p$if v_ap.id is null or v_ap.role_group <> 'funcao' or (v_ap.code = 'gc_area' and p_ligar) then   /* PERFIS_FIM_B: Líder de GC só pelo vínculo */$p$),
      ('app.v39_user_module_access(uuid,uuid)',
       $p$and (upa.valid_until is null or upa.valid_until > now()))) do_perfil,$p$,
       $p$and (upa.valid_until is null or upa.valid_until > now())) and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id) or (exists (select 1 from app.access_module_functions f where f.permission_id = p.id) and private.v39_pode_conta(p_church_id, p_user_account_id, p.code))) do_perfil,   -- PERFIS_FIM_B: regra única, como o menu$p$)
    ) x(f, de, para) loop
    v_def := pg_get_functiondef(r.f::regprocedure);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'PERFIS_FIM_B: % mudou', r.f; end if;
    insert into private.perfis_fim_b_backup (fname, def) values (r.f, v_def);
    execute replace(v_def, r.de, r.para);
  end loop;

  perform private.v39_audit_log(t.church_id, 'authorization', 'user_function_removed', 'app', 'user_profile_assignments', t.cua::text, null,
           'standard', 'success', v_mot, jsonb_build_object('user_account_id', t.uid, 'profile', t.code, 'origem', 'PERFIS_FIM_B'))
    from t_fim t;
  drop table t_fim;
end $a$;$q$;
    raise exception 'FALHOU R5: rodou 2x';
  exception when others then
    if sqlerrm like 'FALHOU%' then raise; end if;
    if sqlerrm not like '%já está aplicado%' then raise exception 'FALHOU R5: erro inesperado: %', sqlerrm; end if;
  end;
  v_res := v_res || 'R5 rodar 2x recusado; ';

  -- R6
  execute $q$do $r$
declare r record; v_mot text := 'PERFIS_FIM_B_reverter: atribuição reaberta (reversão da PERFIS_FIM_B)';
begin
  if to_regclass('private.perfis_fim_b_backup') is null then raise exception 'PERFIS_FIM_B não está aplicado'; end if;
  if (select count(*) from private.perfis_fim_b_backup where fname like '%(%') <> 7 then raise exception 'PERFIS_FIM_B_reverter: cópia incompleta'; end if;

  -- 1. funções como eram
  for r in select * from private.perfis_fim_b_backup where fname like '%(%' order by fname loop
    execute r.def;
  end loop;

  -- 2. perfis e perfis padrão do ministério
  update app.access_profiles set is_active = true,
         description = nullif(replace(coalesce(description, ''), ' [Inativado na PERFIS_FIM_B (04/12/2026): o acesso vem da equipe do ministério.]', ''), '')
   where church_id is null and code in (select jsonb_array_elements_text((select def::jsonb from private.perfis_fim_b_backup where fname = 'profiles')));
  update app.ministry_default_profiles set is_active = true
   where id in (select (jsonb_array_elements_text((select def::jsonb from private.perfis_fim_b_backup where fname = 'ministry_default_profiles')))::uuid);

  -- 3. atribuições reabertas (só as que a PERFIS_FIM_B encerrou e ninguém mexeu depois)
  create temp table t_vol on commit drop as
  select (e->>'id')::uuid id, nullif(e->>'valid_until', '')::timestamptz valid_until
    from jsonb_array_elements((select def::jsonb from private.perfis_fim_b_backup where fname = 'assignments')) e;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  select 'profile_assigned', cua.church_id, cua.id, cua.user_account_id, null, v_mot, jsonb_build_object('profile', ap.code, 'assignment_id', upa.id, 'origem', 'PERFIS_FIM_B_reverter')
    from t_vol t join app.user_profile_assignments upa on upa.id = t.id
    join app.access_profiles ap on ap.id = upa.profile_id join app.church_user_access cua on cua.id = upa.church_user_access_id
   where upa.valid_until >= (select min(saved_at) from private.perfis_fim_b_backup);
  update app.user_profile_assignments upa set valid_until = t.valid_until
    from t_vol t where t.id = upa.id and upa.valid_until >= (select min(saved_at) from private.perfis_fim_b_backup);

  drop table private.perfis_fim_b_backup;
  drop table t_vol;
end $r$;$q$;

  -- sonda: cada usuário × cada permissão ativa (has_permission e v39_pode), chaves do menu e funções (Líder de GC etc.)
  delete from t_sonda;
  insert into t_sonda (au, p, hp, vp)
  select u.au, p.code,
         pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code))
    from t_us u cross join t_perm p;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#menu:' || e.key, e.value::text, null
    from t_us u cross join lateral jsonb_each(coalesce(nullif(pg_temp.g_sub(u.au, format('select app.v39_my_menu(%L::uuid)::text', v_ch)), 'OK'), '{}')::jsonb -> 'chaves') e;
  insert into t_sonda (au, p, hp, vp)
  select u.au, '#funcoes', pg_temp.g_sub(u.au, format('select app.v39_my_functions(%L::uuid)::text', v_ch)), null from t_us u;

  select count(*) into v_d from t_sonda s full join t_antes a on a.au = s.au and a.p = s.p
   where s.au is null or a.au is null or s.hp is distinct from a.hp or s.vp is distinct from a.vp;
  if v_d > 0 then
    select string_agg(coalesce(s.p, a.p) || ' ' || coalesce(a.hp, '-') || '>' || coalesce(s.hp, '-'), ' | ') into v_x
      from t_sonda s full join t_antes a on a.au = s.au and a.p = s.p
     where s.au is null or a.au is null or s.hp is distinct from a.hp or s.vp is distinct from a.vp;
    raise exception 'FALHOU R6: reverter deixou % diferença(s): %', v_d, left(v_x, 400);
  end if;
  if exists (select 1 from t_upa0 x join app.user_profile_assignments upa on upa.id = x.id where upa.valid_until is distinct from x.valid_until)
     or (select count(*) from app.ministry_default_profiles where is_active) <> v_mdp0
     or (select count(*) from app.access_profiles where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and is_active) <> 4
     or exists (select 1 from app.access_profiles where church_id is null and code in ('musician', 'teacher', 'media', 'intercession') and description like '%PERFIS_FIM_B%')
     or exists (select 1 from t_fn0 where md5(pg_get_functiondef(f::regprocedure)) <> h)
     or to_regclass('private.perfis_fim_b_backup') is not null then
    raise exception 'FALHOU R6: atribuições %, perfis padrão % (era %), funções diferentes: %',
      (select count(*) from t_upa0 x join app.user_profile_assignments upa on upa.id = x.id where upa.valid_until is distinct from x.valid_until),
      (select count(*) from app.ministry_default_profiles where is_active), v_mdp0,
      (select string_agg(f, ', ') from t_fn0 where md5(pg_get_functiondef(f::regprocedure)) <> h);
  end if;
  v_res := v_res || 'R6 reverter volta idêntico (respostas, ' || v_n0 || ' atribuições, perfis, ' || v_mdp0 || ' perfis padrão e 7 funções)';

  raise exception 'TESTE PERFIS_FIM_B CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
