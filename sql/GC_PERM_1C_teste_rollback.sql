-- =====================================================================
-- GC_PERM_1C · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   C0 antes: participante que recebeu "Mudar a situação das pessoas" consegue liberar acessos (o defeito).
--   C1 depois: esse participante é recusado; C2 líder e master liberam; o participante continua mudando a situação.
--   C3 "Encerrar ou reativar": supervisor do setor e master sim; líder e participante não.
--   C4 textos; C5 grants; C6 reverter volta idêntico.
-- =====================================================================
begin;
do $t$
declare
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_davi text := '724283c0-dce4-486a-a65b-bc088ed3f076'; v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';
  v_sup text := 'a45e2103-5189-4fb4-a74f-4c277cd13cb5'; v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_disc_p uuid; v_davi_p uuid; v_r text; v_res text := '';
  v_d1 text; v_d2 text; v_d3 text; v_txt text;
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
  select person_id into v_davi_p from app.user_accounts where auth_user_id = v_davi::uuid;
  select ua.person_id into v_disc_p from app.user_accounts ua where ua.username = 'teste.discipulo';
  v_d1 := pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure);
  v_d2 := pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure);
  v_d3 := pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure);
  select string_agg(code || '=' || name || '|' || description, ';' order by code) into v_txt from app.permissions where module_code = 'gcs';

  -- C0: o líder dá "Mudar a situação das pessoas" ao Davi; hoje o Davi passa a liberar acessos
  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_davi_p, 'gcs.manage_memberships', 'liberar', 'teste 1C'));
  if v_r like 'X:%' then raise exception 'FALHOU C0 (lider libera para o Davi): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_gc_member_access_get(%L::uuid)::text', v_gc));
  if v_r like 'X:%' then raise exception 'FALHOU C0 (o defeito deveria existir antes): %', v_r; end if;
  v_res := v_res || 'C0 defeito confirmado antes; ';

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
  end;

  v_r := pg_temp.g_como(v_davi, format('select app.v39_gc_member_access_get(%L::uuid)::text', v_gc));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU C1 (Davi ve acessos): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_disc_p, 'gcs.financial.report', 'liberar', 'teste 1C'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU C1 (Davi libera para outro): %', v_r; end if;
  v_res := v_res || 'C1 participante nao libera acessos; ';

  v_r := pg_temp.g_como(v_lider, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_disc_p, 'gcs.financial.report', 'liberar', 'teste 1C'));
  if v_r like 'X:%' then raise exception 'FALHOU C2 (lider): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_disc_p, 'gcs.financial.report', 'padrao', 'teste 1C'));
  if v_r like 'X:%' then raise exception 'FALHOU C2 (master): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select (app.v39_gc_member_access_get(%L::uuid) is not null)::text', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU C2 (lider ve acessos): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.manage_memberships'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU C2 (Davi continua mudando a situacao): %', v_r; end if;
  v_res := v_res || 'C2 lider e master liberam, delegacao continua valendo; ';

  v_r := pg_temp.g_como(v_sup, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.status'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU C3 (supervisor do setor): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.status'')', v_gc));
  if v_r <> 'true' then raise exception 'FALHOU C3 (master): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.status'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU C3 (lider nao): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.status'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU C3 (participante nao): %', v_r; end if;
  v_r := pg_temp.g_como(v_lider, format('select (app.v39_gc_my_access(%L::uuid)->''permissoes''->>''gcs.create'')', v_gc));
  if v_r <> 'false' then raise exception 'FALHOU C3 (criar GC pelo vinculo): %', v_r; end if;
  v_res := v_res || 'C3 encerrar/reativar = supervisor do setor; ';

  if (select description from app.permissions where code = 'gcs.status') not like '%supervisor do setor%'
     or (select count(*) from app.permissions where module_code = 'gcs' and description like '%  %') > 0 then
    raise exception 'FALHOU C4 (textos)';
  end if;
  v_res := v_res || 'C4 textos; ';

  if has_function_privilege('anon', 'app.v39_gc_member_access_set(uuid, uuid, text, text, text)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_gc_libera_acessos(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_gc_member_access_get(uuid)', 'execute') then
    raise exception 'FALHOU C5 (grants)';
  end if;
  v_res := v_res || 'C5 grants; ';

  begin
    if to_regclass('private.gc_perm1c_backup') is null then
      raise exception 'GC_PERM_1C REVERTER ABORTADO: GC_PERM_1C nao esta aplicado';
    end if;
    execute (select def from private.gc_perm1c_backup where fn = 'private.v39_gc_pode');
    execute (select def from private.gc_perm1c_backup where fn = 'app.v39_gc_member_access_get');
    execute (select def from private.gc_perm1c_backup where fn = 'app.v39_gc_member_access_set');
    update app.permissions p set name = (b.def::jsonb)->>'name', description = (b.def::jsonb)->>'description'
      from private.gc_perm1c_backup b where b.fn = 'perm:' || p.code;
    revoke all on function private.v39_gc_libera_acessos(uuid) from public, anon, authenticated;   -- fica sem uso (nada é apagado)
    alter table private.gc_perm1c_backup rename to gc_perm1c_backup_revertido;
  end;
  if pg_get_functiondef('private.v39_gc_pode(uuid, text)'::regprocedure) <> v_d1
     or pg_get_functiondef('app.v39_gc_member_access_get(uuid)'::regprocedure) <> v_d2
     or pg_get_functiondef('app.v39_gc_member_access_set(uuid, uuid, text, text, text)'::regprocedure) <> v_d3 then
    raise exception 'FALHOU C6 (funcoes nao voltaram identicas)';
  end if;
  if (select string_agg(code || '=' || name || '|' || description, ';' order by code) from app.permissions where module_code = 'gcs') <> v_txt then
    raise exception 'FALHOU C6 (textos nao voltaram)';
  end if;
  v_res := v_res || 'C6 reverter volta identico';

  raise exception 'TESTE GC_PERM_1C CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
