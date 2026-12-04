-- PERFIS_FIM_B_aplicar (04/12/2026): fim dos perfis de função soltos e da tela "Níveis e perfis" (parte do banco).
-- Decisões do Diogo (03 e 04/12):
--   - Músico, Professor (o do Kids), Mídia e Intercessão: inativar com motivo e encerrar as atribuições (com motivo). O acesso vem da equipe.
--   - Líder de GC: só pelo vínculo com o GC (automático). As 5 atribuições à mão são encerradas com motivo
--     (2 contas suspensas, 2 que já lideram/supervisionam GC, 1 líder sem GC, que passa a ver o GC como discípulo até ser ligado a um GC).
--   - Perfis padrão do ministério: saem todos. A liberação e o cadastro dão só o nível e os ministérios (equipe); adicional o master dá na ficha.
--   - "+ Novo perfil" sai; a tela antiga deixa de alterar permissões de perfil (níveis e adicionais se ajustam em Módulos e níveis).
-- Como fica:
--   1. user_profile_assignments desses perfis: valid_until = agora, com registro em access_history (profile_removed, motivo) e auditoria.
--   2. access_profiles Músico, Professor, Mídia, Intercessão: is_active = false.
--   3. ministry_default_profiles: is_active = false (a liberação para de somar perfis; private.v39_ministry_profiles_for já devolve vazio).
--   4. Funções:
--      - app.v39_access_approve_v2 e private.v39_signup_profiles_apply ignoram os perfis enviados (p_perfis);
--      - app.v39_ministry_default_profiles_set, app.v39_profile_custom_save e app.v39_set_profile_permissions recusam com aviso claro;
--      - app.v39_user_profile_set não dá mais o Líder de GC à mão (tirar continua possível);
--      - app.v39_user_module_access (ficha de outro usuário, master) calcula "do perfil" pela regra única (v39_pode_conta), como o menu.
-- Nada é apagado. Reverter: sql/PERFIS_FIM_B_reverter.sql (cópias em private.perfis_fim_b_backup).

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select not exists (select 1 from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
                    where ap.code in ('musician', 'teacher', 'media', 'intercession', 'gc_area') and (upa.valid_until is null or upa.valid_until > now())) as atribuicoes_encerradas,
       not exists (select 1 from app.access_profiles where code in ('musician', 'teacher', 'media', 'intercession') and is_active) as perfis_inativos,
       not exists (select 1 from app.ministry_default_profiles where is_active) as perfis_padrao_fora,
       pg_get_functiondef('app.v39_set_profile_permissions(uuid,text,jsonb,text)'::regprocedure) like '%PROFILES_SCREEN_RETIRED%' as tela_antiga_travada,
       pg_get_functiondef('app.v39_user_module_access(uuid,uuid)'::regprocedure) like '%v39_pode_conta%' as ficha_pela_regra;
