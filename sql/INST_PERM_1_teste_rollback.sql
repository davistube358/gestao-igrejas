-- INST_PERM_1_teste_rollback: aplica a INST_PERM_1 e prova:
--   R1  cada usuário da igreja (mais um voluntário que recebe, só nesta transação, o Voluntário Instituto) × cada permissão ativa de antes:
--       app.has_permission e private.v39_pode iguais antes e depois, salvo o que o Diogo decidiu (Voluntário Instituto ganha Farmácia
--       e estoque); chaves do menu de antes iguais (as do Instituto passam a vir do banco: listadas); tela do Instituto igual
--       (ver nomes; quem é profissional);
--   R2  39 funções do Instituto em Módulos e níveis; padrão para 5 níveis e 5 adicionais; adicionais vindos do banco;
--   R3  regra para outra conta (v39_pode_conta) = regra de quem está logado, para todos os usuários e funções de Módulos e níveis;
--   R4  funções novas: pastor atende na agenda pastoral, Profissional de saúde na de saúde, Secretaria vê nomes, master não vê nomes;
--   R5  agenda: a Secretaria (ou o master) liga o pastor numa agenda pastoral sem cadastro à parte; o pastor passa a ser o profissional
--       da própria agenda, com registro pastoral (não clínico); ligar quem não tem a função é recusado;
--   R6  Professor do Instituto lança presença na aula dele e é recusado na aula de outro;
--   R7  Voluntário Instituto: estoque da Farmácia (entrada e ajuste) sem ver nomes nem receitas;
--   R8  rodar 2x é recusado;
--   R9  o reverter volta idêntico.
-- Gerado a partir de INST_PERM_1_aplicar.sql e INST_PERM_1_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE INST_PERM_1 CONCLUIDO (nada foi gravado): R1 ... R9
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_vol record; v_pas record; v_sau record; v_sec record; v_ger text; v_res text := ''; v_n int; v_d int; v_x text; v_y text;
  v_ag uuid; v_cur uuid; v_off uuid; v_s1 uuid; v_s2 uuid; v_pes uuid;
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
    select ua.auth_user_id::text au, ua.id uid, ua.person_id pid, cua.id cua,
           (select string_agg(ap.code, ',' order by ap.code) from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())) perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  if v_master is null then raise exception 'TESTE INST_PERM_1: nenhum master com conta na igreja'; end if;
  select * into v_vol from t_us where perfis like '%volunteer_level%' and perfis not similar to '%(master|pastor|secretary|treasury|health_professional|institute)%' limit 1;
  if v_vol.au is null then raise exception 'TESTE INST_PERM_1: nenhum voluntário sem adicional para simular'; end if;
  select * into v_pas from t_us where perfis like '%pastor%' and perfis not like '%master%' limit 1;
  select * into v_sau from t_us where perfis like '%health_professional%' and perfis not like '%master%' limit 1;
  select * into v_sec from t_us where perfis like '%secretary%' and perfis not like '%master%' limit 1;
  v_ger := coalesce(v_sec.au, v_master);

  -- voluntário com o Voluntário Instituto (só nesta transação), para o R1 e o R7
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
  select v_vol.cua, id, 'teste INST_PERM_1' from app.access_profiles where church_id is null and code = 'institute_volunteer';
  update t_us set perfis = perfis || ',institute_volunteer' where au = v_vol.au;

  create temp table t_perm on commit drop as select code, module_code from app.permissions where is_active;
  create temp table t_sonda (au text, p text, hp text, vp text) on commit drop;
  create temp table t_antes on commit drop as select * from t_sonda where false;

  -- ANTES

  -- sonda: cada usuário × cada permissão ativa de antes (has_permission e v39_pode), chaves do menu e o que a tela do Instituto libera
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
  select u.au, '#inst', x::jsonb -> 'perm' ->> 'verNomes', x::jsonb -> 'perm' ->> 'profissionalId'
    from t_us u cross join lateral (select pg_temp.g_sub(u.au, format('select app.v39_inst_dados(%L::uuid)::text', v_ch)) x) q
   where x not like 'X:%';

  if exists (select 1 from t_sonda where hp like 'X:%' or vp like 'X:%') then
    raise exception 'TESTE INST_PERM_1: sonda antes falhou: %', (select p || ' ' || coalesce(hp, '') || ' ' || coalesce(vp, '') from t_sonda where hp like 'X:%' or vp like 'X:%' limit 1);
  end if;
  insert into t_antes select * from t_sonda;

  execute $q$do $a$
declare
  v_def text; v_novo text; v_n int; v_i int; v_j int; r record;
  v_lv text[] := array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor'];
  v_ad text[] := array['secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher'];
  v_lista text := $p$('secretary', 'treasury', 'health_professional')$p$;
begin
  if to_regclass('private.inst_perm_1_backup') is not null then raise exception 'INST_PERM_1 já está aplicado'; end if;
  if to_regclass('private.perfis_fim_a_backup') is null then raise exception 'INST_PERM_1 precisa da PERFIS_FIM_A aplicada'; end if;
  if exists (select 1 from app.permissions where code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach'))
     or exists (select 1 from app.access_profiles where code = 'institute_teacher')
     or exists (select 1 from app.access_modules where code in ('institute_volunteer', 'institute_teacher')) then
    raise exception 'INST_PERM_1: função, perfil ou módulo já existe; conferir antes';
  end if;
  if exists (select 1 from app.level_modules where church_id is not null) then
    raise exception 'INST_PERM_1: há módulo ligado/desligado por igreja; conferir antes (o padrão foi calculado sem isso)';
  end if;

  create table private.inst_perm_1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.inst_perm_1_backup from public, anon, authenticated;

  -- 1. funções novas
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity, is_active, leader_can_delegate) values
    ('institute.care.health', 'Atender na agenda de saúde', 'Atende os pacientes da própria agenda de saúde e escreve o prontuário (só o profissional responsável lê)', 'institute', 'manage', 'health', true, false),
    ('institute.care.pastoral', 'Atender na agenda pastoral', 'Atende na própria agenda pastoral e escreve as anotações do atendimento (só quem atendeu lê)', 'institute', 'manage', 'sensitive', true, false),
    ('institute.patient_names.view', 'Ver nomes dos pacientes em todas as agendas', 'Nome e código do paciente nas agendas de todos (sem motivo e sem prontuário). Nunca vale para o master.', 'institute', 'view', 'personal', true, false),
    ('institute.classes.teach', 'Lançar presença nas minhas aulas', 'Professor: lança a presença só nas aulas do Instituto em que é o responsável', 'institute', 'manage', 'personal', true, false);

  -- 2. perfil novo e módulos adicionais novos
  insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, church_id, kind, role_group, primary_allowed, scope_mode)
  values ('institute_teacher', 'Professor do Instituto', 'Lança a presença nas próprias aulas do Instituto', 'module', true, true, null, 'system', 'funcao', false, 'church');

  insert into private.inst_perm_1_backup (fname, def)
  select 'level_code_check', pg_get_constraintdef(oid) from pg_constraint where conrelid = 'app.level_permission_defaults'::regclass and conname = 'level_permission_defaults_level_code_check';
  if not found then raise exception 'INST_PERM_1: regra level_permission_defaults_level_code_check não encontrada'; end if;
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code = any (array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher']));

  insert into private.inst_perm_1_backup (fname, def)
  select 'institute_module', jsonb_build_object('kind', kind, 'ready', ready)::text from app.access_modules where code = 'institute';
  if not found then raise exception 'INST_PERM_1: módulo institute não encontrado'; end if;
  update app.access_modules set kind = 'nivel', ready = true where code = 'institute';
  insert into app.access_modules (code, name, description, kind, sort_order, ready, profile_code, is_active)
  select x.code, x.name, x.descr, 'adicional', x.ord, (select ready from app.access_modules where code = 'secretary'), x.code, true
    from (values ('institute_volunteer', 'Voluntário Instituto', 'Agenda (sem ver nomes), presença, entregas do Mercado e estoque do Mercado e da Farmácia', 240),
                 ('institute_teacher', 'Professor do Instituto', 'Presença nas próprias aulas do Instituto', 250)) x(code, name, descr, ord);

  -- 3. funções do Instituto em Módulos e níveis
  create temp table t_ip on commit drop as
  select p.id, p.code,
         case p.code when 'institute.view' then 'instituto' when 'institute.staff.manage' then 'institutoAdmin' when 'institute.courses.manage' then 'institutoCursos'
                     when 'solidarity_market.view' then 'instMercado' when 'pharmacy.view' then 'instFarmacia' when 'institute.care.health' then 'prontuario' end as menu_key
    from app.permissions p
   where p.is_active and p.module_code in ('institute', 'pharmacy', 'solidarity_market', 'solidarity_inventory')
     and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id);
  select count(*) into v_n from t_ip;
  if v_n <> 39 then raise exception 'INST_PERM_1: esperava 39 funções do Instituto, achei %', v_n; end if;
  if exists (select 1 from app.access_module_functions f join t_ip t on t.menu_key = f.menu_key) then raise exception 'INST_PERM_1: chave de menu já usada'; end if;
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select 'institute', id, menu_key, 100 + 10 * row_number() over (order by code), false from t_ip;

  -- 4. padrão por nível e por adicional = o perfil de hoje (nível: + Voluntário base) + as decisões do Diogo
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, t.id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = t.id and pp.effect = 'allow' and ap.church_id is null
                    and (ap.code = l.code or (l.code = any (v_lv) and ap.code = 'volunteer')))
         or (l.code, t.code) in (values ('pastor', 'institute.care.pastoral'), ('secretary', 'institute.patient_names.view'),
                                        ('health_professional', 'institute.care.health'), ('institute_volunteer', 'pharmacy.view'),
                                        ('institute_volunteer', 'solidarity_inventory.products.manage'), ('institute_teacher', 'institute.view'),
                                        ('institute_teacher', 'institute.classes.teach')),
         'INST_PERM_1: padrão = o perfil de hoje + decisões do Diogo (03-04/12)'
    from t_ip t cross join unnest(v_lv || v_ad) l(code)
   where not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = t.id);
  -- os 2 adicionais novos nas funções que já estavam em Módulos e níveis: padrão = o perfil de hoje
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, f.permission_id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = f.permission_id and pp.effect = 'allow' and ap.church_id is null and ap.code = l.code),
         'INST_PERM_1: padrão = o perfil de hoje'
    from app.access_module_functions f cross join unnest(array['institute_volunteer', 'institute_teacher']) l(code)
   where not exists (select 1 from t_ip t where t.id = f.permission_id)
     and not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = f.permission_id);

  -- 5. lista de adicionais vinda do banco
  execute $ddl$
    create function private.v39_adicionais() returns text[]
    language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
      select coalesce(array_agg(ap.code order by m.sort_order), '{}'::text[])
        from app.access_modules m
        join app.access_profiles ap on ap.code = coalesce(m.profile_code, m.code) and ap.church_id is null and ap.is_active
       where m.kind = 'adicional' and m.is_active   -- INST_PERM_1: adicional = o que Módulos e níveis marcar
    $f$
  $ddl$;
  execute 'revoke all on function private.v39_adicionais() from public, anon, authenticated';

  -- 6. regra única para outra conta (v39_pode_conta) e v39_pode chamando ela
  v_def := pg_get_functiondef('private.v39_pode(uuid,text)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('private.v39_pode(uuid,text)', v_def);
  v_novo := v_def;
  for r in select * from (values
      ('FUNCTION private.v39_pode(p_church_id uuid, p_permission_code text)', 'FUNCTION private.v39_pode_conta(p_church_id uuid, p_account uuid, p_permission_code text)'),
      ('v_me uuid := app.current_user_account_id();', 'v_me uuid := p_account; v_eu boolean := (p_account = app.current_user_account_id()); /* INST_PERM_1 */'),
      ($p$if private.has_active_profile_in_church(p_church_id, array['master']) then return true; end if;$p$,
       $p$if (coalesce(v_eu, false) and private.has_active_profile_in_church(p_church_id, array['master']))
         or (not coalesce(v_eu, false) and exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                                   where upa.church_user_access_id = v_cua and ap.code = 'master' and ap.is_active
                                                     and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))) then return true; end if;$p$),
      ('return app.has_permission(p_permission_code, p_church_id);', 'if not coalesce(v_eu, false) then return false; end if;   -- INST_PERM_1: outra conta só nas funções de Módulos e níveis
        return app.has_permission(p_permission_code, p_church_id);'),
      ($p$'volunteer', 'secretary', 'treasury', 'health_professional'];$p$, $p$'volunteer'] || private.v39_adicionais();   -- INST_PERM_1$p$),
      ($p$ap.code in ('secretary', 'treasury', 'health_professional')$p$, $p$ap.code = any (private.v39_adicionais())$p$)) x(de, para) loop
    if (length(v_novo) - length(replace(v_novo, r.de, ''))) / length(r.de) <> 1 then raise exception 'INST_PERM_1: private.v39_pode mudou (%)', left(r.de, 60); end if;
    v_novo := replace(v_novo, r.de, r.para);
  end loop;
  execute v_novo;
  execute 'revoke all on function private.v39_pode_conta(uuid, uuid, text) from public, anon, authenticated';
  execute $ddl$
    create or replace function private.v39_pode(p_church_id uuid, p_permission_code text) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select private.v39_pode_conta(p_church_id, app.current_user_account_id(), p_permission_code)   -- INST_PERM_1: mesma regra, conta de quem está logado
    $f$
  $ddl$;

  -- 7. adicionais pela lista do banco (has_permission, tela antiga, Módulos adicionais)
  for r in select * from (values ('app.has_permission(text,uuid,text,uuid)', 2), ('app.v39_set_profile_permissions(uuid,text,jsonb,text)', 1),
                                 ('app.v39_addon_functions_get(uuid,text)', 1), ('app.v39_addon_function_set(uuid,text,text,boolean,text)', 1)) x(f, n) loop
    v_def := pg_get_functiondef(r.f::regprocedure);
    insert into private.inst_perm_1_backup (fname, def) values (r.f, v_def);
    v_novo := replace(v_def, 'p_code not in ' || v_lista, 'not (p_code = any (private.v39_adicionais()))');
    if (length(v_novo) - length(replace(v_novo, ' in ' || v_lista, ''))) / length(' in ' || v_lista) + (v_novo <> v_def)::int <> r.n then
      raise exception 'INST_PERM_1: % mudou', r.f;
    end if;
    execute replace(v_novo, ' in ' || v_lista, ' = any (private.v39_adicionais())');
  end loop;

  -- 8. quem atende precisa da função
  v_def := pg_get_functiondef('private.v39_inst_my_prof(uuid)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('private.v39_inst_my_prof(uuid)', v_def);
  v_novo := replace(v_def, 'select app.current_institute_professional_id(p_church_id)',
    $p$select case when private.v39_pode(p_church_id, 'institute.care.health') or private.v39_pode(p_church_id, 'institute.care.pastoral')
                then app.current_institute_professional_id(p_church_id) end   /* INST_PERM_1: só com a função de atender */$p$);
  if v_novo = v_def then raise exception 'INST_PERM_1: private.v39_inst_my_prof mudou'; end if;
  execute v_novo;

  -- 9. dados do Instituto: ver nomes pela função (nunca o master), janela de 12 meses, pessoas que podem ser ligadas a uma agenda
  v_def := pg_get_functiondef('app.v39_inst_dados(uuid,date,date)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_inst_dados(uuid,date,date)', v_def);
  v_novo := v_def;
  for r in select * from (values
      ('v_sec := private.has_active_profile_in_church(p_church_id, v_ver);',
       $p$v_sec := private.v39_pode(p_church_id, 'institute.patient_names.view') and not private.has_active_profile_in_church(p_church_id, array['master']);   -- INST_PERM_1$p$),
      ('coalesce(p_de, current_date - 31)', 'coalesce(p_de, current_date - 365)'),
      ('coalesce(p_ate, current_date + 120)', 'coalesce(p_ate, current_date + 365)')) x(de, para) loop
    if (length(v_novo) - length(replace(v_novo, r.de, ''))) / length(r.de) <> 1 then raise exception 'INST_PERM_1: app.v39_inst_dados mudou (%)', left(r.de, 50); end if;
    v_novo := replace(v_novo, r.de, r.para);
  end loop;
  v_i := strpos(v_novo, $p$'elegiveis', case when v_ger then$p$);
  v_j := strpos(v_novo, $p$else '[]'::jsonb end);$p$);
  if v_i = 0 or v_j < v_i then raise exception 'INST_PERM_1: app.v39_inst_dados mudou (elegiveis)'; end if;
  v_novo := left(v_novo, v_i - 1) || $p$'elegiveis', case when v_ger then coalesce((   -- INST_PERM_1: quem tem a função de atender (Módulos e níveis), sem o master
      select jsonb_agg(jsonb_build_object('pessoaId', z.pid, 'nome', z.nome, 'usuario', z.usuario,
               'perfil', case when z.saude then 'health_professional' else 'pastor' end,
               'tipos', to_jsonb(array_remove(array[case when z.saude then 'saude' end, case when z.past then 'pastoral' end], null)),
               'profissionalId', (select ip.id from app.institute_professionals ip where ip.church_id = p_church_id and ip.person_id = z.pid and ip.active order by ip.created_at limit 1)) order by z.nome)
        from (select distinct on (pe.id) pe.id as pid, pe.full_name as nome, coalesce(to_jsonb(ua)->>'username', '') as usuario,
                     private.v39_pode_conta(p_church_id, ua.id, 'institute.care.health') as saude,
                     private.v39_pode_conta(p_church_id, ua.id, 'institute.care.pastoral') as past
                from app.user_accounts ua
                join app.people pe on pe.id = ua.person_id
                join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
               where ua.status = 'active'
                 and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                  where upa.church_user_access_id = cua.id and ap.code = 'master' and (upa.valid_until is null or upa.valid_until > now()))
               order by pe.id) z
       where z.saude or z.past), '[]'::jsonb)
      $p$ || substr(v_novo, v_j);
  execute v_novo;

  -- 10. agenda: a Secretaria liga a pessoa que tem a função; o vínculo de profissional é criado sozinho
  v_def := pg_get_functiondef('app.v39_inst_save_agenda(uuid,jsonb)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_inst_save_agenda(uuid,jsonb)', v_def);
  execute $ddl$
    create or replace function app.v39_inst_save_agenda(p_church_id uuid, p jsonb) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_me uuid; v_id uuid := nullif(p->>'id', '')::uuid; v_tit text := btrim(coalesce(p->>'titulo', '')); v_prof uuid := nullif(p->>'profissionalId', '')::uuid;
      v_tipo text := coalesce(nullif(p->>'tipo', ''), 'saude'); v_pes uuid := nullif(p->>'pessoaId', '')::uuid; v_atual uuid; v_func text; v_ok boolean;
    begin
      v_me := private.v39_est_need(p_church_id, array['institute.staff.manage']);
      if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED', 'Informe o titulo da agenda'); end if;
      v_func := case when v_tipo = 'pastoral' then 'institute.care.pastoral' else 'institute.care.health' end;   -- INST_PERM_1
      if v_prof is null and v_pes is not null then
        select ip.id into v_prof from app.institute_professionals ip where ip.church_id = p_church_id and ip.person_id = v_pes and ip.active order by ip.created_at limit 1;
      end if;
      if v_prof is not null and not exists (select 1 from app.institute_professionals where id = v_prof and church_id = p_church_id) then perform app.raise_domain_error('PROFESSIONAL_NOT_FOUND', 'Profissional nao encontrado'); end if;
      if v_id is not null then select g.professional_id into v_atual from app.institute_agendas g where g.id = v_id and g.church_id = p_church_id; end if;
      -- pessoa nova na agenda: precisa ter a função de atender (Módulos e níveis) e não pode ser o master
      if (v_prof is null and v_pes is not null) or (v_prof is not null and v_prof is distinct from v_atual) then
        if v_pes is null then select ip.person_id into v_pes from app.institute_professionals ip where ip.id = v_prof; end if;
        select bool_or(private.v39_pode_conta(p_church_id, ua.id, v_func)
                       and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                        where upa.church_user_access_id = cua.id and ap.code = 'master' and (upa.valid_until is null or upa.valid_until > now())))
          into v_ok
          from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
         where ua.person_id = v_pes and ua.status = 'active';
        if not coalesce(v_ok, false) then
          perform app.raise_domain_error('PROFESSIONAL_NOT_ALLOWED', case when v_tipo = 'pastoral' then 'Esta pessoa nao tem a funcao Atender na agenda pastoral'
                                                                         else 'Esta pessoa nao tem a funcao Atender na agenda de saude' end);
        end if;
        if v_prof is null then
          insert into app.institute_professionals (church_id, person_id, name, specialty, active)
          select p_church_id, pe.id, left(pe.full_name, 120), case when v_tipo = 'pastoral' then 'Pastor' end, true from app.people pe where pe.id = v_pes
          returning id into v_prof;
        end if;
      end if;
      if v_id is null then
        insert into app.institute_agendas (church_id, professional_id, agenda_type, title, active, settings) values (p_church_id, v_prof, v_tipo, left(v_tit, 120), coalesce((p->>'ativa')::boolean, true), coalesce(p->'config', '{}'::jsonb)) returning id into v_id;
      else
        update app.institute_agendas set professional_id = v_prof, agenda_type = v_tipo, title = left(v_tit, 120), active = coalesce((p->>'ativa')::boolean, active), settings = coalesce(p->'config', settings), updated_at = now()
         where id = v_id and church_id = p_church_id;
        if not found then perform app.raise_domain_error('INSTITUTE_AGENDA_NOT_FOUND', 'Agenda nao encontrada'); end if;
      end if;
      return jsonb_build_object('ok', true, 'id', v_id, 'profissionalId', v_prof);
    end $f$
  $ddl$;

  -- 11. presença: quem tem a função de gerir presença, ou o professor responsável pela aula
  v_def := pg_get_functiondef('app.v39_save_institute_attendance(uuid,uuid,jsonb,text)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_save_institute_attendance(uuid,uuid,jsonb,text)', v_def);
  v_novo := replace(v_def, $p$not app.has_permission('institute.attendance.manage',p_church_id,'church',p_church_id) then$p$,
    $p$not (app.has_permission('institute.attendance.manage',p_church_id,'church',p_church_id) or (private.v39_pode(p_church_id, 'institute.classes.teach') and exists (select 1 from app.institute_sessions s join app.user_accounts ua on ua.person_id = s.responsible_person_id where s.id = p_session_id and ua.id = v_actor))) then   /* INST_PERM_1: professor da aula */$p$);
  if v_novo = v_def then raise exception 'INST_PERM_1: app.v39_save_institute_attendance mudou'; end if;
  execute v_novo;

  drop table t_ip;
end $a$;$q$;

  -- R1 (esperado: Voluntário Instituto ganha a Farmácia e o estoque de produtos)

  -- sonda: cada usuário × cada permissão ativa de antes (has_permission e v39_pode), chaves do menu e o que a tela do Instituto libera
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
  select u.au, '#inst', x::jsonb -> 'perm' ->> 'verNomes', x::jsonb -> 'perm' ->> 'profissionalId'
    from t_us u cross join lateral (select pg_temp.g_sub(u.au, format('select app.v39_inst_dados(%L::uuid)::text', v_ch)) x) q
   where x not like 'X:%';

  create temp table t_dif on commit drop as
  select s.au, s.p, a.hp ahp, s.hp shp, a.vp avp, s.vp svp,
         (s.au = v_vol.au and s.p in ('pharmacy.view', 'solidarity_inventory.products.manage') and s.hp = 'true' and s.vp = 'true') esperado
    from t_sonda s join t_antes a on a.au = s.au and a.p = s.p
   where s.hp is distinct from a.hp or s.vp is distinct from a.vp;
  select count(*) into v_d from t_dif where not esperado;
  if v_d > 0 or (select count(*) from t_antes) <> (select count(*) from t_antes a where exists (select 1 from t_sonda s where s.au = a.au and s.p = a.p)) then
    select string_agg(d.p || ' [' || coalesce(t.perfis, '') || '] hp ' || coalesce(d.ahp, '-') || '>' || coalesce(d.shp, '-') || ' vp ' || coalesce(d.avp, '-') || '>' || coalesce(d.svp, '-'), ' | ')
      into v_x from (select * from t_dif where not esperado limit 6) d join t_us t on t.au = d.au;
    raise exception 'FALHOU R1: % resposta(s) mudaram (ou sumiram): %', v_d, coalesce(v_x, 'linha sumida');
  end if;
  select string_agg(x, ', ') into v_y from (
    select replace(s.p, '#menu:', '') || ' ' || count(*) filter (where s.hp = 'true') || '/' || count(*) x
      from t_sonda s where s.p like '#menu:%' and not exists (select 1 from t_antes a where a.au = s.au and a.p = s.p) group by s.p order by s.p) q;
  v_res := v_res || 'R1 ' || (select count(*) from t_antes) || ' respostas iguais (' || (select count(*) from t_us) || ' usuários; ' ||
    (select count(*) from t_dif where esperado) || ' liberação(ões) esperada(s) no Voluntário Instituto; chaves novas do menu com quantos usuários: ' || coalesce(v_y, 'nenhuma') || '); ';

  -- R2
  if (select count(*) from app.access_module_functions where module_code = 'institute') <> 39
     or (select count(*) from app.level_permission_defaults where reason like 'INST_PERM_1%') <> 39 * 10 + 70 * 2
     or not (private.v39_adicionais() @> array['secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher'])
     or cardinality(private.v39_adicionais()) <> 5 then
    raise exception 'FALHOU R2: funções %, padrão %, adicionais %', (select count(*) from app.access_module_functions where module_code = 'institute'),
      (select count(*) from app.level_permission_defaults where reason like 'INST_PERM_1%'), private.v39_adicionais();
  end if;
  v_res := v_res || 'R2 39 funções no Instituto, padrão de 10 níveis/adicionais (pastor ' ||
    (select count(*) from app.level_permission_defaults d join app.access_module_functions f on f.permission_id = d.permission_id and f.module_code = 'institute'
      where d.church_id is null and d.level_code = 'pastor' and d.allowed) || ', secretaria ' ||
    (select count(*) from app.level_permission_defaults d join app.access_module_functions f on f.permission_id = d.permission_id and f.module_code = 'institute'
      where d.church_id is null and d.level_code = 'secretary' and d.allowed) || ', saúde ' ||
    (select count(*) from app.level_permission_defaults d join app.access_module_functions f on f.permission_id = d.permission_id and f.module_code = 'institute'
      where d.church_id is null and d.level_code = 'health_professional' and d.allowed) || ', voluntário instituto ' ||
    (select count(*) from app.level_permission_defaults d join app.access_module_functions f on f.permission_id = d.permission_id and f.module_code = 'institute'
      where d.church_id is null and d.level_code = 'institute_volunteer' and d.allowed) || ' ligadas); ';

  -- R3 regra para outra conta = regra de quem está logado
  select count(*) into v_d
    from t_us u cross join (select p.code from app.access_module_functions f join app.permissions p on p.id = f.permission_id) p
   where pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code))
         is distinct from (select private.v39_pode_conta(v_ch, u.uid, p.code)::text);
  if v_d > 0 then raise exception 'FALHOU R3: % resposta(s) da v39_pode_conta diferentes da v39_pode', v_d; end if;
  v_res := v_res || 'R3 regra para outra conta igual (' || (select count(*) from t_us) * (select count(*) from app.access_module_functions) || ' respostas); ';

  -- R4 funções novas
  if v_pas.au is not null and pg_temp.g_sub(v_pas.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'institute.care.pastoral')) <> 'true' then raise exception 'FALHOU R4: pastor sem Atender na agenda pastoral'; end if;
  if v_sau.au is not null and pg_temp.g_sub(v_sau.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'institute.care.health')) <> 'true' then raise exception 'FALHOU R4: profissional sem Atender na agenda de saúde'; end if;
  if v_sec.au is not null and pg_temp.g_sub(v_sec.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'institute.patient_names.view')) <> 'true' then raise exception 'FALHOU R4: Secretaria sem Ver nomes'; end if;
  if pg_temp.g_sub(v_vol.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'institute.care.health')) <> 'false' then raise exception 'FALHOU R4: voluntário com Atender na agenda de saúde'; end if;
  v_x := pg_temp.g_sub(v_master, format('select app.v39_inst_dados(%L::uuid)::text', v_ch));
  if v_x like 'X:%' or (v_x::jsonb -> 'perm' ->> 'verNomes') <> 'false' then raise exception 'FALHOU R4: master vê nomes dos pacientes: %', left(v_x, 120); end if;
  v_res := v_res || 'R4 pastor atende na pastoral, saúde na de saúde, Secretaria vê nomes, master não vê; ';

  -- R5 agenda pastoral ligada ao pastor (sem cadastro à parte)
  if v_pas.au is null then
    v_res := v_res || 'R5 pulado (sem pastor sem master); ';
  else
    v_x := pg_temp.g_como(v_ger, format('select app.v39_inst_save_agenda(%L::uuid, %L::jsonb)::text', v_ch,
             jsonb_build_object('titulo', 'Agenda pastoral teste', 'tipo', 'pastoral', 'pessoaId', v_pas.pid)));
    if v_x like 'X:%' then raise exception 'FALHOU R5: ligar o pastor recusado: %', v_x; end if;
    v_ag := (v_x::jsonb ->> 'id')::uuid;
    v_y := pg_temp.g_sub(v_pas.au, format('select app.v39_inst_dados(%L::uuid)::text', v_ch));
    if v_y like 'X:%' or (v_y::jsonb -> 'perm' ->> 'profissionalId') is distinct from (v_x::jsonb ->> 'profissionalId') then raise exception 'FALHOU R5: pastor não ficou profissional da agenda: %', left(v_y, 160); end if;
    if private.v39_inst_is_clinical(v_ch, (v_x::jsonb ->> 'profissionalId')::uuid) then raise exception 'FALHOU R5: agenda pastoral tratada como clínica'; end if;
    v_y := pg_temp.g_como(v_pas.au, format('select app.v39_inst_agenda_hours(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_ag, '{"duracao": 30, "horarios": [{"dow": 2, "ini": "09:00", "fim": "11:00"}]}'));
    if v_y like 'X:%' then raise exception 'FALHOU R5: pastor não edita a própria agenda: %', v_y; end if;
    v_y := pg_temp.g_como(v_ger, format('select app.v39_inst_save_agenda(%L::uuid, %L::jsonb)::text', v_ch,
             jsonb_build_object('titulo', 'Agenda saúde teste', 'tipo', 'saude', 'pessoaId', v_vol.pid)));
    if v_y not like '%PROFESSIONAL_NOT_ALLOWED%' and v_y not like '%nao tem a funcao%' then raise exception 'FALHOU R5: ligou quem não tem a função: %', v_y; end if;
    v_res := v_res || 'R5 Secretaria liga o pastor sem cadastro à parte, registro pastoral, pastor edita a agenda, sem função recusado; ';
  end if;

  -- R6 Professor do Instituto (o Voluntário Instituto já lança presença em qualquer aula: aqui o voluntário fica só com o Professor)
  delete from app.user_profile_assignments where church_user_access_id = v_vol.cua and assignment_reason = 'teste INST_PERM_1';
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
  select v_vol.cua, id, 'teste INST_PERM_1' from app.access_profiles where church_id is null and code = 'institute_teacher';
  insert into app.institute_courses (church_id, name, status) values (v_ch, 'Curso teste INST_PERM_1', 'active') returning id into v_cur;
  insert into app.institute_course_offerings (church_id, course_id, name, status) values (v_ch, v_cur, 'Turma teste', 'in_progress') returning id into v_off;
  insert into app.institute_sessions (offering_id, title, starts_at, status, responsible_person_id) values (v_off, 'Aula do professor', now(), 'open', v_vol.pid) returning id into v_s1;
  insert into app.institute_sessions (offering_id, title, starts_at, status, responsible_person_id) values (v_off, 'Aula de outro', now(), 'open', coalesce(v_pas.pid, (select pid from t_us where au = v_master))) returning id into v_s2;
  v_x := pg_temp.g_como(v_vol.au, format('select app.v39_save_institute_attendance(%L::uuid, %L::uuid, %L::jsonb, null)::text', v_ch, v_s1, '[]'));
  if v_x like 'X:%' then raise exception 'FALHOU R6: professor recusado na própria aula: %', v_x; end if;
  v_x := pg_temp.g_como(v_vol.au, format('select app.v39_save_institute_attendance(%L::uuid, %L::uuid, %L::jsonb, null)::text', v_ch, v_s2, '[]'));
  if v_x not like 'X:%' then raise exception 'FALHOU R6: professor lançou presença na aula de outro'; end if;
  v_res := v_res || 'R6 professor lança na aula dele e é recusado na de outro; ';

  -- R7 Voluntário Instituto na Farmácia: estoque sem nomes nem receitas (volta o Voluntário Instituto no lugar do Professor)
  delete from app.user_profile_assignments where church_user_access_id = v_vol.cua and assignment_reason = 'teste INST_PERM_1';
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
  select v_vol.cua, id, 'teste INST_PERM_1' from app.access_profiles where church_id is null and code = 'institute_volunteer';
  v_x := pg_temp.g_como(v_vol.au, format('select app.v39_est_dados(%L::uuid, %L)::text', v_ch, 'farmacia'));
  if v_x like 'X:%' then raise exception 'FALHOU R7: Voluntário Instituto não abre a Farmácia: %', v_x; end if;
  if (v_x::jsonb -> 'perm' ->> 'entrada') <> 'true' or (v_x::jsonb -> 'perm' ->> 'ajuste') <> 'true'
     or (v_x::jsonb -> 'perm' ->> 'operador') <> 'false' or (v_x::jsonb -> 'perm' ->> 'receita') <> 'false' then
    raise exception 'FALHOU R7: permissões da Farmácia erradas: %', v_x::jsonb -> 'perm';
  end if;
  v_res := v_res || 'R7 Voluntário Instituto faz entrada e ajuste na Farmácia sem ver nomes nem receitas; ';

  -- desfaz o que o R5/R6 criou antes de reverter
  delete from app.institute_sessions where offering_id = v_off;
  delete from app.institute_course_offerings where id = v_off;
  delete from app.institute_courses where id = v_cur;
  if v_ag is not null then
    delete from app.institute_agendas where id = v_ag;
    delete from app.institute_professionals where church_id = v_ch and person_id = v_pas.pid and specialty = 'Pastor' and created_at >= now() - interval '1 hour'
       and not exists (select 1 from app.institute_agendas g where g.professional_id = institute_professionals.id);
  end if;

  -- R8
  begin
    execute $q$do $a$
declare
  v_def text; v_novo text; v_n int; v_i int; v_j int; r record;
  v_lv text[] := array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor'];
  v_ad text[] := array['secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher'];
  v_lista text := $p$('secretary', 'treasury', 'health_professional')$p$;
begin
  if to_regclass('private.inst_perm_1_backup') is not null then raise exception 'INST_PERM_1 já está aplicado'; end if;
  if to_regclass('private.perfis_fim_a_backup') is null then raise exception 'INST_PERM_1 precisa da PERFIS_FIM_A aplicada'; end if;
  if exists (select 1 from app.permissions where code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach'))
     or exists (select 1 from app.access_profiles where code = 'institute_teacher')
     or exists (select 1 from app.access_modules where code in ('institute_volunteer', 'institute_teacher')) then
    raise exception 'INST_PERM_1: função, perfil ou módulo já existe; conferir antes';
  end if;
  if exists (select 1 from app.level_modules where church_id is not null) then
    raise exception 'INST_PERM_1: há módulo ligado/desligado por igreja; conferir antes (o padrão foi calculado sem isso)';
  end if;

  create table private.inst_perm_1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.inst_perm_1_backup from public, anon, authenticated;

  -- 1. funções novas
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity, is_active, leader_can_delegate) values
    ('institute.care.health', 'Atender na agenda de saúde', 'Atende os pacientes da própria agenda de saúde e escreve o prontuário (só o profissional responsável lê)', 'institute', 'manage', 'health', true, false),
    ('institute.care.pastoral', 'Atender na agenda pastoral', 'Atende na própria agenda pastoral e escreve as anotações do atendimento (só quem atendeu lê)', 'institute', 'manage', 'sensitive', true, false),
    ('institute.patient_names.view', 'Ver nomes dos pacientes em todas as agendas', 'Nome e código do paciente nas agendas de todos (sem motivo e sem prontuário). Nunca vale para o master.', 'institute', 'view', 'personal', true, false),
    ('institute.classes.teach', 'Lançar presença nas minhas aulas', 'Professor: lança a presença só nas aulas do Instituto em que é o responsável', 'institute', 'manage', 'personal', true, false);

  -- 2. perfil novo e módulos adicionais novos
  insert into app.access_profiles (code, name, description, scope_type, is_system, is_active, church_id, kind, role_group, primary_allowed, scope_mode)
  values ('institute_teacher', 'Professor do Instituto', 'Lança a presença nas próprias aulas do Instituto', 'module', true, true, null, 'system', 'funcao', false, 'church');

  insert into private.inst_perm_1_backup (fname, def)
  select 'level_code_check', pg_get_constraintdef(oid) from pg_constraint where conrelid = 'app.level_permission_defaults'::regclass and conname = 'level_permission_defaults_level_code_check';
  if not found then raise exception 'INST_PERM_1: regra level_permission_defaults_level_code_check não encontrada'; end if;
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code = any (array['volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher']));

  insert into private.inst_perm_1_backup (fname, def)
  select 'institute_module', jsonb_build_object('kind', kind, 'ready', ready)::text from app.access_modules where code = 'institute';
  if not found then raise exception 'INST_PERM_1: módulo institute não encontrado'; end if;
  update app.access_modules set kind = 'nivel', ready = true where code = 'institute';
  insert into app.access_modules (code, name, description, kind, sort_order, ready, profile_code, is_active)
  select x.code, x.name, x.descr, 'adicional', x.ord, (select ready from app.access_modules where code = 'secretary'), x.code, true
    from (values ('institute_volunteer', 'Voluntário Instituto', 'Agenda (sem ver nomes), presença, entregas do Mercado e estoque do Mercado e da Farmácia', 240),
                 ('institute_teacher', 'Professor do Instituto', 'Presença nas próprias aulas do Instituto', 250)) x(code, name, descr, ord);

  -- 3. funções do Instituto em Módulos e níveis
  create temp table t_ip on commit drop as
  select p.id, p.code,
         case p.code when 'institute.view' then 'instituto' when 'institute.staff.manage' then 'institutoAdmin' when 'institute.courses.manage' then 'institutoCursos'
                     when 'solidarity_market.view' then 'instMercado' when 'pharmacy.view' then 'instFarmacia' when 'institute.care.health' then 'prontuario' end as menu_key
    from app.permissions p
   where p.is_active and p.module_code in ('institute', 'pharmacy', 'solidarity_market', 'solidarity_inventory')
     and not exists (select 1 from app.access_module_functions f where f.permission_id = p.id);
  select count(*) into v_n from t_ip;
  if v_n <> 39 then raise exception 'INST_PERM_1: esperava 39 funções do Instituto, achei %', v_n; end if;
  if exists (select 1 from app.access_module_functions f join t_ip t on t.menu_key = f.menu_key) then raise exception 'INST_PERM_1: chave de menu já usada'; end if;
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  select 'institute', id, menu_key, 100 + 10 * row_number() over (order by code), false from t_ip;

  -- 4. padrão por nível e por adicional = o perfil de hoje (nível: + Voluntário base) + as decisões do Diogo
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, t.id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = t.id and pp.effect = 'allow' and ap.church_id is null
                    and (ap.code = l.code or (l.code = any (v_lv) and ap.code = 'volunteer')))
         or (l.code, t.code) in (values ('pastor', 'institute.care.pastoral'), ('secretary', 'institute.patient_names.view'),
                                        ('health_professional', 'institute.care.health'), ('institute_volunteer', 'pharmacy.view'),
                                        ('institute_volunteer', 'solidarity_inventory.products.manage'), ('institute_teacher', 'institute.view'),
                                        ('institute_teacher', 'institute.classes.teach')),
         'INST_PERM_1: padrão = o perfil de hoje + decisões do Diogo (03-04/12)'
    from t_ip t cross join unnest(v_lv || v_ad) l(code)
   where not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = t.id);
  -- os 2 adicionais novos nas funções que já estavam em Módulos e níveis: padrão = o perfil de hoje
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, f.permission_id,
         exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
                  where pp.permission_id = f.permission_id and pp.effect = 'allow' and ap.church_id is null and ap.code = l.code),
         'INST_PERM_1: padrão = o perfil de hoje'
    from app.access_module_functions f cross join unnest(array['institute_volunteer', 'institute_teacher']) l(code)
   where not exists (select 1 from t_ip t where t.id = f.permission_id)
     and not exists (select 1 from app.level_permission_defaults d where d.church_id is null and d.level_code = l.code and d.permission_id = f.permission_id);

  -- 5. lista de adicionais vinda do banco
  execute $ddl$
    create function private.v39_adicionais() returns text[]
    language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
      select coalesce(array_agg(ap.code order by m.sort_order), '{}'::text[])
        from app.access_modules m
        join app.access_profiles ap on ap.code = coalesce(m.profile_code, m.code) and ap.church_id is null and ap.is_active
       where m.kind = 'adicional' and m.is_active   -- INST_PERM_1: adicional = o que Módulos e níveis marcar
    $f$
  $ddl$;
  execute 'revoke all on function private.v39_adicionais() from public, anon, authenticated';

  -- 6. regra única para outra conta (v39_pode_conta) e v39_pode chamando ela
  v_def := pg_get_functiondef('private.v39_pode(uuid,text)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('private.v39_pode(uuid,text)', v_def);
  v_novo := v_def;
  for r in select * from (values
      ('FUNCTION private.v39_pode(p_church_id uuid, p_permission_code text)', 'FUNCTION private.v39_pode_conta(p_church_id uuid, p_account uuid, p_permission_code text)'),
      ('v_me uuid := app.current_user_account_id();', 'v_me uuid := p_account; v_eu boolean := (p_account = app.current_user_account_id()); /* INST_PERM_1 */'),
      ($p$if private.has_active_profile_in_church(p_church_id, array['master']) then return true; end if;$p$,
       $p$if (coalesce(v_eu, false) and private.has_active_profile_in_church(p_church_id, array['master']))
         or (not coalesce(v_eu, false) and exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                                   where upa.church_user_access_id = v_cua and ap.code = 'master' and ap.is_active
                                                     and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))) then return true; end if;$p$),
      ('return app.has_permission(p_permission_code, p_church_id);', 'if not coalesce(v_eu, false) then return false; end if;   -- INST_PERM_1: outra conta só nas funções de Módulos e níveis
        return app.has_permission(p_permission_code, p_church_id);'),
      ($p$'volunteer', 'secretary', 'treasury', 'health_professional'];$p$, $p$'volunteer'] || private.v39_adicionais();   -- INST_PERM_1$p$),
      ($p$ap.code in ('secretary', 'treasury', 'health_professional')$p$, $p$ap.code = any (private.v39_adicionais())$p$)) x(de, para) loop
    if (length(v_novo) - length(replace(v_novo, r.de, ''))) / length(r.de) <> 1 then raise exception 'INST_PERM_1: private.v39_pode mudou (%)', left(r.de, 60); end if;
    v_novo := replace(v_novo, r.de, r.para);
  end loop;
  execute v_novo;
  execute 'revoke all on function private.v39_pode_conta(uuid, uuid, text) from public, anon, authenticated';
  execute $ddl$
    create or replace function private.v39_pode(p_church_id uuid, p_permission_code text) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select private.v39_pode_conta(p_church_id, app.current_user_account_id(), p_permission_code)   -- INST_PERM_1: mesma regra, conta de quem está logado
    $f$
  $ddl$;

  -- 7. adicionais pela lista do banco (has_permission, tela antiga, Módulos adicionais)
  for r in select * from (values ('app.has_permission(text,uuid,text,uuid)', 2), ('app.v39_set_profile_permissions(uuid,text,jsonb,text)', 1),
                                 ('app.v39_addon_functions_get(uuid,text)', 1), ('app.v39_addon_function_set(uuid,text,text,boolean,text)', 1)) x(f, n) loop
    v_def := pg_get_functiondef(r.f::regprocedure);
    insert into private.inst_perm_1_backup (fname, def) values (r.f, v_def);
    v_novo := replace(v_def, 'p_code not in ' || v_lista, 'not (p_code = any (private.v39_adicionais()))');
    if (length(v_novo) - length(replace(v_novo, ' in ' || v_lista, ''))) / length(' in ' || v_lista) + (v_novo <> v_def)::int <> r.n then
      raise exception 'INST_PERM_1: % mudou', r.f;
    end if;
    execute replace(v_novo, ' in ' || v_lista, ' = any (private.v39_adicionais())');
  end loop;

  -- 8. quem atende precisa da função
  v_def := pg_get_functiondef('private.v39_inst_my_prof(uuid)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('private.v39_inst_my_prof(uuid)', v_def);
  v_novo := replace(v_def, 'select app.current_institute_professional_id(p_church_id)',
    $p$select case when private.v39_pode(p_church_id, 'institute.care.health') or private.v39_pode(p_church_id, 'institute.care.pastoral')
                then app.current_institute_professional_id(p_church_id) end   /* INST_PERM_1: só com a função de atender */$p$);
  if v_novo = v_def then raise exception 'INST_PERM_1: private.v39_inst_my_prof mudou'; end if;
  execute v_novo;

  -- 9. dados do Instituto: ver nomes pela função (nunca o master), janela de 12 meses, pessoas que podem ser ligadas a uma agenda
  v_def := pg_get_functiondef('app.v39_inst_dados(uuid,date,date)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_inst_dados(uuid,date,date)', v_def);
  v_novo := v_def;
  for r in select * from (values
      ('v_sec := private.has_active_profile_in_church(p_church_id, v_ver);',
       $p$v_sec := private.v39_pode(p_church_id, 'institute.patient_names.view') and not private.has_active_profile_in_church(p_church_id, array['master']);   -- INST_PERM_1$p$),
      ('coalesce(p_de, current_date - 31)', 'coalesce(p_de, current_date - 365)'),
      ('coalesce(p_ate, current_date + 120)', 'coalesce(p_ate, current_date + 365)')) x(de, para) loop
    if (length(v_novo) - length(replace(v_novo, r.de, ''))) / length(r.de) <> 1 then raise exception 'INST_PERM_1: app.v39_inst_dados mudou (%)', left(r.de, 50); end if;
    v_novo := replace(v_novo, r.de, r.para);
  end loop;
  v_i := strpos(v_novo, $p$'elegiveis', case when v_ger then$p$);
  v_j := strpos(v_novo, $p$else '[]'::jsonb end);$p$);
  if v_i = 0 or v_j < v_i then raise exception 'INST_PERM_1: app.v39_inst_dados mudou (elegiveis)'; end if;
  v_novo := left(v_novo, v_i - 1) || $p$'elegiveis', case when v_ger then coalesce((   -- INST_PERM_1: quem tem a função de atender (Módulos e níveis), sem o master
      select jsonb_agg(jsonb_build_object('pessoaId', z.pid, 'nome', z.nome, 'usuario', z.usuario,
               'perfil', case when z.saude then 'health_professional' else 'pastor' end,
               'tipos', to_jsonb(array_remove(array[case when z.saude then 'saude' end, case when z.past then 'pastoral' end], null)),
               'profissionalId', (select ip.id from app.institute_professionals ip where ip.church_id = p_church_id and ip.person_id = z.pid and ip.active order by ip.created_at limit 1)) order by z.nome)
        from (select distinct on (pe.id) pe.id as pid, pe.full_name as nome, coalesce(to_jsonb(ua)->>'username', '') as usuario,
                     private.v39_pode_conta(p_church_id, ua.id, 'institute.care.health') as saude,
                     private.v39_pode_conta(p_church_id, ua.id, 'institute.care.pastoral') as past
                from app.user_accounts ua
                join app.people pe on pe.id = ua.person_id
                join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
               where ua.status = 'active'
                 and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                  where upa.church_user_access_id = cua.id and ap.code = 'master' and (upa.valid_until is null or upa.valid_until > now()))
               order by pe.id) z
       where z.saude or z.past), '[]'::jsonb)
      $p$ || substr(v_novo, v_j);
  execute v_novo;

  -- 10. agenda: a Secretaria liga a pessoa que tem a função; o vínculo de profissional é criado sozinho
  v_def := pg_get_functiondef('app.v39_inst_save_agenda(uuid,jsonb)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_inst_save_agenda(uuid,jsonb)', v_def);
  execute $ddl$
    create or replace function app.v39_inst_save_agenda(p_church_id uuid, p jsonb) returns jsonb
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_me uuid; v_id uuid := nullif(p->>'id', '')::uuid; v_tit text := btrim(coalesce(p->>'titulo', '')); v_prof uuid := nullif(p->>'profissionalId', '')::uuid;
      v_tipo text := coalesce(nullif(p->>'tipo', ''), 'saude'); v_pes uuid := nullif(p->>'pessoaId', '')::uuid; v_atual uuid; v_func text; v_ok boolean;
    begin
      v_me := private.v39_est_need(p_church_id, array['institute.staff.manage']);
      if length(v_tit) < 2 then perform app.raise_domain_error('AGENDA_TITLE_REQUIRED', 'Informe o titulo da agenda'); end if;
      v_func := case when v_tipo = 'pastoral' then 'institute.care.pastoral' else 'institute.care.health' end;   -- INST_PERM_1
      if v_prof is null and v_pes is not null then
        select ip.id into v_prof from app.institute_professionals ip where ip.church_id = p_church_id and ip.person_id = v_pes and ip.active order by ip.created_at limit 1;
      end if;
      if v_prof is not null and not exists (select 1 from app.institute_professionals where id = v_prof and church_id = p_church_id) then perform app.raise_domain_error('PROFESSIONAL_NOT_FOUND', 'Profissional nao encontrado'); end if;
      if v_id is not null then select g.professional_id into v_atual from app.institute_agendas g where g.id = v_id and g.church_id = p_church_id; end if;
      -- pessoa nova na agenda: precisa ter a função de atender (Módulos e níveis) e não pode ser o master
      if (v_prof is null and v_pes is not null) or (v_prof is not null and v_prof is distinct from v_atual) then
        if v_pes is null then select ip.person_id into v_pes from app.institute_professionals ip where ip.id = v_prof; end if;
        select bool_or(private.v39_pode_conta(p_church_id, ua.id, v_func)
                       and not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                                        where upa.church_user_access_id = cua.id and ap.code = 'master' and (upa.valid_until is null or upa.valid_until > now())))
          into v_ok
          from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
         where ua.person_id = v_pes and ua.status = 'active';
        if not coalesce(v_ok, false) then
          perform app.raise_domain_error('PROFESSIONAL_NOT_ALLOWED', case when v_tipo = 'pastoral' then 'Esta pessoa nao tem a funcao Atender na agenda pastoral'
                                                                         else 'Esta pessoa nao tem a funcao Atender na agenda de saude' end);
        end if;
        if v_prof is null then
          insert into app.institute_professionals (church_id, person_id, name, specialty, active)
          select p_church_id, pe.id, left(pe.full_name, 120), case when v_tipo = 'pastoral' then 'Pastor' end, true from app.people pe where pe.id = v_pes
          returning id into v_prof;
        end if;
      end if;
      if v_id is null then
        insert into app.institute_agendas (church_id, professional_id, agenda_type, title, active, settings) values (p_church_id, v_prof, v_tipo, left(v_tit, 120), coalesce((p->>'ativa')::boolean, true), coalesce(p->'config', '{}'::jsonb)) returning id into v_id;
      else
        update app.institute_agendas set professional_id = v_prof, agenda_type = v_tipo, title = left(v_tit, 120), active = coalesce((p->>'ativa')::boolean, active), settings = coalesce(p->'config', settings), updated_at = now()
         where id = v_id and church_id = p_church_id;
        if not found then perform app.raise_domain_error('INSTITUTE_AGENDA_NOT_FOUND', 'Agenda nao encontrada'); end if;
      end if;
      return jsonb_build_object('ok', true, 'id', v_id, 'profissionalId', v_prof);
    end $f$
  $ddl$;

  -- 11. presença: quem tem a função de gerir presença, ou o professor responsável pela aula
  v_def := pg_get_functiondef('app.v39_save_institute_attendance(uuid,uuid,jsonb,text)'::regprocedure);
  insert into private.inst_perm_1_backup (fname, def) values ('app.v39_save_institute_attendance(uuid,uuid,jsonb,text)', v_def);
  v_novo := replace(v_def, $p$not app.has_permission('institute.attendance.manage',p_church_id,'church',p_church_id) then$p$,
    $p$not (app.has_permission('institute.attendance.manage',p_church_id,'church',p_church_id) or (private.v39_pode(p_church_id, 'institute.classes.teach') and exists (select 1 from app.institute_sessions s join app.user_accounts ua on ua.person_id = s.responsible_person_id where s.id = p_session_id and ua.id = v_actor))) then   /* INST_PERM_1: professor da aula */$p$);
  if v_novo = v_def then raise exception 'INST_PERM_1: app.v39_save_institute_attendance mudou'; end if;
  execute v_novo;

  drop table t_ip;
end $a$;$q$;
    raise exception 'FALHOU R8: rodou 2x';
  exception when others then
    if sqlerrm like 'FALHOU%' then raise; end if;
    if sqlerrm not like '%já está aplicado%' then raise exception 'FALHOU R8: erro inesperado: %', sqlerrm; end if;
  end;
  v_res := v_res || 'R8 rodar 2x recusado; ';

  -- R9
  execute $q$do $r$
declare r record; v_bk jsonb;
begin
  if to_regclass('private.inst_perm_1_backup') is null then raise exception 'INST_PERM_1 não está aplicado'; end if;
  if (select count(*) from private.inst_perm_1_backup where fname like '%(%') <> 9 then raise exception 'INST_PERM_1_reverter: cópia incompleta'; end if;

  create temp table t_ip on commit drop as
  select permission_id id from app.level_permission_defaults where church_id is null and reason like 'INST_PERM_1: padrão = o perfil de hoje +%' group by permission_id;
  if (select count(*) from t_ip) <> 39 then raise exception 'INST_PERM_1_reverter: esperava 39 funções, achei %', (select count(*) from t_ip); end if;
  if exists (select 1 from app.level_permission_defaults d where d.church_id is not null and d.updated_at > (select min(saved_at) from private.inst_perm_1_backup)
              and (d.permission_id in (select id from t_ip) or d.level_code in ('institute_volunteer', 'institute_teacher')))
     or exists (select 1 from app.level_permission_changes c where c.changed_at > (select min(saved_at) from private.inst_perm_1_backup)
                 and (c.permission_id in (select id from t_ip) or c.level_code in ('institute_volunteer', 'institute_teacher'))) then
    raise exception 'INST_PERM_1_reverter: o master já ajustou funções do Instituto ou os adicionais novos em Módulos e níveis. Reverter apagaria esse ajuste.';
  end if;
  if exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id where ap.code = 'institute_teacher') then
    raise exception 'INST_PERM_1_reverter: há pessoa com o adicional Professor do Instituto. Encerrar com motivo antes de reverter.';
  end if;
  if exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
              where p.code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach')) then
    raise exception 'INST_PERM_1_reverter: alguma função nova foi dada ou bloqueada na ficha de alguém. Conferir antes de reverter.';
  end if;

  -- 1. funções como eram (v39_pode antes de tirar a v39_pode_conta; v39_adicionais por último)
  for r in select * from private.inst_perm_1_backup where fname like '%(%' order by (fname = 'private.v39_pode(uuid,text)') desc, fname loop
    execute r.def;
  end loop;
  drop function private.v39_pode_conta(uuid, uuid, text);
  drop function private.v39_adicionais();

  -- 2. padrão, funções em Módulos e níveis, módulos e perfil novos
  delete from app.level_permission_defaults where church_id is null and reason like 'INST_PERM_1%';
  delete from app.access_module_functions f using t_ip t where f.permission_id = t.id;
  delete from app.access_modules where code in ('institute_volunteer', 'institute_teacher');
  select def::jsonb into v_bk from private.inst_perm_1_backup where fname = 'institute_module';
  update app.access_modules set kind = v_bk->>'kind', ready = (v_bk->>'ready')::boolean where code = 'institute';
  delete from app.access_profiles where code = 'institute_teacher';

  -- 3. regra dos níveis como era
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  execute 'alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check '
          || (select def from private.inst_perm_1_backup where fname = 'level_code_check');

  -- 4. funções novas
  delete from app.permissions where code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach');

  drop table private.inst_perm_1_backup;
  drop table t_ip;
end $r$;$q$;

  -- sonda: cada usuário × cada permissão ativa de antes (has_permission e v39_pode), chaves do menu e o que a tela do Instituto libera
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
  select u.au, '#inst', x::jsonb -> 'perm' ->> 'verNomes', x::jsonb -> 'perm' ->> 'profissionalId'
    from t_us u cross join lateral (select pg_temp.g_sub(u.au, format('select app.v39_inst_dados(%L::uuid)::text', v_ch)) x) q
   where x not like 'X:%';

  select count(*) into v_d from t_sonda s full join t_antes a on a.au = s.au and a.p = s.p
   where s.au is null or a.au is null or s.hp is distinct from a.hp or s.vp is distinct from a.vp;
  if v_d > 0 then
    select string_agg(coalesce(s.p, a.p) || ' ' || coalesce(a.hp, '-') || '>' || coalesce(s.hp, '-'), ' | ') into v_x
      from (select * from t_sonda) s full join t_antes a on a.au = s.au and a.p = s.p
     where s.au is null or a.au is null or s.hp is distinct from a.hp or s.vp is distinct from a.vp;
    raise exception 'FALHOU R9: reverter deixou % diferença(s): %', v_d, left(v_x, 400);
  end if;
  v_res := v_res || 'R9 reverter volta idêntico';

  raise exception 'TESTE INST_PERM_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
