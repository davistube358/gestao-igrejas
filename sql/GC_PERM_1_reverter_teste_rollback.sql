-- =====================================================================
-- GC_PERM_1 + PERFIS_BASE_1 · TESTE DO REVERTER COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Aplica o GC_PERM_1, libera um acesso por GC, reverte e confere:
--   R1 a matriz 8 usuários x 18 ações volta a ser igual à de antes; R2 as 17 funções ficam idênticas ao original;
--   R3 políticas, gatilho, funções novas e coluna removidos; R4 nada apagado (Voluntário encerrado, exceções revogadas, histórico mantido).
-- =====================================================================
begin;
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';          -- GC Bela Vista
  v_mp uuid;                                                    -- encontro de hoje fora do horário (criado no teste)
  v_x uuid := '8ba98b4f-61ff-42c3-8aec-a109ee779579';           -- Teste Membro (participante sem conta)
  v_davi_p uuid := '8248463c-92f4-462c-bc13-aabd6c16da93';
  v_disc_p uuid := '804b7141-99be-4436-904c-ade0984a5938';
  v_vol_p uuid;
  v_atores jsonb := jsonb_build_object(
    'master', '9c04ce1b-6107-469d-b9d5-16a67858ba1d', 'pastor', '9281c02a-263f-41de-90be-b07f3847de28',
    'supervisor', 'a45e2103-5189-4fb4-a74f-4c277cd13cb5', 'lider', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93',
    'lider_sem_gc', 'd1ff0a51-f4d0-49d2-a2bb-253af6dc33e2', 'davi', '724283c0-dce4-486a-a65b-bc088ed3f076',
    'discipulo', 'c4a8bdfa-e88c-4391-978a-6cf232116859', 'voluntario', 'd168142d-a4e5-4056-b42d-edf1dd8ae735');
  v_vals text[] := array['A01', 'A02', 'A13'];
  v_m uuid; v_gcname text; v_pay jsonb; v_pay2 jsonb; v_acoes jsonb; v_antes jsonb; v_depois jsonb;
  v_res text := ''; v_diff text := ''; v_r text; v_esp jsonb; a record; c record; v_j jsonb; v_cua uuid; v_vol uuid; v_n int;
begin
  /* ── apoio: simular usuário, tentar ação (sempre desfaz), ler valor ── */
  create function pg_temp.g_try(p_sql text) returns text language plpgsql as $x$
  begin
    begin
      execute p_sql;
      raise exception using errcode = 'G0001', message = 'G_OK';
    exception when others then
      if sqlstate = 'G0001' then return 'OK'; end if;
      if sqlerrm ~* '(permission|denied|sem permiss|nao encontrad|somente|not_found)' then return 'NAO'; end if;
      return 'X:' || left(sqlerrm, 70);
    end;
  end $x$;
  create function pg_temp.g_val(p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin execute p_sql into v; return v; exception when others then return 'ERR:' || left(sqlerrm, 60); end $x$;
  create function pg_temp.g_como(p_au text, p_sql text, p_modo text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    if p_modo = 'try' then v := pg_temp.g_try(p_sql);
    elsif p_modo = 'val' then v := pg_temp.g_val(p_sql);
    else begin execute p_sql; v := 'OK'; exception when others then v := 'X:' || left(sqlerrm, 90); end;
    end if;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create function pg_temp.g_matriz(p_atores jsonb, p_acoes jsonb, p_vals text[]) returns jsonb language plpgsql as $x$
  declare a record; c record; v jsonb := '{}'::jsonb; l jsonb;
  begin
    for a in select key, value #>> '{}' au from jsonb_each(p_atores) loop
      l := '{}'::jsonb;
      for c in select key, value #>> '{}' q from jsonb_each(p_acoes) loop
        l := l || jsonb_build_object(c.key, pg_temp.g_como(a.au, c.q, case when c.key = any (p_vals) then 'val' else 'try' end));
      end loop;
      v := v || jsonb_build_object(a.key, l);
    end loop;
    return v;
  end $x$;
  execute 'grant execute on function pg_temp.g_try(text) to authenticated';
  execute 'grant execute on function pg_temp.g_val(text) to authenticated';

  /* ── cenário: encontro de hoje no horário (com dízimo lançado) ── */
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, localtime(0), 'Teste GC_PERM_1', 'planned') returning id into v_m;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, (localtime(0) - interval '5 hours 30 minutes')::time, 'Teste GC_PERM_1 fora do horario', 'planned') returning id into v_mp;
  insert into app.growth_group_meeting_summaries (meeting_id, church_id, tithe_amount) values (v_m, v_ch, 10);
  select name into v_gcname from app.growth_groups where id = v_gc;
  select ua.person_id into v_vol_p from app.user_accounts ua where ua.auth_user_id = (v_atores->>'voluntario')::uuid;
  select jsonb_strip_nulls(jsonb_build_object('id', p.id, 'nome', p.full_name, 'apelido', p.preferred_name, 'nasc', p.birth_date,
           'sexo', app.v39_sexo_legado(p.sex), 'obs', p.notes, 'gcId', v_gc,
           'fone', (select c2.contact_value from app.person_contacts c2 where c2.person_id = p.id and c2.contact_type in ('whatsapp', 'phone')
                     and c2.valid_until is null order by c2.is_primary desc, c2.created_at desc limit 1)))
    into v_pay from app.people p where p.id = v_x;
  v_pay2 := v_pay || '{"status":"Ativo"}'::jsonb;
  v_pay := v_pay || '{"status":"Em visita"}'::jsonb;

  v_acoes := jsonb_build_object(
    'A01', format('select count(*) from app.growth_groups where id = %L', v_gc),
    'A02', format('select count(*) from app.growth_group_memberships where growth_group_id = %L', v_gc),
    'A03', format('select app.list_gc_meetings(%L::uuid)', v_gc),
    'A04', format('select app.get_gc_meeting(%L::uuid)', v_m),
    'A05', format('select app.v39_save_gc_meeting(%L::uuid, %L::uuid, %L::jsonb, null)', v_gc, v_m,
                  jsonb_build_object('meeting_date', current_date, 'theme', 'Tema editado', 'status', 'planned')),
    'A06', format('select app.v39_save_gc_meeting(%L::uuid, null, %L::jsonb, null)', v_gc,
                  jsonb_build_object('meeting_date', current_date + 1, 'starts_at', '20:00', 'status', 'planned')),
    'A07', format('select app.save_gc_attendance(%L::uuid, %L::jsonb, null)', v_m, jsonb_build_array(jsonb_build_object('person_id', v_x, 'attendance_status', 'present'))),
    'A08', format('select app.save_gc_attendance(%L::uuid, %L::jsonb, null)', v_mp, jsonb_build_array(jsonb_build_object('person_id', v_x, 'attendance_status', 'present'))),
    'A09', format('select app.set_growth_group_membership(%L::uuid, %L::uuid, ''participant'', ''inactive'', ''teste'')', v_gc, v_x),
    'A10', format('select app.update_growth_group(%L::uuid, %L::jsonb)', v_gc, jsonb_build_object('name', v_gcname)),
    'A11', format('select app.set_growth_group_schedule(%L::uuid, %L::jsonb)', v_gc, jsonb_build_object('weekday', 3, 'start_time', '20:00')),
    'A12', format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)', v_m, jsonb_build_object('dizimo', '15', 'oferta', '5')),
    'A13', format('select count(*) from jsonb_array_elements(app.v39_list_gc_meeting_summaries(%L::uuid)) e where e->>''meetingId'' = %L', v_ch, v_m),
    'A14', format('select app.create_growth_group(%L::uuid, %L::jsonb)', v_ch, jsonb_build_object('name', 'GC teste GC_PERM_1')),
    'A15', format('select app.v39_set_growth_group_status(%L::uuid, ''inactive'')', v_gc),
    'A16', format('select app.delete_growth_group(%L::uuid, %L::uuid, ''teste'')', v_ch, v_gc),
    'A17', format('select app.v39_save_person(%L::uuid, %L::jsonb)', v_ch, v_pay),
    'A18', format('select app.v39_save_person(%L::uuid, %L::jsonb)', v_ch, v_pay2));

  /* ── matriz ANTES ── */
  v_antes := pg_temp.g_matriz(v_atores, v_acoes, v_vals);

  /* ── aplicar (mesmo bloco do GC_PERM_1_aplicar.sql) ── */
  declare
    v_def text; v_rx text; v_n int; v_oid oid; v_fn text; v_p jsonb; v_patches jsonb; v_vol uuid; v_cnt int;
  begin
    if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'permissions' and column_name = 'leader_can_delegate') then
      raise exception 'GC_PERM_1 ABORTADO: ja aplicado (a coluna app.permissions.leader_can_delegate ja existe)';
    end if;
  
    /* ── 1) Permissões do módulo GC: textos simples, quem o líder pode delegar, e as duas críticas que faltavam ── */
    alter table app.permissions add column leader_can_delegate boolean not null default false;
    comment on column app.permissions.leader_can_delegate is
      'GC_PERM_1: o lider do GC pode liberar ou bloquear esta permissao para um participante do proprio GC (so permissoes do modulo gcs)';
  
    insert into app.permissions (code, name, description, module_code, action_type, sensitivity)
    select x.code, x.nome, x.descr, 'gcs', x.acao, 'administrative'
      from (values ('gcs.status', 'Encerrar ou reativar o GC', 'Muda a situação do GC (ativo, encerrado). Só master e pastor.', 'update'),
                   ('gcs.delete', 'Excluir o GC', 'Exclui o GC. Só o master.', 'delete')) x(code, nome, descr, acao)
     where not exists (select 1 from app.permissions p where p.code = x.code);
  
    update app.permissions p
       set name = x.nome, description = x.descr, leader_can_delegate = x.deleg, updated_at = now()
      from (values
        ('gcs.view',               'Ver o GC',                      'Ver o GC: participantes, agenda e endereço.', false),
        ('gcs.meetings.view',      'Ver os encontros',              'Ver os encontros do GC e quem esteve presente.', false),
        ('gcs.attendance.manage',  'Fazer a chamada',               'Fazer a chamada de um encontro aberto, no horário do encontro.', true),
        ('gcs.meetings.update',    'Editar o encontro',             'Editar tema, recados e escala de um encontro aberto, no horário do encontro.', true),
        ('gcs.assignments.manage', 'Montar a escala',               'A escala do GC é gravada junto com o encontro: segue a permissão "Editar o encontro".', false),
        ('gcs.meetings.create',    'Abrir encontro',                'Abrir encontro novo e lançar encontro fora do horário.', true),
        ('gcs.manage_memberships', 'Mudar a situação das pessoas',  'Mudar a situação de uma pessoa no GC (ativa, inativa, saiu) e a situação dela na igreja.', true),
        ('gcs.financial.report',   'Dízimos e ofertas',             'Lançar e ver os dízimos e ofertas dos encontros do GC.', true),
        ('gcs.update',             'Alterar dados do GC',           'Alterar nome, endereço e horário do GC.', true),
        ('gcs.create',             'Criar GC',                      'Criar GC novo. Só master, pastor e supervisor.', false),
        ('gcs.status',             'Encerrar ou reativar o GC',     'Muda a situação do GC (ativo, encerrado). Só master e pastor.', false),
        ('gcs.delete',             'Excluir o GC',                  'Exclui o GC. Só o master.', false)
      ) x(code, nome, descr, deleg)
     where p.code = x.code;
  
    -- o Master tem todas as permissões: inclui as duas novas
    insert into app.profile_permissions (profile_id, permission_id, effect)
    select ap.id, p.id, 'allow' from app.access_profiles ap cross join app.permissions p
     where ap.code = 'master' and p.code in ('gcs.status', 'gcs.delete')
       and not exists (select 1 from app.profile_permissions pp where pp.profile_id = ap.id and pp.permission_id = p.id);
  
    /* ── 2) Padrão do módulo GC por vínculo (o Master muda na tela Perfis e módulos) ── */
    create table app.gc_role_defaults (
      id uuid primary key default gen_random_uuid(),
      church_id uuid references app.churches(id),           -- nulo = padrão do sistema; com igreja = ajuste daquela igreja
      role text not null check (role in ('lideranca', 'participante')),
      permission_id uuid not null references app.permissions(id),
      allowed boolean not null,
      updated_at timestamptz not null default now(),
      updated_by_user_account_id uuid references app.user_accounts(id),
      reason text);
    create unique index gc_role_defaults_uq on app.gc_role_defaults (coalesce(church_id, '00000000-0000-0000-0000-000000000000'::uuid), role, permission_id);
    comment on table app.gc_role_defaults is 'GC_PERM_1: padrao do modulo GC por vinculo (lideranca = lider, co-lider, supervisor; participante = participante, anfitriao)';
    alter table app.gc_role_defaults enable row level security;
    revoke all on app.gc_role_defaults from public, anon, authenticated;
  
    create table app.gc_role_defaults_history (
      id uuid primary key default gen_random_uuid(),
      church_id uuid not null references app.churches(id),
      role text not null,
      permission_id uuid not null references app.permissions(id),
      previous_allowed boolean,
      new_allowed boolean not null,
      reason text not null check (length(btrim(reason)) >= 3),
      changed_by_user_account_id uuid references app.user_accounts(id),
      changed_at timestamptz not null default now());
    alter table app.gc_role_defaults_history enable row level security;
    revoke all on app.gc_role_defaults_history from public, anon, authenticated;
  
    insert into app.gc_role_defaults (church_id, role, permission_id, allowed, reason)
    select null, r.role, p.id,
           case when r.role = 'lideranca' then p.code not in ('gcs.create', 'gcs.status', 'gcs.delete')
                else p.code in ('gcs.view', 'gcs.meetings.view', 'gcs.attendance.manage', 'gcs.meetings.update', 'gcs.assignments.manage') end,
           'GC_PERM_1: padrao inicial'
      from app.permissions p cross join (values ('lideranca'), ('participante')) r(role)
     where p.module_code = 'gcs' and p.is_active;
  
    /* ── 3) Regra única do GC: permissão + vínculo ── */
    create function private.v39_gc_padrao(p_church_id uuid, p_role text, p_permission_id uuid)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
      select coalesce(
        (select d.allowed from app.gc_role_defaults d where d.church_id = p_church_id and d.role = p_role and d.permission_id = p_permission_id),
        (select d.allowed from app.gc_role_defaults d where d.church_id is null and d.role = p_role and d.permission_id = p_permission_id),
        false)
    $f$;
  
    create function private.v39_gc_papel(p_growth_group_id uuid)
    returns text language sql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
      select case
        when private.v39_gc_supervisor_can(p_growth_group_id) or private.has_active_gc_membership(p_growth_group_id, array['leader', 'co_leader']) then 'lideranca'
        when private.has_active_gc_membership(p_growth_group_id, array['participant', 'host']) then 'participante'
      end
    $f$;
  
    create function private.v39_gc_pode(p_growth_group_id uuid, p_permission_code text)
    returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
    declare v_ch uuid; v_pid uuid; v_deleg boolean; v_cua uuid; v_papel text;
    begin
      if p_growth_group_id is null or p_permission_code is null or app.current_user_account_id() is null then return false; end if;
      select g.church_id into v_ch from app.growth_groups g where g.id = p_growth_group_id;
      if v_ch is null or not private.has_active_church_access(v_ch) then return false; end if;
      select p.id, p.leader_can_delegate into v_pid, v_deleg from app.permissions p
       where p.code = p_permission_code and p.module_code = 'gcs' and p.is_active;
      if v_pid is null then return false; end if;
      -- master: tudo; pastor: tudo menos excluir (como hoje)
      if private.has_active_profile_in_church(v_ch, array['master']) then return true; end if;
      if p_permission_code = 'gcs.delete' then return false; end if;
      if private.has_active_profile_in_church(v_ch, array['pastor']) then return true; end if;
      -- críticas: nunca por vínculo nem por delegação
      if p_permission_code in ('gcs.create', 'gcs.status') then return false; end if;
      v_cua := app.current_church_user_access_id(v_ch);
      if v_cua is null then return false; end if;
      -- bloqueio: "Bloqueado" do Master na ficha (igreja) ou bloqueio do líder neste GC
      if exists (select 1 from app.user_permission_overrides o
                  where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'deny' and o.revoked_at is null
                    and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                    and (o.scope_type = 'global' or (o.scope_type = 'church' and (o.scope_id is null or o.scope_id = v_ch))
                         or (o.scope_type = 'gc' and o.scope_id = p_growth_group_id))) then
        return false;
      end if;
      v_papel := private.v39_gc_papel(p_growth_group_id);
      if v_papel is null then return false; end if;
      -- liberação do líder para este participante, neste GC (só permissão delegável)
      if v_papel = 'participante' and v_deleg and exists (
           select 1 from app.user_permission_overrides o
            where o.church_user_access_id = v_cua and o.permission_id = v_pid and o.effect = 'allow' and o.revoked_at is null
              and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
              and o.scope_type = 'gc' and o.scope_id = p_growth_group_id) then
        return true;
      end if;
      return private.v39_gc_padrao(v_ch, v_papel, v_pid);
    end $f$;
    comment on function private.v39_gc_pode(uuid, text) is
      'GC_PERM_1: master tudo; pastor tudo menos excluir; bloqueio (ficha ou lider) vence; lideranca/participante seguem o padrao do vinculo; o lider pode liberar permissao delegavel para o participante do proprio GC';
  
    create function private.v39_gc_janela(p_date date, p_start time)
    returns boolean language sql stable set search_path to 'pg_catalog' as $f$
      select p_date is not null and p_date = current_date
         and (p_start is null or localtimestamp between (p_date + p_start) - interval '60 minutes' and (p_date + p_start) + interval '240 minutes')
    $f$;
    comment on function private.v39_gc_janela(date, time) is 'GC_PERM_1: mesma janela do app (encAbertoGC): no dia do encontro, de 1h antes a 4h depois do inicio';
  
    create function private.v39_gc_pode_encontro(p_growth_group_id uuid, p_meeting_id uuid, p_payload jsonb)
    returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_m app.growth_group_meetings%rowtype; v_st text := coalesce(nullif(p_payload->>'status', ''), 'planned');
    begin
      if private.v39_gc_pode(p_growth_group_id, 'gcs.meetings.create') then return true; end if;   -- abre e lança fora do horário
      if p_meeting_id is null or v_st not in ('planned', 'open', 'completed')
         or not private.v39_gc_pode(p_growth_group_id, 'gcs.meetings.update') then return false; end if;
      select * into v_m from app.growth_group_meetings where id = p_meeting_id and growth_group_id = p_growth_group_id;
      if not found or v_m.status not in ('planned', 'open') then return false; end if;
      return private.v39_gc_janela(v_m.meeting_date, v_m.starts_at)
         and private.v39_gc_janela(coalesce(nullif(p_payload->>'meeting_date', '')::date, v_m.meeting_date),
                                   coalesce(nullif(p_payload->>'starts_at', '')::time, v_m.starts_at));
    end $f$;
  
    create function private.v39_gc_ver_valores(p_church_id uuid, p_meeting_id uuid)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'treasury'])
          or app.has_permission('financial.reports.view', p_church_id)
          or exists (select 1 from app.growth_group_meetings m where m.id = p_meeting_id and private.v39_gc_pode(m.growth_group_id, 'gcs.financial.report'))
    $f$;
  
    create function private.v39_pessoa_status_negado(p_church_id uuid, p_person_id uuid, p_status text, p_jornada text)
    returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.church_id = p_church_id
                      where gm.person_id = p_person_id and gm.role_type in ('participant', 'host') and gm.ended_at is null and gm.status in ('pending', 'active', 'inactive'))
         and not exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.church_id = p_church_id
                          where gm.person_id = p_person_id and gm.role_type in ('participant', 'host') and gm.ended_at is null and gm.status in ('pending', 'active', 'inactive')
                            and private.v39_gc_pode(gm.growth_group_id, 'gcs.manage_memberships'))
         and exists (select 1 from (select cp.status, cp.journey_stage from app.church_people cp
                                     where cp.church_id = p_church_id and cp.person_id = p_person_id
                                     order by (cp.ended_at is null) desc, cp.started_at desc nulls last limit 1) c
                      where c.status is distinct from p_status or (p_jornada is not null and c.journey_stage is distinct from p_jornada))
    $f$;
    comment on function private.v39_pessoa_status_negado(uuid, uuid, text, text) is
      'GC_PERM_1: pessoa de GC so muda de situacao/etapa por quem tem "Mudar a situacao das pessoas" no GC dela (ou quem pode editar o cadastro)';
  
    /* ── 4) RPCs do app ── */
    create function app.v39_gc_my_access(p_growth_group_id uuid)
    returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
      select jsonb_build_object(
        'papel', private.v39_gc_papel(p_growth_group_id),
        'permissoes', coalesce((select jsonb_object_agg(p.code, private.v39_gc_pode(p_growth_group_id, p.code))
                                  from app.permissions p where p.module_code = 'gcs' and p.is_active), '{}'::jsonb))
    $f$;
  
    create function app.v39_gc_member_access_get(p_growth_group_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_ch uuid;
      v_ordem constant text[] := array['gcs.view','gcs.meetings.view','gcs.attendance.manage','gcs.meetings.update','gcs.meetings.create','gcs.manage_memberships','gcs.financial.report','gcs.update'];
    begin
      select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
      if v_ch is null or not private.v39_gc_pode(p_growth_group_id, 'gcs.manage_memberships') then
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
  
    create function app.v39_gc_member_access_set(p_growth_group_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text)
    returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_ch uuid; v_perm app.permissions%rowtype; v_cua uuid; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
      select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
      if v_ch is null or not private.v39_gc_pode(p_growth_group_id, 'gcs.manage_memberships') then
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
  
    create function app.v39_gc_role_defaults_get(p_church_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    begin
      if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
      end if;
      return coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
                   'critica', p.code in ('gcs.create', 'gcs.status', 'gcs.delete'), 'delegavel', p.leader_can_delegate,
                   'lideranca', private.v39_gc_padrao(p_church_id, 'lideranca', p.id),
                   'participante', private.v39_gc_padrao(p_church_id, 'participante', p.id),
                   'ajustado', exists (select 1 from app.gc_role_defaults d where d.church_id = p_church_id and d.permission_id = p.id)) order by p.code)
                 from app.permissions p where p.module_code = 'gcs' and p.is_active), '[]'::jsonb);
    end $f$;
  
    create function app.v39_gc_role_defaults_set(p_church_id uuid, p_role text, p_permission_code text, p_allowed boolean, p_reason text)
    returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_prev boolean; v_reason text := nullif(btrim(p_reason), '');
    begin
      if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
        perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
      end if;
      if p_role is null or p_role not in ('lideranca', 'participante') or p_allowed is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
      if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
      select id into v_pid from app.permissions where code = p_permission_code and module_code = 'gcs' and is_active;
      if v_pid is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Permissao do GC invalida'); end if;
      if p_allowed and p_permission_code in ('gcs.create', 'gcs.status', 'gcs.delete') then
        perform app.raise_domain_error('CRITICAL_PERMISSION', 'Criar, encerrar e excluir GC ficam so com master e pastor');
      end if;
      v_prev := private.v39_gc_padrao(p_church_id, p_role, v_pid);
      update app.gc_role_defaults set allowed = p_allowed, updated_at = now(), updated_by_user_account_id = v_actor, reason = v_reason
       where church_id = p_church_id and role = p_role and permission_id = v_pid;
      if not found then
        insert into app.gc_role_defaults (church_id, role, permission_id, allowed, updated_by_user_account_id, reason)
        values (p_church_id, p_role, v_pid, p_allowed, v_actor, v_reason);
      end if;
      insert into app.gc_role_defaults_history (church_id, role, permission_id, previous_allowed, new_allowed, reason, changed_by_user_account_id)
      values (p_church_id, p_role, v_pid, v_prev, p_allowed, v_reason, v_actor);
      return jsonb_build_object('ok', true, 'papel', p_role, 'permissao', p_permission_code, 'liberado', p_allowed);
    end $f$;
  
    revoke all on function private.v39_gc_padrao(uuid, text, uuid), private.v39_gc_papel(uuid), private.v39_gc_pode(uuid, text),
      private.v39_gc_janela(date, time), private.v39_gc_pode_encontro(uuid, uuid, jsonb), private.v39_gc_ver_valores(uuid, uuid),
      private.v39_pessoa_status_negado(uuid, uuid, text, text),
      app.v39_gc_my_access(uuid), app.v39_gc_member_access_get(uuid), app.v39_gc_member_access_set(uuid, uuid, text, text, text),
      app.v39_gc_role_defaults_get(uuid), app.v39_gc_role_defaults_set(uuid, text, text, boolean, text) from public, anon;
    grant execute on function private.v39_gc_padrao(uuid, text, uuid), private.v39_gc_papel(uuid), private.v39_gc_pode(uuid, text),
      private.v39_gc_janela(date, time), private.v39_gc_pode_encontro(uuid, uuid, jsonb), private.v39_gc_ver_valores(uuid, uuid),
      private.v39_pessoa_status_negado(uuid, uuid, text, text),
      app.v39_gc_my_access(uuid), app.v39_gc_member_access_get(uuid), app.v39_gc_member_access_set(uuid, uuid, text, text, text),
      app.v39_gc_role_defaults_get(uuid), app.v39_gc_role_defaults_set(uuid, text, text, boolean, text) to authenticated;
  
    /* ── 5) Leitura direta das tabelas (o app lê growth_groups pelo PostgREST): o participante vê o próprio GC ── */
    create policy gcperm1_growth_groups_select_vinculo on app.growth_groups for select to authenticated
      using (private.v39_gc_pode(id, 'gcs.view'));
    create policy gcperm1_gg_memberships_select_vinculo on app.growth_group_memberships for select to authenticated
      using (private.v39_gc_pode(growth_group_id, 'gcs.view'));
  
    /* ── 6) Funções existentes: troca só a regra de acesso (o resto do corpo fica idêntico; original guardado para o reverter) ── */
    create table private.gc_perm1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.gc_perm1_backup from public, anon, authenticated;
  
    v_patches := jsonb_build_array(
      -- leituras: quem pode ver pelo vínculo também lê
      jsonb_build_object('fn', 'private.get_growth_group__d5raw',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      jsonb_build_object('fn', 'private.list_gc_meetings__d5raw',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.meetings.view')) then$q$),
      jsonb_build_object('fn', 'private.get_gc_meeting__d5raw',
        'de',   $q$or not private.can_view_growth_group(v_m.growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.view')) then$q$),
      jsonb_build_object('fn', 'private.list_growth_groups__d5raw',
        'de',   $q$and private.can_view_growth_group(g.id) and$q$,
        'para', $q$and (private.can_view_growth_group(g.id) or private.v39_gc_pode(g.id, 'gcs.view')) and$q$),
      jsonb_build_object('fn', 'app.v39_save_gc_meeting',
        'de',   $q$if not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$if not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      -- encontro: abrir = "Abrir encontro"; editar no horário = "Editar o encontro"
      jsonb_build_object('fn', 'app.save_gc_meeting',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      jsonb_build_object('fn', 'app.save_gc_meeting',
        'de',   $q$v_leader:=(private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id));$q$,
        'para', $q$v_leader:=private.v39_gc_pode_encontro(p_growth_group_id, p_meeting_id, p_payload); /* GC_PERM_1 */$q$),
      -- chamada: "Fazer a chamada", no horário do encontro (ou a qualquer hora com "Abrir encontro")
      jsonb_build_object('fn', 'app.save_gc_attendance',
        'de',   $q$or not private.can_view_growth_group(v_m.growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.view')) then$q$),
      jsonb_build_object('fn', 'app.save_gc_attendance',
        'de',   $q$v_leader:=(private.has_active_gc_membership(v_m.growth_group_id,array['leader']) or private.v39_gc_supervisor_can(v_m.growth_group_id));$q$,
        'para', $q$v_leader:=private.v39_gc_pode(v_m.growth_group_id, 'gcs.attendance.manage') and (private.v39_gc_pode(v_m.growth_group_id, 'gcs.meetings.create') or (v_m.status in ('planned','open') and private.v39_gc_janela(v_m.meeting_date, v_m.starts_at))); /* GC_PERM_1 */$q$),
      -- situação da pessoa no GC: "Mudar a situação das pessoas"
      jsonb_build_object('fn', 'app.set_growth_group_membership',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      jsonb_build_object('fn', 'app.set_growth_group_membership',
        'de',   $q$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id);$q$,
        'para', $q$v_leader:=private.v39_gc_pode(p_growth_group_id, 'gcs.manage_memberships'); /* GC_PERM_1 */$q$),
      -- dados e horário do GC: "Alterar dados do GC"
      jsonb_build_object('fn', 'app.set_growth_group_schedule',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      jsonb_build_object('fn', 'app.set_growth_group_schedule',
        'de',   $q$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']);$q$,
        'para', $q$v_leader:=private.v39_gc_pode(p_growth_group_id, 'gcs.update'); /* GC_PERM_1 */$q$),
      jsonb_build_object('fn', 'app.update_growth_group',
        'de',   $q$or not private.can_view_growth_group(p_growth_group_id) then$q$,
        'para', $q$or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then$q$),
      jsonb_build_object('fn', 'app.update_growth_group',
        'de',   $q$v_leader:=(private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id));$q$,
        'para', $q$v_leader:=private.v39_gc_pode(p_growth_group_id, 'gcs.update'); /* GC_PERM_1 */$q$),
      -- dízimos e ofertas: "Dízimos e ofertas"
      jsonb_build_object('fn', 'app.v39_save_gc_meeting_summary',
        'de',   $q$(private.has_active_gc_membership(v_m.growth_group_id, array['leader','co_leader']) or private.v39_gc_supervisor_can(v_m.growth_group_id))$q$,
        'para', $q$private.v39_gc_pode(v_m.growth_group_id, 'gcs.financial.report') /* GC_PERM_1 */$q$),
      jsonb_build_object('fn', 'app.v39_list_gc_meeting_summaries',
        'de',   $q$from app.growth_group_meeting_summaries where church_id = p_church_id)$q$,
        'para', $q$from app.growth_group_meeting_summaries where church_id = p_church_id and private.v39_gc_ver_valores(p_church_id, meeting_id) /* GC_PERM_1 */)$q$),
      -- criar GC: master, pastor ou supervisor (antes: qualquer usuário da igreja)
      jsonb_build_object('fn', 'app.create_growth_group',
        'de',   $q$perform app.assert_church_access(p_church_id);$q$,
        'para', $q$perform app.assert_church_access(p_church_id); if not private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor']) then perform app.raise_domain_error('PERMISSION_DENIED','Somente master, pastor ou supervisor criam GC'); end if; /* GC_PERM_1 */$q$),
      -- situação/etapa de pessoa de GC: só quem tem "Mudar a situação das pessoas" no GC dela (ou quem pode editar o cadastro)
      jsonb_build_object('fn', 'app.v39_save_person',
        'de',   $q$/* 3) situação na igreja + vínculo com o GC */$q$,
        'para', $q$if not v_novo and not v_del and not v_pode and private.v39_pessoa_status_negado(p_church_id, v_id, v_cst, v_jor) then perform app.raise_domain_error('PERSON_STATUS_DENIED','Somente a lideranca do GC (ou quem ela liberou), secretaria, pastor ou master mudam a situacao desta pessoa'); end if; /* GC_PERM_1 */ /* 3) situação na igreja + vínculo com o GC */$q$),
      -- exceções do líder (por GC) não viram exceção do módulo inteiro na ficha nem são apagadas pela ficha
      jsonb_build_object('fn', 'app.v39_my_module_access',
        'de',   $q$p2.module_code = p.module_code and o.revoked_at is null$q$,
        'para', $q$p2.module_code = p.module_code and o.revoked_at is null and o.scope_type in ('global','church') /* GC_PERM_1 */$q$),
      jsonb_build_object('fn', 'app.v39_user_module_access',
        'de',   $q$p2.module_code = p.module_code and o.revoked_at is null$q$,
        'para', $q$p2.module_code = p.module_code and o.revoked_at is null and o.scope_type in ('global','church') /* GC_PERM_1 */$q$),
      jsonb_build_object('fn', 'app.v39_set_user_module_access',
        'de',   $q$where o.church_user_access_id = v_cua and o.revoked_at is null and o.permission_id in$q$,
        'para', $q$where o.church_user_access_id = v_cua and o.revoked_at is null and o.scope_type in ('global','church') /* GC_PERM_1 */ and o.permission_id in$q$)
    );
  
    for v_fn in select distinct e->>'fn' from jsonb_array_elements(v_patches) e loop
      select count(*), min(p.oid) into v_cnt, v_oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace
       where s.nspname = split_part(v_fn, '.', 1) and p.proname = split_part(v_fn, '.', 2);
      if v_cnt <> 1 then raise exception 'GC_PERM_1 ABORTADO: % tem % versoes (esperado 1)', v_fn, v_cnt; end if;
      v_def := pg_get_functiondef(v_oid);
      insert into private.gc_perm1_backup (fn, def) values (v_fn, v_def);
      for v_p in select e from jsonb_array_elements(v_patches) e where e->>'fn' = v_fn loop
        v_rx := regexp_replace(regexp_replace(v_p->>'de', '([.^$*+?()\[\]{}|\\])', '\\\1', 'g'), '\s+', '\\s+', 'g');
        select count(*) into v_n from regexp_matches(v_def, v_rx, 'g');
        if v_n <> 1 then raise exception 'GC_PERM_1 ABORTADO: trecho encontrado % vez(es) em % (esperado 1): %', v_n, v_fn, v_p->>'de'; end if;
        v_def := regexp_replace(v_def, v_rx, v_p->>'para');
      end loop;
      execute v_def;
    end loop;
  
    /* ── 7) PERFIS_BASE_1: todo usuário com o perfil Voluntário ── */
    select id into v_vol from app.access_profiles where code = 'volunteer' and church_id is null and is_active;
    if v_vol is null then raise exception 'GC_PERM_1 ABORTADO: perfil volunteer (sistema) nao encontrado'; end if;
  
    create function private.v39_base_volunteer_trg() returns trigger
    language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_vol uuid;
    begin
      if new.is_primary is not true or new.valid_until is not null then return null; end if;
      if not exists (select 1 from app.church_user_access c where c.id = new.church_user_access_id and c.status = 'active') then return null; end if;
      select id into v_vol from app.access_profiles where code = 'volunteer' and church_id is null and is_active;
      if v_vol is null then return null; end if;
      if exists (select 1 from app.user_profile_assignments x where x.church_user_access_id = new.church_user_access_id and x.profile_id = v_vol
                   and (x.valid_until is null or x.valid_until > now())) then return null; end if;
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
      values (new.church_user_access_id, v_vol, false, clock_timestamp(), new.assigned_by_user_account_id, 'PERFIS_BASE_1: perfil base Voluntario');   -- clock_timestamp: nao colide com um Voluntario encerrado na mesma transacao
      return null;
    end $f$;
    revoke all on function private.v39_base_volunteer_trg() from public, anon, authenticated;
    -- adiado para o fim da transação: a aprovação grava os perfis extras antes (assim não colide com quem marcou "Voluntário" na aprovação)
    create constraint trigger gcperm1_base_volunteer after insert on app.user_profile_assignments
      deferrable initially deferred for each row execute function private.v39_base_volunteer_trg();
  
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
    select cua.id, v_vol, false, now(), null, 'PERFIS_BASE_1: perfil base Voluntario (carga inicial)'
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
     where cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and not exists (select 1 from app.user_profile_assignments x where x.church_user_access_id = cua.id and x.profile_id = v_vol
                         and (x.valid_until is null or x.valid_until > now()));
    get diagnostics v_cnt = row_count;
    raise notice 'GC_PERM_1: perfil Voluntario incluido para % acesso(s)', v_cnt;
  end;

  /* ── reverter (mesmo bloco do GC_PERM_1_reverter.sql), com uma liberação por GC ativa ── */
  v_r := pg_temp.g_como(v_atores->>'lider', format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, ''gcs.meetings.create'', ''liberar'', ''Teste reverter'')', v_gc, v_davi_p), 'exec');
  if v_r <> 'OK' then raise exception 'FALHOU R0 (liberar antes de reverter): %', v_r; end if;

  set constraints app.gcperm1_base_volunteer immediate;  -- no editor o reverter roda em outra transacao; aqui dispara os eventos pendentes antes do drop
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

  /* ── matriz depois de reverter: tem que ser igual à de antes ── */
  v_depois := pg_temp.g_matriz(v_atores, v_acoes, v_vals);
  for a in select key from jsonb_each(v_atores) order by key loop
    for c in select key from jsonb_each(v_acoes) order by key loop
      if (v_antes #>> array[a.key, c.key]) is distinct from (v_depois #>> array[a.key, c.key]) then
        v_diff := v_diff || a.key || '.' || c.key || ' ' || coalesce(v_antes #>> array[a.key, c.key], '?') || '>' || coalesce(v_depois #>> array[a.key, c.key], '?') || '; ';
      end if;
    end loop;
  end loop;
  if v_diff <> '' then raise exception 'FALHOU R1 (acesso nao voltou ao de antes): %', v_diff; end if;
  v_res := v_res || 'R1 matriz igual a de antes; ';

  select count(*) into v_n from private.gc_perm1_backup_revertido b
    join pg_proc p on p.proname = split_part(b.fn, '.', 2)
    join pg_namespace s on s.oid = p.pronamespace and s.nspname = split_part(b.fn, '.', 1)
   where pg_get_functiondef(p.oid) = b.def;
  if v_n <> 17 then raise exception 'FALHOU R2 (% de 17 funcoes identicas ao original)', v_n; end if;
  v_res := v_res || 'R2 17 funcoes identicas; ';

  if exists (select 1 from pg_policies where policyname like 'gcperm1%')
     or exists (select 1 from pg_trigger where tgname = 'gcperm1_base_volunteer')
     or exists (select 1 from pg_proc where proname in ('v39_gc_pode', 'v39_gc_my_access', 'v39_base_volunteer_trg'))
     or exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'permissions' and column_name = 'leader_can_delegate') then
    raise exception 'FALHOU R3 (sobrou objeto do GC_PERM_1)';
  end if;
  v_res := v_res || 'R3 objetos removidos; ';

  if exists (select 1 from app.user_profile_assignments where assignment_reason like 'PERFIS_BASE_1%' and valid_until is null)
     or not exists (select 1 from app.user_profile_assignments where assignment_reason like 'PERFIS_BASE_1%') then
    raise exception 'FALHOU R4 (Voluntario da carga: deveria estar encerrado, nao apagado)';
  end if;
  if exists (select 1 from app.user_permission_overrides where scope_type = 'gc' and revoked_at is null)
     or not exists (select 1 from app.user_permission_overrides where scope_type = 'gc' and revocation_reason like 'GC_PERM_1 revertido%') then
    raise exception 'FALHOU R4 (excecao por GC: deveria estar revogada, nao apagada)';
  end if;
  if exists (select 1 from app.permissions where code in ('gcs.status', 'gcs.delete') and is_active)
     or (select name from app.permissions where code = 'gcs.view') <> 'Visualizar GCs'
     or to_regclass('app.gc_role_defaults_history') is null then
    raise exception 'FALHOU R4 (permissoes/historico)';
  end if;
  v_res := v_res || 'R4 nada apagado';

  raise exception 'TESTE GC_PERM_1 REVERTER CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
