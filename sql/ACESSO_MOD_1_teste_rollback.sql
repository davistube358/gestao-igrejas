-- =====================================================================
-- ACESSO_MOD_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   M0 antes: Voluntário no GC vê o GC; líder libera acesso.
--   M1 depois: Voluntário não vê; Davi (Discípulo) e líder continuam vendo.
--   M2 master libera "Ver o GC" para o Voluntário: passa a ver e fazer a chamada; volta ao padrão: não vê.
--   M3 líder não libera nem vê os acessos; master sim.
--   M4 tela: leitura (master sim, Davi não); gravação só master; Pastor travado; módulo não pronto recusado; ligar GC no Voluntário abre o GC; histórico gravado.
--   M5 pré-preenchimento e grants; M6 reverter volta idêntico.
-- =====================================================================
begin;
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_davi text := '724283c0-dce4-486a-a65b-bc088ed3f076'; v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';
  v_vol text := '92f79bd6-20bd-401d-af06-826e62dcd843'; v_vol_p uuid := '8d67cc66-b770-415e-973e-2b3c29f1db94';
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_r text; v_res text := ''; v_d1 text; v_d2 text; v_d3 text; v_d4 text; v_n int;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  v_d1 := pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure);
  v_d2 := pg_get_functiondef('private.v39_gc_libera_acessos(uuid)'::regprocedure);
  v_d3 := pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure);
  v_d4 := pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure);

  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M0 (voluntario via o GC antes): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select (app.v39_gc_member_access_get(%L::uuid) is not null)::text', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M0 (lider via acessos antes): %', v_r; end if;
  v_res := v_res || 'M0 antes ok; ';

  begin
    if to_regclass('private.acesso_mod1_backup') is not null then
      raise exception 'ACESSO_MOD_1 ABORTADO: ja aplicado (private.acesso_mod1_backup existe)';
    end if;
    if to_regproc('private.v39_gc_libera_acessos') is null then
      raise exception 'ACESSO_MOD_1 ABORTADO: aplique o GC_PERM_1C antes';
    end if;
    create table private.acesso_mod1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.acesso_mod1_backup from public, anon, authenticated;
    insert into private.acesso_mod1_backup (fn, def) values
      ('private.v39_gc_pode', pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure)),
      ('private.v39_gc_libera_acessos', pg_get_functiondef('private.v39_gc_libera_acessos(uuid)'::regprocedure)),
      ('app.v39_gc_member_access_get', pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure)),
      ('app.v39_gc_member_access_set', pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure));

    /* 1) Catálogo de módulos (o que a tela mostra). kind: nivel = dado ao nível; vinculo = dado ao nível, mas vale só onde a
          pessoa tem o vínculo (GC, equipe, casa); adicional = dado só à pessoa (antigos perfis de função).
          ready = o banco já obedece a associação; os outros aparecem na tela como "entra na próxima etapa" e não aceitam mudança. */
    create table if not exists app.access_modules (
      code text primary key,
      name text not null,
      description text not null default '',
      kind text not null check (kind in ('nivel', 'vinculo', 'adicional')),
      sort_order int not null default 100,
      ready boolean not null default false,
      profile_code text,
      is_active boolean not null default true,
      created_at timestamptz not null default now());
    alter table app.access_modules enable row level security;
    revoke all on app.access_modules from public, anon, authenticated;
    insert into app.access_modules (code, name, description, kind, sort_order, ready, profile_code) values
      ('avisos',      'Avisos e mural',          'Ver os avisos e o mural da igreja.', 'nivel', 10, false, null),
      ('cultos',      'Cultos e eventos',        'Cadastrar visitante no culto. Criar culto, recados e valores: Pastor e Secretaria.', 'nivel', 20, false, null),
      ('pessoas',     'Pessoas',                 'Ver a lista e fazer o cadastro básico de pessoas.', 'nivel', 30, false, null),
      ('gcs',         'GC',                      'O GC da pessoa: participante ou liderança, conforme o vínculo. As funções ficam no padrão do GC.', 'vinculo', 40, true, null),
      ('life_home',   'Lar de Vida',             'Visitas da casa onde a pessoa é responsável. Líder libera a casa das pessoas do GC; supervisor direciona no setor.', 'vinculo', 50, false, null),
      ('ministries',  'Ministérios',             'A equipe do ministério em que a pessoa serve: escala, eventos e equipe.', 'vinculo', 60, false, null),
      ('kids',        'Kids',                    'A equipe do Kids: check-in, check-out, crianças, salas e escala.', 'vinculo', 70, false, null),
      ('institute',   'Instituto',               'Agendas, cursos e atendimentos do Instituto.', 'vinculo', 80, false, null),
      ('training',    'Treinamentos e reuniões', 'Criar treinamentos e reuniões e fazer a chamada.', 'nivel', 90, false, null),
      ('pastoral',    'Agenda pastoral',         'Agendar atendimentos pastorais.', 'nivel', 100, false, null),
      ('financial',   'Financeiro',              'Lançamentos, despesas e relatórios financeiros.', 'nivel', 110, false, null),
      ('access',      'Usuários e acessos',      'Liberar cadastros e ver os usuários.', 'nivel', 120, false, null),
      ('config',      'Configurações da igreja', 'Dados, logo e regras da igreja.', 'nivel', 130, false, null),
      ('reception',   'Recepção',                'Módulo adicional, dado só à pessoa: recepção de cultos e visitantes.', 'adicional', 200, false, 'reception'),
      ('secretary',   'Secretaria',              'Módulo adicional, dado só à pessoa: cultos, cadastro de pessoas, Instituto e agenda pastoral.', 'adicional', 210, false, 'secretary'),
      ('treasury',    'Tesouraria',              'Módulo adicional, dado só à pessoa: operar o financeiro.', 'adicional', 220, false, 'treasury'),
      ('health_professional', 'Profissional de saúde', 'Módulo adicional, dado só à pessoa: prontuário e Farmácia (dados de saúde).', 'adicional', 230, false, 'health_professional')
    on conflict (code) do nothing;

    /* 2) Associação módulo × nível. church_id nulo = padrão do sistema; linha da igreja = ajuste do master. */
    create table if not exists app.level_modules (
      id uuid primary key default gen_random_uuid(),
      church_id uuid references app.churches(id),
      level_code text not null check (level_code in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor')),
      module_code text not null references app.access_modules(code),
      enabled boolean not null,
      updated_at timestamptz not null default now(),
      updated_by_user_account_id uuid);
    create unique index if not exists level_modules_padrao_uk on app.level_modules (level_code, module_code) where church_id is null;
    create unique index if not exists level_modules_igreja_uk on app.level_modules (church_id, level_code, module_code) where church_id is not null;
    alter table app.level_modules enable row level security;
    revoke all on app.level_modules from public, anon, authenticated;

    create table if not exists app.level_module_changes (
      id uuid primary key default gen_random_uuid(),
      church_id uuid not null references app.churches(id),
      level_code text not null, module_code text not null, enabled boolean not null,
      reason text not null, changed_by_user_account_id uuid not null, changed_at timestamptz not null default now());
    alter table app.level_module_changes enable row level security;
    revoke all on app.level_module_changes from public, anon, authenticated;

    -- pré-preenchimento: o que o app faz hoje (desenho, seção 3) + decisões 5 e 8
    insert into app.level_modules (church_id, level_code, module_code, enabled)
    select null, n.lv, m.code,
           case
             when n.lv = 'pastor' then true
             when m.code in ('avisos', 'cultos', 'pessoas', 'life_home', 'ministries', 'kids') then true
             when m.code = 'gcs' then n.lv <> 'volunteer_level'     -- decisão 8: Voluntário em GC não vê o GC
             else false
           end
      from (values ('volunteer_level'), ('disciple'), ('leader'), ('supervisor'), ('pastor')) n(lv)
      cross join app.access_modules m where m.kind <> 'adicional'
    on conflict do nothing;

    /* 3) O nível da pessoa tem o módulo? (nível = perfil do grupo jornada; sem nível = Voluntário) */
    create or replace function private.v39_modulo_do_nivel(p_church_id uuid, p_cua uuid, p_module text)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
      with niv as (
        select coalesce((select array_agg(ap.code) from app.user_profile_assignments upa
                           join app.access_profiles ap on ap.id = upa.profile_id and ap.role_group = 'jornada'
                          where upa.church_user_access_id = p_cua and (upa.valid_from is null or upa.valid_from <= now())
                            and (upa.valid_until is null or upa.valid_until > now())), array['volunteer_level']) lv)
      select exists (
        select 1 from niv, unnest(niv.lv) l(code)
         where coalesce((select x.enabled from app.level_modules x where x.church_id = p_church_id and x.level_code = l.code and x.module_code = p_module),
                        (select x.enabled from app.level_modules x where x.church_id is null and x.level_code = l.code and x.module_code = p_module),
                        false))
    $f$;
    revoke all on function private.v39_modulo_do_nivel(uuid, uuid, text) from public, anon, authenticated;

    /* 4) GC: participante só tem o GC se o nível tiver o módulo GC, ou se o master liberou "Ver o GC" para ele naquele GC. */
    create or replace function private.v39_gc_pode(p_growth_group_id uuid, p_permission_code text)
    returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
    declare v_ch uuid; v_pid uuid; v_deleg boolean; v_cua uuid; v_papel text;
    begin
      if p_growth_group_id is null or p_permission_code is null or app.current_user_account_id() is null then return false; end if;
      select g.church_id into v_ch from app.growth_groups g where g.id = p_growth_group_id;
      if v_ch is null or not private.has_active_church_access(v_ch) then return false; end if;
      select p.id, p.leader_can_delegate into v_pid, v_deleg from app.permissions p
       where p.code = p_permission_code and p.module_code = 'gcs' and p.is_active;
      if v_pid is null then return false; end if;
      -- master: tudo; pastor: tudo menos excluir
      if private.has_active_profile_in_church(v_ch, array['master']) then return true; end if;
      if p_permission_code = 'gcs.delete' then return false; end if;
      if private.has_active_profile_in_church(v_ch, array['pastor']) then return true; end if;
      -- GC_PERM_1C: encerrar/reativar = supervisor do setor (igual a app.v39_set_growth_group_status)
      if p_permission_code = 'gcs.status' then return private.v39_gc_supervisor_can(p_growth_group_id); end if;
      -- críticas: nunca por vínculo nem por delegação
      if p_permission_code = 'gcs.create' then return false; end if;
      v_cua := app.current_church_user_access_id(v_ch);
      if v_cua is null then return false; end if;
      -- bloqueio: "Bloqueado" do Master na ficha (igreja) ou bloqueio neste GC
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = v_ch))
                         or (o.scope_type = 'gc' and o.scope_id = p_growth_group_id))) then
        return false;
      end if;
      v_papel := private.v39_gc_papel(p_growth_group_id);
      if v_papel is null then return false; end if;
      -- ACESSO_MOD_1 (decisão 8): participante cujo nível não tem o módulo GC (Voluntário) só entra com "Ver o GC" liberado pelo master neste GC
      if v_papel = 'participante' and not private.v39_modulo_do_nivel(v_ch, v_cua, 'gcs') and not exists (
           select 1 from app.user_permission_overrides o join app.permissions pv on pv.id = o.permission_id and pv.code = 'gcs.view'
            where o.church_user_access_id = v_cua and o.effect = 'allow' and o.revoked_at is null
              and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
              and o.scope_type = 'gc' and o.scope_id = p_growth_group_id) then
        return false;
      end if;
      -- liberação para este participante, neste GC (só permissão delegável)
      if v_papel = 'participante' and v_deleg and exists (
           select 1 from app.user_permission_overrides o
            where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
              and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
              and o.scope_type = 'gc' and o.scope_id = p_growth_group_id) then
        return true;
      end if;
      return private.v39_gc_padrao(v_ch, v_papel, v_pid);
    end $f$;

    /* 5) Só o master libera acessos no GC por enquanto (a liderança volta na segunda onda). */
    create or replace function private.v39_gc_libera_acessos(p_growth_group_id uuid)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select exists (select 1 from app.growth_groups g where g.id = p_growth_group_id
                       and private.has_active_profile_in_church(g.church_id, array['master']))   /* ACESSO_MOD_1: só master */
    $f$;
    revoke all on function private.v39_gc_libera_acessos(uuid) from public, anon, authenticated;

    create or replace function app.v39_gc_member_access_get(p_growth_group_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ch uuid;
      v_ordem constant text[] := array['gcs.view','gcs.meetings.view','gcs.attendance.manage','gcs.meetings.update','gcs.meetings.create','gcs.manage_memberships','gcs.financial.report','gcs.update'];
    begin
      select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
      if v_ch is null or not private.v39_gc_libera_acessos(p_growth_group_id) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve os acessos dos participantes');
      end if;
      return jsonb_build_object(
        'permissoes', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
                                       'delegavel', p.leader_can_delegate, 'padrao', private.v39_gc_padrao(v_ch, 'participante', p.id))
                                       order by array_position(v_ordem, p.code))
                                  from app.permissions p where p.module_code = 'gcs' and p.is_active and p.code = any (v_ordem)), '[]'::jsonb),
        'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'temAcesso', x.cua is not null, 'excecoes', x.exc,
                                                                 'gcPeloNivel', x.cua is not null and private.v39_modulo_do_nivel(v_ch, x.cua, 'gcs')) order by x.nome)   /* ACESSO_MOD_1 */
          from (select distinct on (gm.person_id) gm.person_id pid, coalesce(pe.preferred_name, pe.full_name) nome, cua.id cua,
                       coalesce((select jsonb_object_agg(p2.code, o.effect) from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                                  where o.church_user_access_id = cua.id and o.scope_type = 'gc' and o.scope_id = p_growth_group_id
                                    and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())), '{}'::jsonb) exc
                  from app.growth_group_memberships gm
                  join app.people pe on pe.id = gm.person_id
                  left join app.user_accounts ua on ua.person_id = gm.person_id and ua.status = 'active'
                  left join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
                                                       and (cua.ended_at is null or cua.ended_at > now())
                 where gm.growth_group_id = p_growth_group_id and gm.role_type in ('participant', 'host') and gm.ended_at is null and gm.status = 'active'
                   and not exists (select 1 from app.growth_group_memberships l where l.growth_group_id = p_growth_group_id and l.person_id = gm.person_id
                                      and l.role_type in ('leader', 'co_leader', 'supervisor') and l.ended_at is null and l.status = 'active')
                 order by gm.person_id, cua.id nulls last) x), '[]'::jsonb));
    end $f$;

    create or replace function app.v39_gc_member_access_set(p_growth_group_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text)
    returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_ch uuid; v_perm app.permissions%rowtype; v_cua uuid; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
      select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
      if v_ch is null or not private.v39_gc_libera_acessos(p_growth_group_id) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master libera acessos');
      end if;
      if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      select * into v_perm from app.permissions where code = p_permission_code and module_code = 'gcs' and is_active;
      if v_perm.id is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Permissao do GC invalida'); end if;
      -- ACESSO_MOD_1: "Ver o GC" também se libera por pessoa (abre o GC para o Voluntário, decisão 8)
      if not v_perm.leader_can_delegate and v_perm.code <> 'gcs.view' then
        perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'Esta permissao nao pode ser liberada por pessoa');
      end if;
      if not exists (select 1 from app.growth_group_memberships where growth_group_id = p_growth_group_id and person_id = p_person_id
                       and role_type in ('participant', 'host') and ended_at is null and status = 'active') then
        perform app.raise_domain_error('PERSON_NOT_IN_GC', 'A pessoa nao participa deste GC');
      end if;
      if exists (select 1 from app.growth_group_memberships where growth_group_id = p_growth_group_id and person_id = p_person_id
                   and role_type in ('leader', 'co_leader', 'supervisor') and ended_at is null and status = 'active') then
        perform app.raise_domain_error('PERSON_IS_LEADER', 'A lideranca do GC segue o padrao da lideranca');
      end if;
      if exists (select 1 from app.user_accounts where id = v_actor and person_id = p_person_id) then
        perform app.raise_domain_error('SELF_CHANGE_DENIED', 'Nao e possivel alterar o proprio acesso');
      end if;
      select cua.id into v_cua from app.user_accounts ua
        join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       where ua.person_id = p_person_id and ua.status = 'active' order by cua.created_at desc limit 1;
      if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'A pessoa ainda nao tem acesso ao app'); end if;
      update app.user_permission_overrides o
         set revoked_at = now(), revoked_by_user_account_id = v_actor, revocation_reason = v_reason
       where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.scope_type = 'gc' and o.scope_id = p_growth_group_id and o.revoked_at is null;
      if p_mode <> 'padrao' then
        insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, granted_by_user_account_id)
        values (v_cua, v_perm.id, case p_mode when 'liberar' then 'allow' else 'deny' end, 'gc', p_growth_group_id, v_reason, now(), v_actor);
      end if;
      return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
    end $f$;

    /* 6) RPCs da tela (Configuração › Perfis e acessos). Ler: master e pastor. Gravar: só master, com motivo e histórico. */
    create or replace function app.v39_access_modules_get(p_church_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return jsonb_build_object(
        'podeAlterar', private.has_active_profile_in_church(p_church_id, array['master']),
        'niveis', (select jsonb_agg(jsonb_build_object('code', ap.code, 'nome', ap.name) order by array_position(array['volunteer_level','disciple','leader','supervisor','pastor'], ap.code))
                     from app.access_profiles ap where ap.code in ('volunteer_level','disciple','leader','supervisor','pastor')),
        'modulos', coalesce((select jsonb_agg(jsonb_build_object('code', m.code, 'nome', m.name, 'descricao', m.description, 'tipo', m.kind, 'pronto', m.ready,
              'niveis', case when m.kind = 'adicional' then null else (select jsonb_object_agg(l.code,
                  coalesce((select x.enabled from app.level_modules x where x.church_id = p_church_id and x.level_code = l.code and x.module_code = m.code),
                           (select x.enabled from app.level_modules x where x.church_id is null and x.level_code = l.code and x.module_code = m.code), false))
                  from unnest(array['volunteer_level','disciple','leader','supervisor','pastor']) l(code)) end,
              'ajustado', exists (select 1 from app.level_modules x where x.church_id = p_church_id and x.module_code = m.code),
              'usuarios', case when m.kind = 'adicional' then (select count(distinct cua.id) from app.user_profile_assignments upa
                    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = m.profile_code
                    join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.church_id = p_church_id and cua.status = 'active'
                   where (upa.valid_until is null or upa.valid_until > now())) end)
            order by m.sort_order) from app.access_modules m where m.is_active), '[]'::jsonb));
    end $f$;

    create or replace function app.v39_level_module_set(p_church_id uuid, p_level_code text, p_module_code text, p_enabled boolean, p_reason text)
    returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_m app.access_modules%rowtype; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera os modulos dos niveis');
      end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      if p_enabled is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if p_level_code is null or p_level_code not in ('volunteer_level', 'disciple', 'leader', 'supervisor', 'pastor') then
        perform app.raise_domain_error('LEVEL_INVALID', 'Nivel invalido');
      end if;
      if p_level_code = 'pastor' then perform app.raise_domain_error('LEVEL_LOCKED', 'O Pastor tem todos os modulos'); end if;
      select * into v_m from app.access_modules where code = p_module_code and is_active;
      if v_m.code is null or v_m.kind = 'adicional' then perform app.raise_domain_error('MODULE_INVALID', 'Modulo invalido para nivel'); end if;
      if not v_m.ready then perform app.raise_domain_error('MODULE_NOT_READY', 'Este modulo entra numa proxima etapa'); end if;
      insert into app.level_modules (church_id, level_code, module_code, enabled, updated_at, updated_by_user_account_id)
      values (p_church_id, p_level_code, p_module_code, p_enabled, now(), v_actor)
      on conflict (church_id, level_code, module_code) where church_id is not null
      do update set enabled = excluded.enabled, updated_at = now(), updated_by_user_account_id = v_actor;
      insert into app.level_module_changes (church_id, level_code, module_code, enabled, reason, changed_by_user_account_id)
      values (p_church_id, p_level_code, p_module_code, p_enabled, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'nivel', p_level_code, 'modulo', p_module_code, 'ligado', p_enabled);
    end $f$;

    revoke all on function app.v39_gc_member_access_get(uuid) from public, anon;
    revoke all on function app.v39_gc_member_access_set(uuid, uuid, text, text, text) from public, anon;
    revoke all on function app.v39_access_modules_get(uuid) from public, anon;
    revoke all on function app.v39_level_module_set(uuid, text, text, boolean, text) from public, anon;
    grant execute on function app.v39_gc_member_access_get(uuid) to authenticated;
    grant execute on function app.v39_gc_member_access_set(uuid, uuid, text, text, text) to authenticated;
    grant execute on function app.v39_access_modules_get(uuid) to authenticated;
    grant execute on function app.v39_level_module_set(uuid, text, text, boolean, text) to authenticated;
  end;

  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU M1 (voluntario nao ve): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.attendance.manage'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU M1 (voluntario sem chamada): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M1 (Davi ve): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.meetings.create'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M1 (lider abre encontro): %', v_r; end if;
  v_res := v_res || 'M1 voluntario sem GC, discipulo e lider iguais; ';

  v_r := pg_temp.g_como(v_master, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_vol_p, 'gcs.view', 'liberar', 'pedido do lider'));
  if v_r like 'X:%' then raise exception 'FALHOU M2 (master libera ver o GC): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.attendance.manage'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M2 (liberado faz a chamada): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select (app.v39_gc_member_access_get(%L::uuid)->''pessoas'') @> %L::jsonb', v_gc, json_build_array(json_build_object('pessoaId', v_vol_p, 'gcPeloNivel', false))::text));
  if v_r <> 'true' then raise exception 'FALHOU M2 (gcPeloNivel=false para o voluntario): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_vol_p, 'gcs.view', 'padrao', 'teste'));
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU M2 (volta ao padrao): %', v_r; end if;
  v_res := v_res || 'M2 master libera e volta; ';

  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_vol_p, 'gcs.view', 'liberar', 'teste'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU M3 (lider libera): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_member_access_get(%L::uuid)::text', v_gc));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU M3 (lider ve acessos): %', v_r; end if;
  v_res := v_res || 'M3 so master libera; ';

  v_r := pg_temp.g_como(v_master, format('select jsonb_array_length(app.v39_access_modules_get(%L::uuid)->''modulos'')::text', v_ch));
  if v_r <> '17' then raise exception 'FALHOU M4 (master le 17 modulos): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_access_modules_get(%L::uuid)::text', v_ch));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU M4 (Davi le): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'gcs', 'teste'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU M4 (lider grava): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'pastor', 'gcs', 'teste'));
  if v_r not like 'X:%LEVEL_LOCKED%' then raise exception 'FALHOU M4 (pastor travado): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'financial', 'teste'));
  if v_r not like 'X:%MODULE_NOT_READY%' then raise exception 'FALHOU M4 (modulo nao pronto): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'reception', 'teste'));
  if v_r not like 'X:%MODULE_INVALID%' then raise exception 'FALHOU M4 (adicional no nivel): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'gcs', 'x'));
  if v_r not like 'X:%REASON_REQUIRED%' then raise exception 'FALHOU M4 (motivo): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'volunteer_level', 'gcs', 'teste liga'));
  if v_r like 'X:%' then raise exception 'FALHOU M4 (master liga GC no voluntario): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M4 (GC ligado no nivel abre o GC): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_level_module_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'volunteer_level', 'gcs', 'teste desliga'));
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU M4 (desligado fecha): %', v_r; end if;
  select count(*) into v_n from app.level_module_changes where church_id = v_ch and module_code = 'gcs' and level_code = 'volunteer_level';
  if v_n < 2 then raise exception 'FALHOU M4 (historico): %', v_n; end if;
  v_res := v_res || 'M4 tela le e grava com as travas; ';

  select count(*) into v_n from app.level_modules where church_id is null;
  if v_n <> 65 then raise exception 'FALHOU M5 (pre-preenchimento 13 modulos x 5 niveis): %', v_n; end if;
  if (select count(*) from app.level_modules where church_id is null and level_code = 'pastor' and not enabled) > 0
     or (select enabled from app.level_modules where church_id is null and level_code = 'volunteer_level' and module_code = 'life_home') is not true
     or (select enabled from app.level_modules where church_id is null and level_code = 'disciple' and module_code = 'gcs') is not true
     or (select enabled from app.level_modules where church_id is null and level_code = 'leader' and module_code = 'financial') is not false then
    raise exception 'FALHOU M5 (valores do pre-preenchimento)';
  end if;
  if has_table_privilege('authenticated', 'app.level_modules', 'select') or has_table_privilege('anon', 'app.access_modules', 'select')
     or has_function_privilege('authenticated', 'private.v39_modulo_do_nivel(uuid, uuid, text)', 'execute')
     or has_function_privilege('anon', 'app.v39_level_module_set(uuid, text, text, boolean, text)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_access_modules_get(uuid)', 'execute') then
    raise exception 'FALHOU M5 (grants)';
  end if;
  v_res := v_res || 'M5 pre-preenchimento e grants; ';

  begin
    if to_regclass('private.acesso_mod1_backup') is null then
      raise exception 'ACESSO_MOD_1 REVERTER ABORTADO: ACESSO_MOD_1 nao esta aplicado';
    end if;
    execute (select def from private.acesso_mod1_backup where fn = 'private.v39_gc_pode');
    execute (select def from private.acesso_mod1_backup where fn = 'private.v39_gc_libera_acessos');
    execute (select def from private.acesso_mod1_backup where fn = 'app.v39_gc_member_access_get');
    execute (select def from private.acesso_mod1_backup where fn = 'app.v39_gc_member_access_set');
    -- as tabelas e o histórico ficam (nada é apagado); as RPCs novas deixam de ser chamáveis
    revoke all on function app.v39_access_modules_get(uuid) from public, anon, authenticated;
    revoke all on function app.v39_level_module_set(uuid, text, text, boolean, text) from public, anon, authenticated;
    alter table private.acesso_mod1_backup rename to acesso_mod1_backup_revertido;
  end;
  if pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure) <> v_d1
     or pg_get_functiondef('private.v39_gc_libera_acessos(uuid)'::regprocedure) <> v_d2
     or pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure) <> v_d3
     or pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure) <> v_d4 then
    raise exception 'FALHOU M6 (funcoes nao voltaram identicas)';
  end if;
  v_r := pg_temp.g_como(v_vol, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.view'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU M6 (voluntario volta a ver): %', v_r; end if;
  v_res := v_res || 'M6 reverter volta identico';

  raise exception 'TESTE ACESSO_MOD_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
