-- =====================================================================
-- GC_PERM_1C · APLICAR (rode o GC_PERM_1C_teste_rollback.sql antes)
--   1) Textos simples nas 12 permissões do GC (só nome e descrição).
--   2) "Encerrar ou reativar o GC": v39_gc_pode passa a dizer sim para o supervisor do setor, como v39_set_growth_group_status já faz.
--   3) Sem delegação em cadeia: só liderança do GC, pastor e master liberam acessos dos participantes (v39_gc_member_access_get/set).
--   Desfazer: GC_PERM_1C_reverter.sql.
-- =====================================================================
begin;
do $a$
begin
    if to_regclass('private.gc_perm1c_backup') is not null then
      raise exception 'GC_PERM_1C ABORTADO: ja aplicado (private.gc_perm1c_backup existe)';
    end if;
    if to_regclass('app.gc_role_defaults') is null then
      raise exception 'GC_PERM_1C ABORTADO: aplique o GC_PERM_1 antes';
    end if;
    create table private.gc_perm1c_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.gc_perm1c_backup from public, anon, authenticated;
    insert into private.gc_perm1c_backup (fn, def) values
      ('private.v39_gc_pode', pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure)),
      ('app.v39_gc_member_access_get', pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure)),
      ('app.v39_gc_member_access_set', pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure));
    insert into private.gc_perm1c_backup (fn, def)
    select 'perm:' || code, jsonb_build_object('name', name, 'description', description)::text
      from app.permissions where module_code = 'gcs';

    /* 1) Textos simples, para o líder entender o que libera. Só nome e descrição: códigos e regras não mudam. */
    update app.permissions p set name = t.nome, description = t.descr
      from (values
        ('gcs.view',               'Ver o GC',                  'Ver os participantes, o endereço e a agenda do GC.'),
        ('gcs.meetings.view',      'Ver os encontros',          'Ver os encontros do GC e quem esteve presente.'),
        ('gcs.attendance.manage',  'Fazer a chamada',           'Marcar presença e falta no encontro aberto, no dia e horário do encontro.'),
        ('gcs.meetings.update',    'Editar o encontro',         'Mudar tema, recados, pregador e escala do encontro aberto, no dia e horário do encontro.'),
        ('gcs.assignments.manage', 'Montar a escala',           'Faz parte de "Editar o encontro": quem edita o encontro monta a escala.'),
        ('gcs.meetings.create',    'Abrir encontro',            'Criar e cancelar encontros e lançar encontro fora do dia e horário.'),
        ('gcs.manage_memberships', 'Mudar a situação das pessoas', 'Marcar o participante como ativo, inativo ou que saiu do GC, e mudar a situação dele na igreja. Não dá o poder de liberar acessos.'),
        ('gcs.financial.report',   'Dízimos e ofertas',         'Lançar e ver os valores de dízimos e ofertas dos encontros do GC.'),
        ('gcs.update',             'Alterar dados do GC',       'Mudar nome, endereço, dia e horário do GC.'),
        ('gcs.create',             'Criar GC',                  'Criar um GC novo. Só master, pastor e supervisor.'),
        ('gcs.status',             'Encerrar ou reativar o GC', 'Encerrar ou reativar o GC. Só master, pastor e o supervisor do setor do GC.'),
        ('gcs.delete',             'Excluir o GC',              'Excluir o GC. Só o master.')
      ) as t(code, nome, descr)
     where p.code = t.code and p.module_code = 'gcs';

    /* 2) Regra única: "Encerrar ou reativar o GC" segue o que o banco já faz em v39_set_growth_group_status
          (master, pastor e supervisor do setor). Antes v39_gc_pode dizia "não" para o supervisor. */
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

    /* 3) Sem delegação em cadeia: liberar acessos dos participantes é só da liderança do GC (líder, co-líder, supervisor),
          do pastor e do master. Participante que recebeu "Mudar a situação das pessoas" NÃO passa a liberar acessos. */
    create or replace function private.v39_gc_libera_acessos(p_growth_group_id uuid)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select exists (select 1 from app.growth_groups g where g.id = p_growth_group_id
                       and private.v39_gc_pode(g.id, 'gcs.manage_memberships')
                       and (private.has_active_profile_in_church(g.church_id, array['master', 'pastor'])
                            or private.v39_gc_papel(g.id) = 'lideranca'))
    $f$;
    revoke all on function private.v39_gc_libera_acessos(uuid) from public, anon, authenticated;

    create or replace function app.v39_gc_member_access_get(p_growth_group_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ch uuid;
      v_ordem constant text[] := array['gcs.view','gcs.meetings.view','gcs.attendance.manage','gcs.meetings.update','gcs.meetings.create','gcs.manage_memberships','gcs.financial.report','gcs.update'];
    begin
      select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
      if v_ch is null or not private.v39_gc_libera_acessos(p_growth_group_id) then   /* GC_PERM_1C */
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a lideranca do GC ve os acessos dos participantes');
      end if;
      return jsonb_build_object(
        'permissoes', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
                                       'delegavel', p.leader_can_delegate, 'padrao', private.v39_gc_padrao(v_ch, 'participante', p.id))
                                       order by array_position(v_ordem, p.code))
                                  from app.permissions p where p.module_code = 'gcs' and p.is_active and p.code = any (v_ordem)), '[]'::jsonb),
        'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'temAcesso', x.cua is not null, 'excecoes', x.exc) order by x.nome)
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
      if v_ch is null or not private.v39_gc_libera_acessos(p_growth_group_id) then   /* GC_PERM_1C */
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente a lideranca do GC libera acessos');
      end if;
      if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      select * into v_perm from app.permissions where code = p_permission_code and module_code = 'gcs' and is_active;
      if v_perm.id is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Permissao do GC invalida'); end if;
      if not v_perm.leader_can_delegate then
        perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'Esta permissao nao pode ser liberada pelo lider');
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
    revoke all on function app.v39_gc_member_access_get(uuid) from public, anon;
    revoke all on function app.v39_gc_member_access_set(uuid, uuid, text, text, text) from public, anon;
    grant execute on function app.v39_gc_member_access_get(uuid) to authenticated;
    grant execute on function app.v39_gc_member_access_set(uuid, uuid, text, text, text) to authenticated;
end
$a$;
commit;
