-- INST_PERM_1_aplicar (04/12/2026): Instituto, Mercado e Farmácia entram em Módulos e níveis; as atividades do Instituto viram módulos adicionais do Voluntário.
-- Decisões do Diogo (03 e 04/12):
--   - Voluntário Instituto = Voluntário + adicional "Voluntário Instituto": agenda (sem ver nomes), presença, entregas do Mercado e estoque
--     do Mercado e da Farmácia (o antigo "Voluntário Estoque" entra aqui). Na Farmácia só o estoque: sem receitas, sem entregas, sem nomes.
--   - Professor do Instituto = Voluntário + adicional novo: lança presença só nas aulas em que é o responsável.
--   - Profissional de saúde e Secretaria seguem adicionais (ADIC_1). O pastor atende pela função do nível, sem cadastro à parte.
--   - Agenda: a Secretaria cria e escolhe a pessoa que tem a função de atender; o banco cria o vínculo de profissional sozinho.
--     Pastor e profissional de saúde veem e editam a própria agenda; janela de 12 meses para trás e para frente.
--     Anotações = pastor; prontuário = profissional de saúde (cada um lê só o que escreveu, como hoje).
-- Como fica:
--   1. 4 funções novas: Atender na agenda de saúde, Atender na agenda pastoral, Ver nomes dos pacientes em todas as agendas, Lançar presença nas minhas aulas.
--   2. Perfil novo "Professor do Instituto" e 2 módulos adicionais novos (Voluntário Instituto, Professor do Instituto).
--      A lista de adicionais deixa de ser fixa no código: vale o que app.access_modules marcar como 'adicional' (private.v39_adicionais).
--   3. 39 funções do Instituto (35 de hoje + 4 novas) entram em Módulos e níveis (módulo Instituto, agora por nível e pronto para ajustar).
--      Padrão = o que o perfil dá hoje, mais: pastor atende na agenda pastoral; Secretaria vê nomes; Profissional de saúde atende na agenda
--      de saúde; Voluntário Instituto vê a Farmácia e cuida do estoque (produtos); Professor vê o Instituto e lança presença nas aulas dele.
--   4. private.v39_pode_conta(igreja, conta, função): a mesma regra única, para conferir outra pessoa (quem pode ser ligado a uma agenda).
--      private.v39_pode passa a chamar a v39_pode_conta com a conta de quem está logado (mesma resposta).
--   5. Instituto: quem atende precisa da função (v39_inst_my_prof); "ver nomes" pela função e nunca para o master (dado de saúde);
--      a agenda liga a pessoa com a função; a presença aceita o professor responsável pela aula.
-- Reverter: sql/INST_PERM_1_reverter.sql (cópias em private.inst_perm_1_backup). Reverter a INST_PERM_1 antes de qualquer reverter da PERFIS_FIM_A.

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_module_functions f where f.module_code = 'institute') = 39 as funcoes_do_instituto,
       (select count(*) from app.permissions where code in ('institute.care.health', 'institute.care.pastoral', 'institute.patient_names.view', 'institute.classes.teach')) = 4 as funcoes_novas,
       private.v39_adicionais() @> array['secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher'] as adicionais,
       to_regprocedure('private.v39_pode_conta(uuid,uuid,text)') is not null as regra_para_outra_conta,
       pg_get_functiondef('private.v39_inst_my_prof(uuid)'::regprocedure) like '%institute.care%' as atender_pela_funcao,
       pg_get_functiondef('app.v39_save_institute_attendance(uuid,uuid,jsonb,text)'::regprocedure) like '%classes.teach%' as presenca_do_professor;
