-- ADIC_1_aplicar (03/12/2026): módulos adicionais (Secretaria, Tesouraria, Profissional de saúde) ajustados POR IGREJA
-- em Módulos e níveis › Módulos adicionais. Faz parte da "frente única" (depois da ACESSO_MOD_2).
--
-- Hoje: o que cada adicional libera é a lista do perfil do sistema (app.profile_permissions), igual para todas as igrejas;
-- a tela antiga (Níveis e perfis) muda essa lista para todas as igrejas de uma vez.
-- Depois:
--   1. app.level_permission_defaults passa a aceitar treasury e health_professional (já aceitava secretary).
--      Linha da igreja = ajuste daquela igreja. Sem linha, vale o padrão: a lista do perfil do sistema (como hoje);
--      nas 11 funções de Módulos e níveis, o padrão do sistema da ACESSO_MOD_2 (como hoje).
--   2. private.v39_adic_permite(igreja, adicional, permissão): a regra acima.
--   3. app.has_permission: os 3 adicionais passam por v39_adic_permite (sem ajuste da igreja dá o mesmo de hoje).
--   4. private.v39_pode: o passo "módulo adicional" vale para os 3 (antes só Secretaria).
--   5. app.v39_addon_functions_get / app.v39_addon_function_set: a tela nova (master altera, pastor vê; motivo e histórico).
--   6. app.v39_set_profile_permissions (tela antiga): recusa os 3 adicionais (ADDON_MOVED), para não haver duas frentes.
-- Nada muda para ninguém no dia 1 (provado no teste com rollback).

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from private.adic1_backup) = 3 as backup_3,
       pg_get_functiondef('app.has_permission(text,uuid,text,uuid)'::regprocedure) like '%v39_adic_permite%' as regra_central_por_igreja,
       pg_get_functiondef('private.v39_pode(uuid,text)'::regprocedure) like '%''treasury'', ''health_professional''%' as regra_unica_3_adicionais,
       pg_get_functiondef('app.v39_set_profile_permissions(uuid,text,jsonb,text)'::regprocedure) like '%ADDON_MOVED%' as tela_antiga_recusa,
       to_regprocedure('app.v39_addon_function_set(uuid,text,text,boolean,text)') is not null as tela_nova,
       not has_function_privilege('anon', 'app.v39_addon_functions_get(uuid,text)', 'execute') as anon_sem_tela,
       not has_function_privilege('authenticated', 'private.v39_adic_permite(uuid,text,uuid)', 'execute') as regra_privada,
       (select count(*) from app.level_permission_defaults where church_id is not null and level_code in ('secretary', 'treasury', 'health_professional')) = 0 as sem_ajuste_dia_1;
