-- PERFIS_FIM_A_aplicar (03/12/2026): Financeiro, Pessoas, Eventos e Usuários entram em Módulos e níveis, sem mudar o acesso de ninguém.
-- Decisão do Diogo (03/12): levar essas funções para Módulos e níveis antes de retirar a tela "Níveis e perfis".
-- Como era: essas funções (permissões) só se ajustavam por perfil, na tela antiga (app.profile_permissions). A regra única
--   private.v39_pode mandava para app.has_permission, e o Financeiro tinha regra própria (private.v39_fin_has).
-- Como fica:
--   1. app.access_module_functions ganha 59 funções: Financeiro (41), Pessoas (criar, juntar, foto, ver), Cultos e eventos (5 de eventos)
--      e Usuários e acessos (9; a suspensão em todas as igrejas e o pedido de acesso público ficam de fora).
--   2. O padrão do sistema por nível (app.level_permission_defaults, igreja nula) = o que o perfil do nível dava + o que o Voluntário
--      base (que todo usuário tem) dava. Para Secretaria, Tesouraria e Profissional de saúde = o que o perfil dava. O ajuste que a
--      igreja já fez na Tesouraria continua valendo.
--   3. Financeiro e Usuários e acessos ficam prontos (ready) para ajustar em Módulos e níveis.
--   4. Uma regra só:
--      - app.has_permission passa a responder por private.v39_pode quando a função está em Módulos e níveis
--        (a exceção de bloqueio ou liberação na ficha continua valendo como antes);
--      - private.v39_fin_has (todas as telas do Financeiro) também;
--      - app.v39_my_module_access (módulos do menu) também.
--   Perfis que não são nível nem adicional (perfis da igreja, equipe de ministério, Voluntário Instituto/Lar de Vida) seguem
--   valendo pelo perfil, como hoje, até a PERFIS_FIM_B.
-- Reverter: sql/PERFIS_FIM_A_reverter.sql (cópias em private.perfis_fim_a_backup).

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.access_module_functions) = 70 as funcoes_em_modulos_e_niveis,
       (select count(*) from app.level_permission_defaults where reason like 'PERFIS_FIM_A%') = 59 * 8 as padrao_por_nivel,
       (select bool_and(ready) from app.access_modules where code in ('financial', 'access')) as financeiro_e_usuarios_prontos,
       pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) like '%PERFIS_FIM_A%' as regra_central,
       pg_get_functiondef('private.v39_fin_has(uuid,text)'::regprocedure) like '%v39_pode%' as financeiro_pela_regra,
       pg_get_functiondef('app.v39_my_module_access(uuid)'::regprocedure) like '%PERFIS_FIM_A%' as menu_pela_regra;
