-- DELEG_GC_1: TESTE COM ROLLBACK (nada é gravado). Rodar o arquivo inteiro de uma vez.
create temp table t_antes(acc uuid, gc uuid, code text, pode boolean) on commit drop;
do $p$
declare r record;
begin
  for r in select distinct ua.id acc, ua.auth_user_id uid, m.growth_group_id gc
             from app.user_accounts ua
             join app.church_user_access c on c.user_account_id = ua.id and c.status = 'active'
             join app.growth_groups g on g.church_id = c.church_id
             join app.growth_group_memberships m on m.growth_group_id = g.id and m.person_id = ua.person_id and m.status = 'active' and m.ended_at is null
            where ua.status = 'active' loop
    perform set_config('request.jwt.claim.sub', r.uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', r.uid, 'role', 'authenticated')::text, true);
    insert into t_antes select r.acc, r.gc, p.code, private.v39_gc_pode(r.gc, p.code) from app.permissions p where p.module_code = 'gcs' and p.is_active;
  end loop;
end $p$;
create temp table t_ov on commit drop as select id, revoked_at from app.user_permission_overrides;

-- DELEG_GC_1: o líder de GC libera funções à própria equipe.
-- Nasce DESLIGADO em todas as igrejas: sem linha ligada, só o Master libera (como hoje).
-- Não altera liberações existentes. Ao sair do GC (daqui para a frente), a liberação dada ali é encerrada.

create table if not exists app.gc_delegation_settings (
  church_id uuid not null references app.churches(id),
  permission_id uuid not null references app.permissions(id),
  enabled boolean not null,
  reason text not null,
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid not null references app.user_accounts(id),
  primary key (church_id, permission_id));

create table if not exists app.gc_delegation_history (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  permission_id uuid not null references app.permissions(id),
  enabled boolean not null,
  reason text not null,
  changed_at timestamptz not null default now(),
  changed_by_user_account_id uuid not null references app.user_accounts(id));

create table if not exists app.gc_delegation_grants (
  override_id uuid primary key references app.user_permission_overrides(id),
  church_id uuid not null references app.churches(id),
  growth_group_id uuid not null references app.growth_groups(id),
  person_id uuid not null references app.people(id),
  created_at timestamptz not null default now());

alter table app.gc_delegation_settings enable row level security;
alter table app.gc_delegation_history enable row level security;
alter table app.gc_delegation_grants enable row level security;
revoke all on app.gc_delegation_settings, app.gc_delegation_history, app.gc_delegation_grants from anon, authenticated;

-- Quem é líder (ou co-líder) deste GC numa igreja com alguma função delegável ligada
create or replace function private.v39_gc_lider_delega(p_growth_group_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select exists (select 1 from app.growth_groups g
     where g.id = p_growth_group_id
       and private.has_active_church_access(g.church_id)
       and private.has_active_gc_membership(g.id, array['leader','co_leader'])
       and exists (select 1 from app.gc_delegation_settings s where s.church_id = g.church_id and s.enabled))
$f$;

create or replace function app.v39_gc_delegation_config_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve a delegacao');
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
            'sensivel', p.sensitivity, 'ligado', coalesce(s.enabled, false)) order by p.name)
    from app.permissions p
    left join app.gc_delegation_settings s on s.permission_id = p.id and s.church_id = p_church_id
   where p.module_code = 'gcs' and p.is_active and p.leader_can_delegate), '[]'::jsonb);
end $f$;

create or replace function app.v39_gc_delegation_config_set(p_church_id uuid, p_permission_code text, p_enabled boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_reason text := nullif(btrim(p_reason), '');
begin
  if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera a delegacao');
  end if;
  if p_enabled is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
  if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select id into v_pid from app.permissions where code = p_permission_code and module_code = 'gcs' and is_active and leader_can_delegate;
  if v_pid is null then perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'Esta funcao nao pode ser delegada'); end if;
  insert into app.gc_delegation_settings (church_id, permission_id, enabled, reason, updated_by_user_account_id)
  values (p_church_id, v_pid, p_enabled, v_reason, v_actor)
  on conflict (church_id, permission_id) do update
     set enabled = excluded.enabled, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
  insert into app.gc_delegation_history (church_id, permission_id, enabled, reason, changed_by_user_account_id)
  values (p_church_id, v_pid, p_enabled, v_reason, v_actor);
  return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'ligado', p_enabled);
end $f$;

-- Mesma saída de antes para o Master (mais "papel"); o líder vê só o que pode delegar
create or replace function app.v39_gc_member_access_get(p_growth_group_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_ch uuid; v_master boolean; v_codes text[]; v_eu uuid;
  v_ordem constant text[] := array['gcs.view','gcs.meetings.view','gcs.attendance.manage','gcs.meetings.update','gcs.meetings.create','gcs.manage_memberships','gcs.financial.report','gcs.update'];
begin
  select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
  v_master := v_ch is not null and private.v39_gc_libera_acessos(p_growth_group_id);
  if v_ch is null or not (v_master or private.v39_gc_lider_delega(p_growth_group_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para ver os acessos dos participantes');
  end if;
  if v_master then
    v_codes := v_ordem;
  else
    select coalesce(array_agg(p.code), '{}') into v_codes
      from app.gc_delegation_settings s join app.permissions p on p.id = s.permission_id
     where s.church_id = v_ch and s.enabled and p.is_active and p.leader_can_delegate and p.module_code = 'gcs'
       and private.v39_gc_pode(p_growth_group_id, p.code);
    select person_id into v_eu from app.user_accounts where id = app.current_user_account_id();
  end if;
  return jsonb_build_object(
    'papel', case when v_master then 'master' else 'lider' end,
    'permissoes', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
                                   'delegavel', p.leader_can_delegate, 'padrao', private.v39_gc_padrao(v_ch, 'participante', p.id))
                                   order by array_position(v_ordem, p.code))
                              from app.permissions p where p.module_code = 'gcs' and p.is_active and p.code = any (v_codes)), '[]'::jsonb),
    'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'temAcesso', x.cua is not null,
          'excecoes', x.exc, 'gcPeloNivel', x.cua is not null and private.v39_modulo_do_nivel(v_ch, x.cua, 'gcs'),
          'travadas', x.trav) order by x.nome)
      from (select distinct on (gm.person_id) gm.person_id pid, coalesce(pe.preferred_name, pe.full_name) nome, cua.id cua,
                   coalesce((select jsonb_object_agg(p2.code, o.effect) from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                              where o.church_user_access_id = cua.id and o.scope_type = 'gc' and o.scope_id = p_growth_group_id
                                and p2.code = any (v_codes)
                                and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())), '{}'::jsonb) exc,
                   coalesce((select jsonb_agg(distinct p3.code) from app.user_permission_overrides o join app.permissions p3 on p3.id = o.permission_id
                              where o.church_user_access_id = cua.id and o.effect = 'deny' and p3.code = any (v_codes)
                                and o.revoked_at is null and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                                and (o.scope_type in ('global','church') or (o.scope_type = 'gc' and o.scope_id = p_growth_group_id))), '[]'::jsonb) trav
              from app.growth_group_memberships gm
              join app.people pe on pe.id = gm.person_id
              left join app.user_accounts ua on ua.person_id = gm.person_id and ua.status = 'active'
              left join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
                                                   and (cua.ended_at is null or cua.ended_at > now())
             where gm.growth_group_id = p_growth_group_id and gm.role_type in ('participant', 'host') and gm.ended_at is null and gm.status = 'active'
               and (v_master or (gm.person_id is distinct from v_eu
                    and coalesce(private.v39_nivel_usuario(v_ch, gm.person_id), '') not in ('master','pastor')))
               and not exists (select 1 from app.growth_group_memberships l where l.growth_group_id = p_growth_group_id and l.person_id = gm.person_id
                                  and l.role_type in ('leader', 'co_leader', 'supervisor') and l.ended_at is null and l.status = 'active')
             order by gm.person_id, cua.id nulls last) x), '[]'::jsonb));
end $f$;

-- Ganha o prazo opcional; a chamada de hoje (5 parâmetros) continua valendo
drop function if exists app.v39_gc_member_access_set(uuid, uuid, text, text, text);
create or replace function app.v39_gc_member_access_set(p_growth_group_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text, p_valid_until timestamptz default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_actor uuid := app.current_user_account_id(); v_ch uuid; v_perm app.permissions%rowtype; v_cua uuid; v_id uuid;
  v_reason text := nullif(btrim(p_reason), ''); v_master boolean;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  select church_id into v_ch from app.growth_groups where id = p_growth_group_id;
  v_master := v_ch is not null and private.v39_gc_libera_acessos(p_growth_group_id);
  if v_ch is null or not (v_master or private.v39_gc_lider_delega(p_growth_group_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para liberar acessos neste GC');
  end if;
  if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
  if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if p_valid_until is not null and p_valid_until <= now() then perform app.raise_domain_error('DATE_INVALID', 'O prazo precisa ser no futuro'); end if;
  select * into v_perm from app.permissions where code = p_permission_code and module_code = 'gcs' and is_active;
  if v_perm.id is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Permissao do GC invalida'); end if;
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

  if not v_master then
    if p_mode = 'bloquear' then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master bloqueia'); end if;
    if not exists (select 1 from app.gc_delegation_settings s where s.church_id = v_ch and s.permission_id = v_perm.id and s.enabled)
       or not v_perm.leader_can_delegate then
      perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'O master nao liberou esta funcao para os lideres');
    end if;
    if not private.v39_gc_pode(p_growth_group_id, v_perm.code) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Voce so pode liberar o que voce mesmo pode fazer');
    end if;
    if coalesce(private.v39_nivel_usuario(v_ch, p_person_id), '') in ('master', 'pastor') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera o acesso desta pessoa');
    end if;
    if exists (select 1 from app.user_permission_overrides o
                where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.effect = 'deny' and o.revoked_at is null
                  and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                  and (o.scope_type in ('global','church') or (o.scope_type = 'gc' and o.scope_id = p_growth_group_id))) then
      perform app.raise_domain_error('BLOCKED_BY_MASTER', 'Esta funcao foi bloqueada pelo master para esta pessoa');
    end if;
    if p_mode = 'liberar' and not private.v39_modulo_do_nivel(v_ch, v_cua, 'gcs') and not exists (
         select 1 from app.user_permission_overrides o join app.permissions pv on pv.id = o.permission_id and pv.code = 'gcs.view'
          where o.church_user_access_id = v_cua and o.effect = 'allow' and o.revoked_at is null
            and (o.valid_until is null or o.valid_until > now()) and o.scope_type = 'gc' and o.scope_id = p_growth_group_id) then
      perform app.raise_domain_error('PERSON_WITHOUT_GC', 'O nivel desta pessoa nao abre o GC. Peca ao master');
    end if;
    -- liberação feita pelo master fica como está
    if exists (select 1 from app.user_permission_overrides o
                where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.scope_type = 'gc' and o.scope_id = p_growth_group_id
                  and o.effect = 'allow' and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())
                  and not exists (select 1 from app.gc_delegation_grants d where d.override_id = o.id)) then
      if p_mode = 'padrao' then perform app.raise_domain_error('PERMISSION_DENIED', 'Esta liberacao foi feita pelo master'); end if;
      return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
    end if;
  end if;

  update app.user_permission_overrides o
     set revoked_at = now(), revoked_by_user_account_id = v_actor, revocation_reason = v_reason
   where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.scope_type = 'gc' and o.scope_id = p_growth_group_id and o.revoked_at is null;
  if p_mode <> 'padrao' then
    insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, valid_until, granted_by_user_account_id)
    values (v_cua, v_perm.id, case p_mode when 'liberar' then 'allow' else 'deny' end, 'gc', p_growth_group_id, v_reason, now(), p_valid_until, v_actor)
    returning id into v_id;
    if not v_master then
      insert into app.gc_delegation_grants (override_id, church_id, growth_group_id, person_id) values (v_id, v_ch, p_growth_group_id, p_person_id);
    end if;
  end if;
  return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
end $f$;

-- Revisão do Master: o que os líderes liberaram
create or replace function app.v39_gc_delegations_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve as liberacoes');
  end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.quando desc) from (
    select d.growth_group_id "gcId", g.name gc, d.person_id "pessoaId", coalesce(pe.preferred_name, pe.full_name) pessoa,
           p.code permissao, p.name "permissaoNome", coalesce(qp.preferred_name, qp.full_name) "liberadoPor",
           o.valid_from quando, o.valid_until "valeAte", o.justification motivo,
           case when o.revoked_at is not null then 'encerrada' when o.valid_until <= now() then 'vencida' else 'ativa' end situacao,
           o.revocation_reason "motivoFim",
           exists (select 1 from app.growth_group_memberships l where l.growth_group_id = d.growth_group_id and l.person_id = qu.person_id
                      and l.role_type in ('leader','co_leader') and l.ended_at is null and l.status = 'active') "quemLiberouAindaLidera"
      from app.gc_delegation_grants d
      join app.user_permission_overrides o on o.id = d.override_id
      join app.permissions p on p.id = o.permission_id
      join app.growth_groups g on g.id = d.growth_group_id
      join app.people pe on pe.id = d.person_id
      join app.user_accounts qu on qu.id = o.granted_by_user_account_id
      left join app.people qp on qp.id = qu.person_id
     where d.church_id = p_church_id
     order by o.valid_from desc limit 200) x), '[]'::jsonb);
end $f$;

-- Saiu do GC: a liberação dada ali é encerrada (o bloqueio permanece). Nada é apagado.
create or replace function private.v39_gc_encerra_liberacoes()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if old.status = 'active' and old.ended_at is null and not exists (
       select 1 from app.growth_group_memberships m
        where m.growth_group_id = old.growth_group_id and m.person_id = old.person_id and m.status = 'active' and m.ended_at is null) then
    update app.user_permission_overrides o
       set revoked_at = now(), revoked_by_user_account_id = coalesce(app.current_user_account_id(), o.granted_by_user_account_id),
           revocation_reason = 'Saiu do GC'
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where o.church_user_access_id = cua.id and ua.person_id = old.person_id
       and o.scope_type = 'gc' and o.scope_id = old.growth_group_id and o.effect = 'allow' and o.revoked_at is null;
  end if;
  return null;
end $f$;

drop trigger if exists trg_v39_gc_encerra_liberacoes on app.growth_group_memberships;
-- adiado para o fim da transação: trocar a equipe (encerra e recria o vínculo) não perde a liberação
create constraint trigger trg_v39_gc_encerra_liberacoes
  after update or delete on app.growth_group_memberships
  deferrable initially deferred
  for each row execute function private.v39_gc_encerra_liberacoes();

revoke all on function private.v39_gc_lider_delega(uuid), private.v39_gc_encerra_liberacoes() from public, anon, authenticated;
revoke all on function app.v39_gc_delegation_config_get(uuid), app.v39_gc_delegation_config_set(uuid,text,boolean,text),
  app.v39_gc_member_access_get(uuid), app.v39_gc_member_access_set(uuid,uuid,text,text,text,timestamptz),
  app.v39_gc_delegations_list(uuid) from public, anon;
grant execute on function app.v39_gc_delegation_config_get(uuid), app.v39_gc_delegation_config_set(uuid,text,boolean,text),
  app.v39_gc_member_access_get(uuid), app.v39_gc_member_access_set(uuid,uuid,text,text,text,timestamptz),
  app.v39_gc_delegations_list(uuid) to authenticated;

create function pg_temp.como(p uuid) returns void language plpgsql as $x$
declare u uuid := (select auth_user_id from app.user_accounts where id = p);
begin
  perform set_config('request.jwt.claim.sub', u::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
end $x$;
create function pg_temp.erro(q text) returns text language plpgsql as $x$
begin execute q; return 'SEM ERRO'; exception when others then return sqlerrm; end $x$;

do $t$
declare r record; v_dif int; v_n int; v_tot int; v_ch uuid; v_gc uuid; v_master uuid; v_lider uuid; v_lp uuid; v_part uuid; v_pp uuid; v_cua uuid;
  j jsonb; e text; ok text := '';
  q text; v_perm uuid;
begin
  -- 1) ninguém perde nem ganha acesso
  select count(*) into v_tot from t_antes;
  v_dif := 0;
  for r in select distinct acc, gc from t_antes loop
    perform pg_temp.como(r.acc);
    select v_dif + count(*) into v_dif from t_antes a where a.acc = r.acc and a.gc = r.gc and a.pode is distinct from private.v39_gc_pode(a.gc, a.code);
  end loop;
  if v_dif <> 0 then raise exception 'FALHOU: % acessos mudaram', v_dif; end if;
  select count(*) into v_n from app.user_permission_overrides o join t_ov t on t.id = o.id where o.revoked_at is distinct from t.revoked_at;
  if v_n <> 0 then raise exception 'FALHOU: liberacoes existentes alteradas'; end if;
  ok := ok || format('%s acessos conferidos sem diferenca; ', v_tot);

  -- cenário: um GC, um Master, um líder e um participante de nível comum (tudo desfeito no final)
  select g.church_id, g.id, ma.id into v_ch, v_gc, v_master
    from app.growth_groups g
    join lateral (select ua.id from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.church_id = g.church_id and c.status = 'active'
                   where ua.status = 'active' and private.v39_nivel_usuario(g.church_id, ua.person_id) = 'master' limit 1) ma on true
   where exists (select 1 from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
                   join app.church_user_access c on c.user_account_id = ua.id and c.church_id = g.church_id and c.status = 'active'
                  where m.growth_group_id = g.id and m.role_type = 'leader' and m.status = 'active' and m.ended_at is null
                    and coalesce(private.v39_nivel_usuario(g.church_id, ua.person_id),'') not in ('master','pastor')) limit 1;
  if v_gc is null then raise exception 'FALHOU: sem GC com lider para testar'; end if;
  select ua.id, ua.person_id into v_lider, v_lp from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_ch and c.status = 'active'
   where m.growth_group_id = v_gc and m.role_type = 'leader' and m.status = 'active' and m.ended_at is null
     and coalesce(private.v39_nivel_usuario(v_ch, ua.person_id),'') not in ('master','pastor') limit 1;
  select ua.id, ua.person_id, c.id into v_part, v_pp, v_cua from app.user_accounts ua
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_ch and c.status = 'active'
   where ua.status = 'active' and private.v39_modulo_do_nivel(v_ch, c.id, 'gcs')
     and coalesce(private.v39_nivel_usuario(v_ch, ua.person_id),'') not in ('master','pastor')
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = v_gc and m.person_id = ua.person_id and m.status = 'active' and m.ended_at is null)
     and not exists (select 1 from app.user_permission_overrides o where o.church_user_access_id = c.id and o.revoked_at is null) limit 1;
  if v_part is null then raise exception 'FALHOU: sem usuario para ser participante'; end if;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gc, v_pp, 'participant', 'active', current_date);
  select id into v_perm from app.permissions where code = 'gcs.attendance.manage';
  q := format('select app.v39_gc_member_access_set(%L,%L,%L,%L,%L)', v_gc, v_pp, 'gcs.attendance.manage', 'liberar', 'teste');

  -- 2) desligado: líder não libera
  perform pg_temp.como(v_lider);
  e := pg_temp.erro(q); if e = 'SEM ERRO' then raise exception 'FALHOU: lider liberou desligado'; end if;
  e := pg_temp.erro(format('select app.v39_gc_delegation_config_set(%L,%L,true,%L)', v_ch, 'gcs.attendance.manage', 'teste'));
  if e = 'SEM ERRO' then raise exception 'FALHOU: lider ligou a delegacao'; end if;
  ok := ok || 'desligado bloqueia; ';

  -- 3) Master liga; líder libera e a pessoa passa a poder
  perform pg_temp.como(v_master);
  perform app.v39_gc_delegation_config_set(v_ch, 'gcs.attendance.manage', true, 'teste');
  perform pg_temp.como(v_lider);
  if not private.v39_gc_pode(v_gc, 'gcs.attendance.manage') then raise exception 'FALHOU: lider nao pode a chamada'; end if;
  execute q;
  j := app.v39_gc_member_access_get(v_gc);
  if j->>'papel' <> 'lider' or jsonb_array_length(j->'permissoes') <> 1 then raise exception 'FALHOU: visao do lider %', j->'permissoes'; end if;
  perform pg_temp.como(v_part);
  if not private.v39_gc_pode(v_gc, 'gcs.attendance.manage') then raise exception 'FALHOU: participante nao recebeu'; end if;
  ok := ok || 'lider libera; ';

  -- 4) travas
  e := pg_temp.erro(q); if e = 'SEM ERRO' then raise exception 'FALHOU: participante repassou'; end if;
  perform pg_temp.como(v_lider);
  foreach e in array array['gcs.view','gcs.meetings.create'] loop
    if pg_temp.erro(format('select app.v39_gc_member_access_set(%L,%L,%L,%L,%L)', v_gc, v_pp, e, 'liberar', 'teste')) = 'SEM ERRO' then
      raise exception 'FALHOU: lider liberou % sem o master ligar', e; end if;
  end loop;
  if pg_temp.erro(format('select app.v39_gc_member_access_set(%L,%L,%L,%L,%L)', v_gc, v_pp, 'gcs.attendance.manage', 'bloquear', 'teste')) = 'SEM ERRO' then
    raise exception 'FALHOU: lider bloqueou'; end if;
  if pg_temp.erro(format('select app.v39_gc_member_access_set(%L,%L,%L,%L,%L)', v_gc, v_lp, 'gcs.attendance.manage', 'liberar', 'teste')) = 'SEM ERRO' then
    raise exception 'FALHOU: lider alterou o proprio'; end if;
  perform pg_temp.como(v_master);
  perform app.v39_gc_member_access_set(v_gc, v_pp, 'gcs.attendance.manage', 'bloquear', 'teste');
  perform pg_temp.como(v_lider);
  if pg_temp.erro(q) = 'SEM ERRO' then raise exception 'FALHOU: lider desfez bloqueio do master'; end if;
  perform pg_temp.como(v_master);
  perform app.v39_gc_member_access_set(v_gc, v_pp, 'gcs.attendance.manage', 'liberar', 'teste');
  perform pg_temp.como(v_lider);
  if pg_temp.erro(format('select app.v39_gc_member_access_set(%L,%L,%L,%L,%L)', v_gc, v_pp, 'gcs.attendance.manage', 'padrao', 'teste')) = 'SEM ERRO' then
    raise exception 'FALHOU: lider tirou liberacao do master'; end if;
  ok := ok || 'travas ok; ';

  -- 5) sair do GC encerra; trocar o vínculo na mesma transação não
  perform pg_temp.como(v_master);
  perform app.v39_gc_member_access_set(v_gc, v_pp, 'gcs.attendance.manage', 'padrao', 'teste');
  perform pg_temp.como(v_lider);
  execute q;
  update app.growth_group_memberships set status = 'ended', ended_at = current_date where growth_group_id = v_gc and person_id = v_pp and status = 'active';
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gc, v_pp, 'host', 'active', current_date);
  set constraints app.trg_v39_gc_encerra_liberacoes immediate;
  select count(*) into v_n from app.user_permission_overrides where church_user_access_id = v_cua and scope_id = v_gc and revoked_at is null;
  if v_n <> 1 then raise exception 'FALHOU: troca de vinculo perdeu a liberacao (%)', v_n; end if;
  update app.growth_group_memberships set status = 'ended', ended_at = current_date where growth_group_id = v_gc and person_id = v_pp and status = 'active';
  select count(*) into v_n from app.user_permission_overrides where church_user_access_id = v_cua and scope_id = v_gc and revoked_at is null;
  if v_n <> 0 then raise exception 'FALHOU: saida nao encerrou'; end if;
  ok := ok || 'saida encerra; ';

  -- 6) revisão do Master e permissões de chamada das funções
  perform pg_temp.como(v_lider);
  if pg_temp.erro(format('select app.v39_gc_delegations_list(%L)', v_ch)) = 'SEM ERRO' then raise exception 'FALHOU: lider viu a revisao'; end if;
  perform pg_temp.como(v_master);
  j := app.v39_gc_delegations_list(v_ch);
  if jsonb_array_length(j) < 1 then raise exception 'FALHOU: revisao vazia'; end if;
  if has_function_privilege('anon', 'app.v39_gc_member_access_set(uuid,uuid,text,text,text,timestamptz)', 'execute')
     or has_table_privilege('authenticated', 'app.gc_delegation_settings', 'select') then raise exception 'FALHOU: privilegio aberto'; end if;
  ok := ok || 'revisao e privilegios ok';

  raise exception 'TESTE DELEG_GC_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
