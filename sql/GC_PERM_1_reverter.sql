-- =====================================================================
-- GC_PERM_1 + PERFIS_BASE_1 · REVERTER (só se precisar desfazer o GC_PERM_1 já aplicado)
--   Volta as 17 funções ao original (private.gc_perm1_backup), remove políticas, gatilho e funções novas,
--   encerra o Voluntário da carga inicial, revoga as exceções por GC, devolve os textos antigos das permissões.
--   Nada é apagado: app.gc_role_defaults e o histórico ficam guardados.
--   Para aplicar o GC_PERM_1 de novo depois, será preciso um script novo (as tabelas de padrão já existirão).
-- =====================================================================
begin;
do $r$
declare
  v_r record; v_cnt int;
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'permissions' and column_name = 'leader_can_delegate')
     or to_regclass('private.gc_perm1_backup') is null then
    raise exception 'GC_PERM_1 REVERTER ABORTADO: GC_PERM_1 nao esta aplicado';
  end if;

  /* 1) volta as 17 funções exatamente como estavam antes do GC_PERM_1 */
  for v_r in select fn, def from private.gc_perm1_backup order by fn loop
    execute v_r.def;
  end loop;

  /* 2) políticas de leitura por vínculo e gatilho do perfil base */
  drop policy if exists gcperm1_growth_groups_select_vinculo on app.growth_groups;
  drop policy if exists gcperm1_gg_memberships_select_vinculo on app.growth_group_memberships;
  drop trigger if exists gcperm1_base_volunteer on app.user_profile_assignments;
  drop function if exists private.v39_base_volunteer_trg();

  /* 3) funções novas */
  drop function if exists app.v39_gc_my_access(uuid);
  drop function if exists app.v39_gc_member_access_get(uuid);
  drop function if exists app.v39_gc_member_access_set(uuid, uuid, text, text, text);
  drop function if exists app.v39_gc_role_defaults_get(uuid);
  drop function if exists app.v39_gc_role_defaults_set(uuid, text, text, boolean, text);
  drop function if exists private.v39_pessoa_status_negado(uuid, uuid, text, text);
  drop function if exists private.v39_gc_ver_valores(uuid, uuid);
  drop function if exists private.v39_gc_pode_encontro(uuid, uuid, jsonb);
  drop function if exists private.v39_gc_janela(date, time);
  drop function if exists private.v39_gc_pode(uuid, text);
  drop function if exists private.v39_gc_papel(uuid);
  drop function if exists private.v39_gc_padrao(uuid, text, uuid);

  /* 4) perfil Voluntário incluído pelo GC_PERM_1: encerra (não apaga) */
  update app.user_profile_assignments
     set valid_until = greatest(now(), valid_from)
   where assignment_reason like 'PERFIS_BASE_1%' and (valid_until is null or valid_until > now());
  get diagnostics v_cnt = row_count;
  raise notice 'GC_PERM_1 REVERTER: % perfil(is) Voluntario encerrado(s)', v_cnt;

  /* 5) liberações e bloqueios por GC: revoga (não apaga) */
  update app.user_permission_overrides o
     set revoked_at = now(), revoked_by_user_account_id = o.granted_by_user_account_id,
         revocation_reason = 'GC_PERM_1 revertido: acesso por GC desativado'
    from app.permissions p
   where p.id = o.permission_id and p.module_code = 'gcs' and o.scope_type = 'gc' and o.revoked_at is null
     and o.granted_by_user_account_id is not null;
  get diagnostics v_cnt = row_count;
  raise notice 'GC_PERM_1 REVERTER: % excecao(oes) por GC revogada(s)', v_cnt;

  /* 6) permissões: textos antigos, novas inativadas, coluna removida */
  update app.permissions p set name = x.nome, description = x.descr, updated_at = now()
    from (values
      ('gcs.assignments.manage', 'Gerenciar escala do GC',                 'Gerenciar escala da reuniao do GC'),
      ('gcs.attendance.manage',  'Gerenciar chamada do GC',                'Registrar e corrigir chamada do GC'),
      ('gcs.create',             'Criar GC',                               'Criar Grupo de Crescimento'),
      ('gcs.financial.report',   'Registrar financeiro operacional do GC', 'Registrar valores operacionais sem acesso ao Livro Financeiro Geral'),
      ('gcs.manage_memberships', 'Gerenciar vinculos do GC',               'Gerenciar participantes e funcoes do GC'),
      ('gcs.meetings.create',    'Criar reuniao de GC',                    'Criar reuniao propria do GC'),
      ('gcs.meetings.update',    'Atualizar reuniao de GC',                'Atualizar reuniao propria do GC'),
      ('gcs.meetings.view',      'Visualizar reunioes de GC',              'Visualizar reunioes do GC autorizado'),
      ('gcs.update',             'Atualizar GC',                           'Atualizar GC dentro do escopo autorizado'),
      ('gcs.view',               'Visualizar GCs',                         'Visualizar GCs dentro do escopo autorizado')
    ) x(code, nome, descr)
   where p.code = x.code;
  update app.permissions set is_active = false, updated_at = now() where code in ('gcs.status', 'gcs.delete');
  alter table app.permissions drop column leader_can_delegate;

  /* 7) mantidos para histórico: app.gc_role_defaults, app.gc_role_defaults_history.
        private.gc_perm1_backup é renomeada para permitir reaplicar o GC_PERM_1 depois. */
  alter table private.gc_perm1_backup rename to gc_perm1_backup_revertido;
end;
$r$;
commit;
