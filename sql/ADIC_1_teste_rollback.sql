-- ADIC_1_teste_rollback: aplica a ADIC_1 e prova que NINGUÉM muda de acesso no dia 1, e que o ajuste por igreja funciona:
--   R1  todas as permissões ativas × cada usuário da igreja (com um voluntário que recebe, só nesta transação, os 3 adicionais):
--       app.has_permission e private.v39_pode antes e depois: idênticos;
--   R2  a tela antiga (leitura do perfil) devolve o mesmo de antes;
--   R3  o master ajusta Tesouraria, Secretaria e Profissional de saúde nesta igreja e vale na hora (has_permission, v39_pode e a tela);
--   R4  travas: só master altera, pastor vê, motivo, função crítica, adicional e função inválidos;
--   R5  o ajuste é só desta igreja (outra igreja segue o padrão do sistema);
--   R6  a tela antiga recusa mudar os 3 adicionais (ADDON_MOVED) e continua mudando os outros perfis;
--   R7  aplicar 2x recusado; reverter recusa com ajuste e volta idêntico.
-- Gerado a partir de ADIC_1_aplicar.sql e ADIC_1_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE ADIC_1 CONCLUIDO (nada foi gravado): R1 ... R7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_vol record; v_pas record;
  v_md5_antes text; v_md5_depois text; v_r text; v_res text := ''; v_n int; v_err int; v_j jsonb; v_tela_antes text;
  u record;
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
  if v_master is null then raise exception 'TESTE ADIC_1: nenhum master com conta na igreja'; end if;
  select * into v_vol from t_us where perfis like '%volunteer_level%' and perfis not similar to '%(master|pastor|secretary|treasury|health_professional)%' limit 1;
  if v_vol.au is null then raise exception 'TESTE ADIC_1: nenhum voluntário sem adicional para simular'; end if;
  select * into v_pas from t_us where perfis like '%pastor%' and perfis not like '%master%' limit 1;

  -- voluntário com os 3 adicionais (só nesta transação), para o R1 cobrir Tesouraria e Profissional de saúde
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason)
  select v_vol.cua, id, 'teste ADIC_1' from app.access_profiles where church_id is null and code in ('secretary', 'treasury', 'health_professional');

  create temp table t_perm on commit drop as select code from app.permissions where is_active;
  create temp table t_antes (au text, p text, hp text, vp text) on commit drop;

  -- ANTES
  insert into t_antes select u2.au, p.code,
         pg_temp.g_sub(u2.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, v_ch)),
         pg_temp.g_sub(u2.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, p.code))
    from t_us u2 cross join t_perm p;
  v_tela_antes := pg_temp.g_como(v_master, format('select md5(app.v39_profile_permissions(%L::uuid, %L)::text)', v_ch, 'treasury'));
  execute 'select md5(pg_get_functiondef(''app.has_permission(text,uuid,text,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''private.v39_pode(uuid,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_set_profile_permissions(uuid,text,jsonb,text)''::regprocedure)
             || ''|'' || (select pg_get_constraintdef(oid) from pg_constraint where conname = ''level_permission_defaults_level_code_check'')
             || ''|'' || (select count(*) from app.level_permission_defaults) || ''|'' || (select count(*) from app.profile_permissions))' into v_md5_antes;

  -- APLICA
  execute $q$do $a$
declare v_n int; v_d text; r record; v_f text;
begin
  if to_regclass('app.level_permission_defaults') is null then raise exception 'ADIC_1: aplique antes a ACESSO_MOD_2'; end if;
  if to_regclass('private.adic1_backup') is not null or to_regprocedure('private.v39_adic_permite(uuid,text,uuid)') is not null then
    raise exception 'ADIC_1 já está aplicado';
  end if;
  select count(*) into v_n from app.access_profiles where church_id is null and code in ('secretary', 'treasury', 'health_professional') and is_active;
  if v_n <> 3 then raise exception 'ADIC_1: esperava os 3 perfis adicionais do sistema, achei %', v_n; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
              where ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional')
                and (pp.effect <> 'allow' or pp.requires_additional_authorization)) then
    raise exception 'ADIC_1: perfil adicional com bloqueio ou autorização extra; rever antes de aplicar';
  end if;

  create table private.adic1_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.adic1_backup from public, anon, authenticated;

  -- 1. a tabela de funções por nível passa a guardar também Tesouraria e Profissional de saúde
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary', 'treasury', 'health_professional'));

  -- 2. o que o adicional libera nesta igreja
  create function private.v39_adic_permite(p_church_id uuid, p_code text, p_permission_id uuid) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select coalesce(
      (select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = p_code and d.permission_id = p_permission_id),
      exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
               where ap.church_id is null and ap.code = p_code and pp.permission_id = p_permission_id
                 and pp.effect = 'allow' and pp.requires_additional_authorization = false))
  $f$;
  revoke all on function private.v39_adic_permite(uuid, text, uuid) from public, anon, authenticated;

  -- 3, 4 e 6: troca exata de trechos (cada trecho tem que aparecer 1 vez; a definição antiga vai para a cópia)
  create temp table t_ad1 (fn text, pat text, novo text) on commit drop;
  insert into t_ad1 values
    ('app.has_permission(text,uuid,text,uuid)',
     $p$and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false$p$,
     $p$and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false
       and not (ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional'))   -- ADIC_1: adicionais por igreja
  ) or exists (
    select 1 from app.user_profile_assignments upa
      join app.access_profiles ap on ap.id = upa.profile_id
     where upa.church_user_access_id = v_access_id and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
       and ap.is_active = true and ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional')
       and private.v39_adic_permite(p_church_id, ap.code, v_permission_id)$p$),
    ('private.v39_pode(uuid,text)',
     $p$array_agg(ap.code) filter (where ap.code = 'secretary')$p$,
     $p$array_agg(ap.code) filter (where ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional'))$p$),
    ('private.v39_pode(uuid,text)',
     $p$-- 4) módulo adicional (Secretaria)$p$,
     $p$-- 4) módulo adicional (Secretaria, Tesouraria, Profissional de saúde: ADIC_1)$p$),
    ('app.v39_set_profile_permissions(uuid,text,jsonb,text)',
     $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$,
     $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;
  if p_profile_code in ('secretary', 'treasury', 'health_professional') then   -- ADIC_1
    perform app.raise_domain_error('ADDON_MOVED', 'Este modulo adicional agora e ajustado em Modulos e niveis, por igreja');
  end if;$p$);
  for v_f in select distinct fn from t_ad1 order by 1 loop
    v_d := pg_get_functiondef(v_f::regprocedure);
    insert into private.adic1_backup (fname, def) values (v_f, v_d);
    for r in select * from t_ad1 where fn = v_f loop
      if (length(v_d) - length(replace(v_d, r.pat, ''))) / length(r.pat) <> 1 then
        raise exception 'ADIC_1: % mudou (trecho %)', v_f, left(r.pat, 80);
      end if;
      v_d := replace(v_d, r.pat, r.novo);
    end loop;
    execute v_d;
  end loop;

  -- 5. tela Módulos e níveis › Módulos adicionais
  create function app.v39_addon_functions_get(p_church_id uuid, p_code text) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_prof app.access_profiles%rowtype;
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      select * into v_prof from app.access_profiles where church_id is null and code = p_code and code in ('secretary', 'treasury', 'health_professional');
      if v_prof.id is null then perform app.raise_domain_error('ADDON_INVALID', 'Modulo adicional invalido'); end if;
      return jsonb_build_object(
        'podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'adicional', jsonb_build_object('code', v_prof.code, 'nome', v_prof.name, 'descricao', v_prof.description),
        'usuarios', (select count(distinct upa.church_user_access_id) from app.user_profile_assignments upa
                       join app.church_user_access cua on cua.id = upa.church_user_access_id
                      where upa.profile_id = v_prof.id and cua.church_id = p_church_id and cua.status = 'active'
                        and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())),
        'funcoes', coalesce((select jsonb_agg(x order by x->>'modulo', x->>'code') from (
            select jsonb_build_object(
                     'code', p.code, 'nome', coalesce(p.name, p.code), 'descricao', coalesce(p.description, ''),
                     'modulo', coalesce(p.module_code, 'outros'), 'sensibilidade', coalesce(p.sensitivity, ''),
                     'tela', f.module_code is not null,
                     'critica', coalesce(f.critical, false),
                     'padrao', z.padrao,
                     'liberada', coalesce(z.igreja, z.padrao),
                     'ajustado', z.igreja is not null) x
              from app.permissions p
              left join app.access_module_functions f on f.permission_id = p.id
              cross join lateral (select
                  (select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = v_prof.code and d.permission_id = p.id) igreja,
                  case when f.module_code is not null
                       then coalesce((select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = v_prof.code and d.permission_id = p.id), false)
                       else exists (select 1 from app.profile_permissions pp where pp.profile_id = v_prof.id and pp.permission_id = p.id
                                     and pp.effect = 'allow' and pp.requires_additional_authorization = false) end padrao) z
             where p.is_active) q), '[]'::jsonb));
    end $f$;
  revoke all on function app.v39_addon_functions_get(uuid, text) from public, anon;
  grant execute on function app.v39_addon_functions_get(uuid, text) to authenticated;

  create function app.v39_addon_function_set(p_church_id uuid, p_code text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_reason text := nullif(btrim(p_reason), ''); v_pid uuid; v_crit boolean;
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera os modulos adicionais');
      end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if p_code is null or p_code not in ('secretary', 'treasury', 'health_professional') then
        perform app.raise_domain_error('ADDON_INVALID', 'Modulo adicional invalido');
      end if;
      select p.id, coalesce(f.critical, false) into v_pid, v_crit
        from app.permissions p left join app.access_module_functions f on f.permission_id = p.id
       where p.code = p_permission_code and p.is_active;
      if v_pid is null then perform app.raise_domain_error('FUNCTION_INVALID', 'Funcao invalida'); end if;
      if v_crit then perform app.raise_domain_error('FUNCTION_LOCKED', 'Funcao critica: so o Pastor'); end if;
      insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason, updated_at, updated_by_user_account_id)
      values (p_church_id, p_code, v_pid, p_allowed, v_reason, now(), v_actor)
      on conflict (church_id, level_code, permission_id) where church_id is not null
      do update set allowed = excluded.allowed, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
      insert into app.level_permission_changes (church_id, level_code, permission_id, allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_code, v_pid, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'adicional', p_code, 'funcao', p_permission_code, 'ligado', p_allowed);
    end $f$;
  revoke all on function app.v39_addon_function_set(uuid, text, text, boolean, text) from public, anon;
  grant execute on function app.v39_addon_function_set(uuid, text, text, boolean, text) to authenticated;
end $a$;$q$;

  -- R1: todas as permissões, todos os usuários (e o voluntário com os 3 adicionais): idêntico
  v_err := 0; v_n := 0;
  for u in select a.*, pg_temp.g_sub(a.au, format('select app.has_permission(%L, %L::uuid)::text', a.p, v_ch)) hp2,
                  pg_temp.g_sub(a.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, a.p)) vp2 from t_antes a loop
    v_n := v_n + 2;
    if u.hp is distinct from u.hp2 or u.vp is distinct from u.vp2 then
      v_err := v_err + 1;
      if v_err <= 5 then raise notice 'R1 diferente: % % has_permission % -> %, v39_pode % -> %', u.au, u.p, u.hp, u.hp2, u.vp, u.vp2; end if;
    end if;
  end loop;
  if v_err > 0 then raise exception 'FALHOU R1: % de % respostas mudaram', v_err, v_n; end if;
  if (select count(*) from t_antes where au = v_vol.au and hp = 'true') < 30 then raise exception 'FALHOU R1: o voluntário simulado não recebeu os adicionais'; end if;
  v_res := v_res || format('R1 %s respostas iguais (%s usuários × %s permissões, com Tesouraria e Profissional de saúde simulados); ',
                           v_n, (select count(*) from t_us), (select count(*) from t_perm));

  -- R2: tela antiga (leitura) igual
  if pg_temp.g_como(v_master, format('select md5(app.v39_profile_permissions(%L::uuid, %L)::text)', v_ch, 'treasury')) is distinct from v_tela_antes then
    raise exception 'FALHOU R2: a leitura da tela antiga mudou';
  end if;
  v_res := v_res || 'R2 tela antiga (leitura) igual; ';

  -- R3: o master ajusta nesta igreja e vale na hora
  v_r := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'treasury', 'financial.expenses.pay', 'teste ADIC_1'));
  if v_r like 'X:%' then raise exception 'FALHOU R3 set tesouraria: %', v_r; end if;
  -- o voluntário tem Secretaria e Tesouraria; Secretaria não paga despesa, então perde
  if pg_temp.g_sub(v_vol.au, format('select app.has_permission(%L, %L::uuid)::text', 'financial.expenses.pay', v_ch)) <> 'false' then
    raise exception 'FALHOU R3: Tesouraria sem "pagar despesa" ainda paga';
  end if;
  if pg_temp.g_sub(v_vol.au, format('select app.has_permission(%L, %L::uuid)::text', 'financial.expenses.view', v_ch)) <> 'true' then
    raise exception 'FALHOU R3: Tesouraria perdeu o que não foi mexido';
  end if;
  v_j := pg_temp.g_como(v_master, format('select app.v39_addon_functions_get(%L::uuid, %L)::text', v_ch, 'treasury'))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j->'funcoes') f where f->>'code' = 'financial.expenses.pay'
                   and f->>'liberada' = 'false' and f->>'padrao' = 'true' and f->>'ajustado' = 'true') then
    raise exception 'FALHOU R3: a tela não mostra o ajuste';
  end if;
  if (v_j->>'usuarios')::int < 1 or (v_j->>'podeAlterar') <> 'true' then raise exception 'FALHOU R3: tela %', left(v_j::text, 200); end if;
  -- Secretaria sem "criar cultos" nesta igreja: v39_pode e a coluna Secretaria em Módulos e níveis
  perform pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'secretary', 'worship.create', 'teste ADIC_1'));
  if pg_temp.g_sub(v_vol.au, format('select private.v39_pode(%L::uuid, %L)::text', v_ch, 'worship.create')) <> 'false' then
    raise exception 'FALHOU R3: Secretaria sem criar cultos ainda cria';
  end if;
  v_j := pg_temp.g_como(v_master, format('select app.v39_level_functions_get(%L::uuid)::text', v_ch))::jsonb;
  if not exists (select 1 from jsonb_array_elements(v_j->'funcoes') f where f->>'code' = 'worship.create' and f->'niveis'->>'secretary' = 'false') then
    raise exception 'FALHOU R3: Módulos e níveis não mostra a Secretaria ajustada';
  end if;
  -- Profissional de saúde ganha a consulta completa nesta igreja
  perform pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'health_professional', 'events.view', 'teste ADIC_1'));
  if pg_temp.g_sub(v_vol.au, format('select app.has_permission(%L, %L::uuid)::text', 'events.view', v_ch)) <> 'true' then
    raise exception 'FALHOU R3: Profissional de saúde liberado não ganhou a função';
  end if;
  -- quem não tem o adicional não muda
  for u in select * from t_us where au <> v_vol.au and perfis not similar to '%(master|treasury)%' loop
    if pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', 'events.view', v_ch))
       is distinct from (select hp from t_antes where au = u.au and p = 'events.view') then
      raise exception 'FALHOU R3: ajuste do adicional mudou quem não tem o adicional';
    end if;
  end loop;
  v_res := v_res || 'R3 ajuste por igreja vale na hora (Tesouraria, Secretaria, Profissional de saúde); ';

  -- R4: travas
  v_r := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'secretary', 'access.view', 'teste'));
  if v_r not like '%FUNCTION_LOCKED%' then raise exception 'FALHOU R4 crítica: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'secretary', 'events.view', ' '));
  if v_r not like '%REASON_REQUIRED%' then raise exception 'FALHOU R4 motivo: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'pastor', 'events.view', 'teste'));
  if v_r not like '%ADDON_INVALID%' then raise exception 'FALHOU R4 adicional inválido: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'secretary', 'nao.existe', 'teste'));
  if v_r not like '%FUNCTION_INVALID%' then raise exception 'FALHOU R4 função inválida: %', v_r; end if;
  v_r := pg_temp.g_como(v_vol.au, format('select app.v39_addon_functions_get(%L::uuid, %L)::text', v_ch, 'secretary'));
  if v_r not like '%PERMISSION_DENIED%' then raise exception 'FALHOU R4 voluntário vê a tela: %', left(v_r, 120); end if;
  if v_pas.au is not null then
    v_r := pg_temp.g_como(v_pas.au, format('select app.v39_addon_functions_get(%L::uuid, %L)::text', v_ch, 'secretary'));
    if v_r like 'X:%' or (v_r::jsonb->>'podeAlterar') <> 'false' then raise exception 'FALHOU R4 pastor vê sem alterar: %', left(v_r, 120); end if;
    v_r := pg_temp.g_como(v_pas.au, format('select app.v39_addon_function_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'secretary', 'events.view', 'teste'));
    if v_r not like '%PERMISSION_DENIED%' then raise exception 'FALHOU R4 pastor alterou: %', v_r; end if;
  end if;
  v_res := v_res || 'R4 travas ok (só master, motivo, crítica, inválidos' || case when v_pas.au is null then '; sem pastor para testar' else ', pastor só vê' end || '); ';

  -- R5: só nesta igreja
  if (select private.v39_adic_permite(gen_random_uuid(), 'treasury', (select id from app.permissions where code = 'financial.expenses.pay'))) is not true
     or (select private.v39_adic_permite(v_ch, 'treasury', (select id from app.permissions where code = 'financial.expenses.pay'))) is not false then
    raise exception 'FALHOU R5: o ajuste vazou para outra igreja';
  end if;
  v_res := v_res || 'R5 ajuste só nesta igreja; ';

  -- R6: tela antiga
  v_r := pg_temp.g_como(v_master, format('select app.v39_set_profile_permissions(%L::uuid, %L, %L::jsonb, %L)::text', v_ch, 'treasury', '[]', 'teste ADIC_1'));
  if v_r not like '%ADDON_MOVED%' then raise exception 'FALHOU R6 tela antiga mudou adicional: %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_set_profile_permissions(%L::uuid, %L, %L::jsonb, %L)::text', v_ch, 'volunteer', '[]', 'teste ADIC_1'));
  if v_r like 'X:%' then raise exception 'FALHOU R6 tela antiga parou para os outros perfis: %', v_r; end if;
  v_res := v_res || 'R6 tela antiga recusa os adicionais e segue para os outros; ';

  -- R7: aplicar 2x recusado; reverter recusa com ajuste; reverter volta idêntico
  begin
    execute $q$do $a$
declare v_n int; v_d text; r record; v_f text;
begin
  if to_regclass('app.level_permission_defaults') is null then raise exception 'ADIC_1: aplique antes a ACESSO_MOD_2'; end if;
  if to_regclass('private.adic1_backup') is not null or to_regprocedure('private.v39_adic_permite(uuid,text,uuid)') is not null then
    raise exception 'ADIC_1 já está aplicado';
  end if;
  select count(*) into v_n from app.access_profiles where church_id is null and code in ('secretary', 'treasury', 'health_professional') and is_active;
  if v_n <> 3 then raise exception 'ADIC_1: esperava os 3 perfis adicionais do sistema, achei %', v_n; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
              where ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional')
                and (pp.effect <> 'allow' or pp.requires_additional_authorization)) then
    raise exception 'ADIC_1: perfil adicional com bloqueio ou autorização extra; rever antes de aplicar';
  end if;

  create table private.adic1_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.adic1_backup from public, anon, authenticated;

  -- 1. a tabela de funções por nível passa a guardar também Tesouraria e Profissional de saúde
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary', 'treasury', 'health_professional'));

  -- 2. o que o adicional libera nesta igreja
  create function private.v39_adic_permite(p_church_id uuid, p_code text, p_permission_id uuid) returns boolean
  language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    select coalesce(
      (select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = p_code and d.permission_id = p_permission_id),
      exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
               where ap.church_id is null and ap.code = p_code and pp.permission_id = p_permission_id
                 and pp.effect = 'allow' and pp.requires_additional_authorization = false))
  $f$;
  revoke all on function private.v39_adic_permite(uuid, text, uuid) from public, anon, authenticated;

  -- 3, 4 e 6: troca exata de trechos (cada trecho tem que aparecer 1 vez; a definição antiga vai para a cópia)
  create temp table t_ad1 (fn text, pat text, novo text) on commit drop;
  insert into t_ad1 values
    ('app.has_permission(text,uuid,text,uuid)',
     $p$and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false$p$,
     $p$and ap.is_active = true and pp.permission_id = v_permission_id and pp.effect = 'allow' and pp.requires_additional_authorization = false
       and not (ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional'))   -- ADIC_1: adicionais por igreja
  ) or exists (
    select 1 from app.user_profile_assignments upa
      join app.access_profiles ap on ap.id = upa.profile_id
     where upa.church_user_access_id = v_access_id and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
       and ap.is_active = true and ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional')
       and private.v39_adic_permite(p_church_id, ap.code, v_permission_id)$p$),
    ('private.v39_pode(uuid,text)',
     $p$array_agg(ap.code) filter (where ap.code = 'secretary')$p$,
     $p$array_agg(ap.code) filter (where ap.church_id is null and ap.code in ('secretary', 'treasury', 'health_professional'))$p$),
    ('private.v39_pode(uuid,text)',
     $p$-- 4) módulo adicional (Secretaria)$p$,
     $p$-- 4) módulo adicional (Secretaria, Tesouraria, Profissional de saúde: ADIC_1)$p$),
    ('app.v39_set_profile_permissions(uuid,text,jsonb,text)',
     $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;$p$,
     $p$if p_profile_code = 'master' then perform app.raise_domain_error('PROFILE_LOCKED','O perfil Master nao pode ser alterado'); end if;
  if p_profile_code in ('secretary', 'treasury', 'health_professional') then   -- ADIC_1
    perform app.raise_domain_error('ADDON_MOVED', 'Este modulo adicional agora e ajustado em Modulos e niveis, por igreja');
  end if;$p$);
  for v_f in select distinct fn from t_ad1 order by 1 loop
    v_d := pg_get_functiondef(v_f::regprocedure);
    insert into private.adic1_backup (fname, def) values (v_f, v_d);
    for r in select * from t_ad1 where fn = v_f loop
      if (length(v_d) - length(replace(v_d, r.pat, ''))) / length(r.pat) <> 1 then
        raise exception 'ADIC_1: % mudou (trecho %)', v_f, left(r.pat, 80);
      end if;
      v_d := replace(v_d, r.pat, r.novo);
    end loop;
    execute v_d;
  end loop;

  -- 5. tela Módulos e níveis › Módulos adicionais
  create function app.v39_addon_functions_get(p_church_id uuid, p_code text) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_prof app.access_profiles%rowtype;
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      select * into v_prof from app.access_profiles where church_id is null and code = p_code and code in ('secretary', 'treasury', 'health_professional');
      if v_prof.id is null then perform app.raise_domain_error('ADDON_INVALID', 'Modulo adicional invalido'); end if;
      return jsonb_build_object(
        'podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'adicional', jsonb_build_object('code', v_prof.code, 'nome', v_prof.name, 'descricao', v_prof.description),
        'usuarios', (select count(distinct upa.church_user_access_id) from app.user_profile_assignments upa
                       join app.church_user_access cua on cua.id = upa.church_user_access_id
                      where upa.profile_id = v_prof.id and cua.church_id = p_church_id and cua.status = 'active'
                        and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())),
        'funcoes', coalesce((select jsonb_agg(x order by x->>'modulo', x->>'code') from (
            select jsonb_build_object(
                     'code', p.code, 'nome', coalesce(p.name, p.code), 'descricao', coalesce(p.description, ''),
                     'modulo', coalesce(p.module_code, 'outros'), 'sensibilidade', coalesce(p.sensitivity, ''),
                     'tela', f.module_code is not null,
                     'critica', coalesce(f.critical, false),
                     'padrao', z.padrao,
                     'liberada', coalesce(z.igreja, z.padrao),
                     'ajustado', z.igreja is not null) x
              from app.permissions p
              left join app.access_module_functions f on f.permission_id = p.id
              cross join lateral (select
                  (select d.allowed from app.level_permission_defaults d where d.church_id = p_church_id and d.level_code = v_prof.code and d.permission_id = p.id) igreja,
                  case when f.module_code is not null
                       then coalesce((select d.allowed from app.level_permission_defaults d where d.church_id is null and d.level_code = v_prof.code and d.permission_id = p.id), false)
                       else exists (select 1 from app.profile_permissions pp where pp.profile_id = v_prof.id and pp.permission_id = p.id
                                     and pp.effect = 'allow' and pp.requires_additional_authorization = false) end padrao) z
             where p.is_active) q), '[]'::jsonb));
    end $f$;
  revoke all on function app.v39_addon_functions_get(uuid, text) from public, anon;
  grant execute on function app.v39_addon_functions_get(uuid, text) to authenticated;

  create function app.v39_addon_function_set(p_church_id uuid, p_code text, p_permission_code text, p_allowed boolean, p_reason text) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_reason text := nullif(btrim(p_reason), ''); v_pid uuid; v_crit boolean;
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera os modulos adicionais');
      end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if p_code is null or p_code not in ('secretary', 'treasury', 'health_professional') then
        perform app.raise_domain_error('ADDON_INVALID', 'Modulo adicional invalido');
      end if;
      select p.id, coalesce(f.critical, false) into v_pid, v_crit
        from app.permissions p left join app.access_module_functions f on f.permission_id = p.id
       where p.code = p_permission_code and p.is_active;
      if v_pid is null then perform app.raise_domain_error('FUNCTION_INVALID', 'Funcao invalida'); end if;
      if v_crit then perform app.raise_domain_error('FUNCTION_LOCKED', 'Funcao critica: so o Pastor'); end if;
      insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason, updated_at, updated_by_user_account_id)
      values (p_church_id, p_code, v_pid, p_allowed, v_reason, now(), v_actor)
      on conflict (church_id, level_code, permission_id) where church_id is not null
      do update set allowed = excluded.allowed, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
      insert into app.level_permission_changes (church_id, level_code, permission_id, allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_code, v_pid, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'adicional', p_code, 'funcao', p_permission_code, 'ligado', p_allowed);
    end $f$;
  revoke all on function app.v39_addon_function_set(uuid, text, text, boolean, text) from public, anon;
  grant execute on function app.v39_addon_function_set(uuid, text, text, boolean, text) to authenticated;
end $a$;$q$;
    raise exception 'FALHOU R7: aplicou 2x';
  exception when others then
    if sqlerrm not like '%já está aplicado%' then raise exception 'FALHOU R7 aplicar 2x: %', sqlerrm; end if;
  end;
  begin
    execute $q$do $r$
declare r record; v_n int;
begin
  if to_regclass('private.adic1_backup') is null then raise exception 'ADIC_1 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_defaults where church_id is not null and level_code in ('secretary', 'treasury', 'health_professional'))
     or exists (select 1 from app.level_permission_changes where level_code in ('secretary', 'treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: o master já ajustou módulos adicionais nesta igreja (app.level_permission_changes). Reverter apagaria esse ajuste.';
  end if;
  if exists (select 1 from app.level_permission_defaults where level_code in ('treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: há linhas de Tesouraria ou Profissional de saúde em app.level_permission_defaults';
  end if;
  select count(*) into v_n from private.adic1_backup;
  if v_n <> 3 then raise exception 'ADIC_1_reverter: cópia incompleta (% de 3)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra do adicional, que has_permission usa)
  for r in select * from private.adic1_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_addon_function_set(uuid, text, text, boolean, text);
  drop function app.v39_addon_functions_get(uuid, text);
  drop function private.v39_adic_permite(uuid, text, uuid);

  -- 3. a tabela volta a aceitar só os níveis e a Secretaria
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary'));

  drop table private.adic1_backup;
end $r$;$q$;
    raise exception 'FALHOU R7: reverteu com ajuste';
  exception when others then
    if sqlerrm not like '%já ajustou%' then raise exception 'FALHOU R7 reverter com ajuste: %', sqlerrm; end if;
  end;
  delete from app.level_permission_changes where reason = 'teste ADIC_1';
  delete from app.level_permission_defaults where reason = 'teste ADIC_1';
  execute $q$do $r$
declare r record; v_n int;
begin
  if to_regclass('private.adic1_backup') is null then raise exception 'ADIC_1 não está aplicado'; end if;
  if exists (select 1 from app.level_permission_defaults where church_id is not null and level_code in ('secretary', 'treasury', 'health_professional'))
     or exists (select 1 from app.level_permission_changes where level_code in ('secretary', 'treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: o master já ajustou módulos adicionais nesta igreja (app.level_permission_changes). Reverter apagaria esse ajuste.';
  end if;
  if exists (select 1 from app.level_permission_defaults where level_code in ('treasury', 'health_professional')) then
    raise exception 'ADIC_1_reverter: há linhas de Tesouraria ou Profissional de saúde em app.level_permission_defaults';
  end if;
  select count(*) into v_n from private.adic1_backup;
  if v_n <> 3 then raise exception 'ADIC_1_reverter: cópia incompleta (% de 3)', v_n; end if;

  -- 1. as funções voltam como eram (antes de tirar a regra do adicional, que has_permission usa)
  for r in select * from private.adic1_backup order by fname loop
    execute r.def;
  end loop;

  -- 2. funções novas
  drop function app.v39_addon_function_set(uuid, text, text, boolean, text);
  drop function app.v39_addon_functions_get(uuid, text);
  drop function private.v39_adic_permite(uuid, text, uuid);

  -- 3. a tabela volta a aceitar só os níveis e a Secretaria
  alter table app.level_permission_defaults drop constraint level_permission_defaults_level_code_check;
  alter table app.level_permission_defaults add constraint level_permission_defaults_level_code_check
    check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor', 'secretary'));

  drop table private.adic1_backup;
end $r$;$q$;
  execute 'select md5(pg_get_functiondef(''app.has_permission(text,uuid,text,uuid)''::regprocedure) || ''|'' || pg_get_functiondef(''private.v39_pode(uuid,text)''::regprocedure) || ''|'' || pg_get_functiondef(''app.v39_set_profile_permissions(uuid,text,jsonb,text)''::regprocedure)
             || ''|'' || (select pg_get_constraintdef(oid) from pg_constraint where conname = ''level_permission_defaults_level_code_check'')
             || ''|'' || (select count(*) from app.level_permission_defaults) || ''|'' || (select count(*) from app.profile_permissions))' into v_md5_depois;
  if v_md5_depois <> v_md5_antes then raise exception 'FALHOU R7 reverter não volta idêntico'; end if;
  v_res := v_res || 'R7 aplicar 2x recusado, reverter recusa com ajuste e volta idêntico';

  raise exception 'TESTE ADIC_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
