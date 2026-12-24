-- DELEG_MIN_1: o líder e o auxiliar do ministério liberam funções à própria equipe.
-- Nasce DESLIGADO em todas as igrejas: sem linha ligada, só o Master libera (como hoje).
-- Não altera liberações existentes. Só a liberação feita por líder termina quando a pessoa sai da equipe.

create table if not exists app.min_delegation_settings (
  church_id uuid not null references app.churches(id),
  permission_id uuid not null references app.permissions(id),
  enabled boolean not null,
  reason text not null,
  updated_at timestamptz not null default now(),
  updated_by_user_account_id uuid not null references app.user_accounts(id),
  primary key (church_id, permission_id));

create table if not exists app.min_delegation_history (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  permission_id uuid not null references app.permissions(id),
  enabled boolean not null,
  reason text not null,
  changed_at timestamptz not null default now(),
  changed_by_user_account_id uuid not null references app.user_accounts(id));

create table if not exists app.min_delegation_grants (
  override_id uuid primary key references app.user_permission_overrides(id),
  church_id uuid not null references app.churches(id),
  ministry_id uuid not null references app.ministries(id),
  person_id uuid not null references app.people(id),
  created_at timestamptz not null default now());

create index if not exists min_delegation_grants_equipe_ix on app.min_delegation_grants (ministry_id, person_id);
create index if not exists min_delegation_grants_igreja_ix on app.min_delegation_grants (church_id);

alter table app.min_delegation_settings enable row level security;
alter table app.min_delegation_history enable row level security;
alter table app.min_delegation_grants enable row level security;
revoke all on app.min_delegation_settings, app.min_delegation_history, app.min_delegation_grants from anon, authenticated;

-- Lista delegável (essa marca só é lida pelas regras de delegação)
update app.permissions set leader_can_delegate = true
 where code in ('ministries.schedules.manage', 'ministries.events.manage', 'ministries.functions.manage', 'kids.graduate');

-- Líder ou auxiliar (cadastro ou equipe) deste ministério. Coordenador não libera.
create or replace function private.v39_min_lidera(p_church_id uuid, p_ministry_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select exists (select 1 from app.ministries m
     join app.user_accounts ua on ua.id = app.current_user_account_id() and ua.status = 'active'
    where m.id = p_ministry_id and m.church_id = p_church_id and m.status in ('planned','active','inactive')
      and private.has_active_church_access(p_church_id)
      and (ua.person_id in (m.leader_person_id, m.assistant_person_id)
           or exists (select 1 from app.ministry_memberships mm where mm.ministry_id = m.id and mm.person_id = ua.person_id
                         and mm.status = 'active' and mm.membership_type in ('leader','assistant'))))
$f$;

-- É voluntário da equipe (quem pode receber): está ativo e não é líder, auxiliar nem coordenador
create or replace function private.v39_min_voluntario(p_ministry_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  select exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person_id and mm.status = 'active')
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person_id
                        and mm.status = 'active' and mm.membership_type in ('leader','assistant','coordinator'))
     and not exists (select 1 from app.ministries m where m.id = p_ministry_id and p_person_id in (m.leader_person_id, m.assistant_person_id))
$f$;

create or replace function app.v39_min_delegation_config_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve a delegacao');
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description,
            'modulo', p.module_code, 'sensivel', p.sensitivity, 'ligado', coalesce(s.enabled, false)) order by p.module_code desc, p.name)
    from app.permissions p
    left join app.min_delegation_settings s on s.permission_id = p.id and s.church_id = p_church_id
   where p.module_code in ('ministries','kids') and p.is_active and p.leader_can_delegate), '[]'::jsonb);
end $f$;

create or replace function app.v39_min_delegation_config_set(p_church_id uuid, p_permission_code text, p_enabled boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_actor uuid := app.current_user_account_id(); v_pid uuid; v_reason text := nullif(btrim(p_reason), '');
begin
  if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera a delegacao');
  end if;
  if p_enabled is null then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
  if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select id into v_pid from app.permissions where code = p_permission_code and module_code in ('ministries','kids') and is_active and leader_can_delegate;
  if v_pid is null then perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'Esta funcao nao pode ser delegada'); end if;
  insert into app.min_delegation_settings (church_id, permission_id, enabled, reason, updated_by_user_account_id)
  values (p_church_id, v_pid, p_enabled, v_reason, v_actor)
  on conflict (church_id, permission_id) do update
     set enabled = excluded.enabled, reason = excluded.reason, updated_at = now(), updated_by_user_account_id = v_actor;
  insert into app.min_delegation_history (church_id, permission_id, enabled, reason, changed_by_user_account_id)
  values (p_church_id, v_pid, p_enabled, v_reason, v_actor);
  return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'ligado', p_enabled);
end $f$;

-- Equipes em que a pessoa logada pode liberar (para a tela "Acesso da equipe")
create or replace function app.v39_min_delegation_teams(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_church_access(p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if not exists (select 1 from app.min_delegation_settings s where s.church_id = p_church_id and s.enabled) then
    return '[]'::jsonb;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name, 'tipo', m.kind) order by m.name)
    from app.ministries m where m.church_id = p_church_id and private.v39_min_lidera(p_church_id, m.id)), '[]'::jsonb);
end $f$;

-- Para o Master, a mesma saída de antes (mais "papel" e "travadas"); o líder vê só o que pode delegar
create or replace function app.v39_min_member_access_get(p_church_id uuid, p_ministry_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_master boolean; v_eu uuid; v_codes text[]; v_funcoes jsonb; v_kind text;
begin
  v_master := app.current_user_account_id() is not null and private.has_active_profile_in_church(p_church_id, array['master']);
  if app.current_user_account_id() is null or not (v_master or (private.v39_min_lidera(p_church_id, p_ministry_id)
       and exists (select 1 from app.min_delegation_settings s where s.church_id = p_church_id and s.enabled))) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para ver os acessos da equipe');
  end if;
  select kind into v_kind from app.ministries where id = p_ministry_id and church_id = p_church_id;
  if v_kind is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  if v_master then
    v_funcoes := app.v39_min_role_defaults_get(p_church_id)->'funcoes';
    select array_agg(f->>'code') into v_codes from jsonb_array_elements(v_funcoes) f;
  else
    select person_id into v_eu from app.user_accounts where id = app.current_user_account_id();
    select coalesce(array_agg(p.code), '{}'),
           coalesce(jsonb_agg(jsonb_build_object('code', p.code, 'nome', p.name, 'descricao', p.description, 'modulo', p.module_code,
              'lider', private.v39_min_padrao(p_church_id, 'lider', p.id), 'voluntario', private.v39_min_padrao(p_church_id, 'voluntario', p.id))
              order by p.module_code desc, p.name), '[]'::jsonb)
      into v_codes, v_funcoes
      from app.min_delegation_settings s join app.permissions p on p.id = s.permission_id
     where s.church_id = p_church_id and s.enabled and p.is_active and p.leader_can_delegate
       and (p.module_code = 'ministries' or (p.module_code = 'kids' and v_kind = 'kids'))
       and private.v39_min_pode(p_church_id, p_ministry_id, p.code);
  end if;
  return jsonb_build_object(
    'papel', case when v_master then 'master' else 'lider' end,
    'funcoes', v_funcoes,
    'pessoas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.pid, 'nome', x.nome, 'papel', x.papel, 'temAcesso', x.cua is not null,
          'excecoes', x.exc, 'travadas', x.trav) order by x.nome)
      from (select distinct on (t.pid) t.pid, coalesce(pe.preferred_name, pe.full_name) nome, t.papel, cua.id cua,
                   coalesce((select jsonb_object_agg(p2.code, o.effect) from app.user_permission_overrides o join app.permissions p2 on p2.id = o.permission_id
                              where o.church_user_access_id = cua.id and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id
                                and p2.code = any (v_codes)
                                and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())), '{}'::jsonb) exc,
                   coalesce((select jsonb_agg(distinct p3.code) from app.user_permission_overrides o join app.permissions p3 on p3.id = o.permission_id
                              where o.church_user_access_id = cua.id and o.effect = 'deny' and p3.code = any (v_codes)
                                and o.revoked_at is null and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                                and (o.scope_type in ('global','church') or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))), '[]'::jsonb) trav
              from (select m.leader_person_id pid, 'lider' papel, 0 o from app.ministries m where m.id = p_ministry_id and m.leader_person_id is not null
                    union all select m.assistant_person_id, 'lider', 0 from app.ministries m where m.id = p_ministry_id and m.assistant_person_id is not null
                    union all select mm.person_id, case when mm.membership_type in ('leader','assistant','coordinator') then 'lider' else 'voluntario' end, 1
                      from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.church_id = p_church_id and mm.status = 'active') t
              join app.people pe on pe.id = t.pid
              left join app.user_accounts ua on ua.person_id = t.pid and ua.status = 'active'
              left join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
                                                   and (cua.ended_at is null or cua.ended_at > now())
             where v_master or (t.pid is distinct from v_eu and private.v39_min_voluntario(p_ministry_id, t.pid)
                                and coalesce(private.v39_nivel_usuario(p_church_id, t.pid), '') not in ('master','pastor'))
             order by t.pid, t.o, cua.id nulls last) x), '[]'::jsonb));
end $f$;

-- Ganha o prazo opcional; a chamada de hoje (6 parâmetros) continua valendo
drop function if exists app.v39_min_member_access_set(uuid, uuid, uuid, text, text, text);
create or replace function app.v39_min_member_access_set(p_church_id uuid, p_ministry_id uuid, p_person_id uuid, p_permission_code text, p_mode text, p_reason text, p_valid_until timestamptz default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_actor uuid := app.current_user_account_id(); v_perm app.permissions%rowtype; v_cua uuid; v_id uuid;
  v_reason text := nullif(btrim(p_reason), ''); v_master boolean; v_kind text;
begin
  v_master := v_actor is not null and private.has_active_profile_in_church(p_church_id, array['master']);
  if v_actor is null or not (v_master or private.v39_min_lidera(p_church_id, p_ministry_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para liberar acessos neste ministerio');
  end if;
  if p_mode is null or p_mode not in ('padrao', 'liberar', 'bloquear') then perform app.raise_domain_error('MODE_INVALID', 'Opcao invalida'); end if;
  if v_reason is null or length(v_reason) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if p_valid_until is not null and p_valid_until <= now() then perform app.raise_domain_error('DATE_INVALID', 'O prazo precisa ser no futuro'); end if;
  select kind into v_kind from app.ministries where id = p_ministry_id and church_id = p_church_id;
  if v_kind is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
  select p.* into v_perm from app.permissions p where p.code = p_permission_code and p.is_active
     and exists (select 1 from app.min_role_defaults d where d.church_id is null and d.permission_id = p.id);
  if v_perm.id is null then perform app.raise_domain_error('PERMISSION_INVALID', 'Funcao do ministerio invalida'); end if;
  if not exists (select 1 from app.ministries m where m.id = p_ministry_id and p_person_id in (m.leader_person_id, m.assistant_person_id))
     and not exists (select 1 from app.ministry_memberships mm where mm.ministry_id = p_ministry_id and mm.person_id = p_person_id and mm.status = 'active') then
    perform app.raise_domain_error('PERSON_NOT_IN_MINISTRY', 'A pessoa nao esta na equipe deste ministerio');
  end if;
  if exists (select 1 from app.user_accounts where id = v_actor and person_id = p_person_id) then
    perform app.raise_domain_error('SELF_CHANGE_DENIED', 'Nao e possivel alterar o proprio acesso');
  end if;
  select cua.id into v_cua from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
   where ua.person_id = p_person_id and ua.status = 'active' order by cua.created_at desc limit 1;
  if v_cua is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'A pessoa ainda nao tem acesso ao app'); end if;

  if not v_master then
    if p_mode = 'bloquear' then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master bloqueia'); end if;
    if not v_perm.leader_can_delegate
       or not exists (select 1 from app.min_delegation_settings s where s.church_id = p_church_id and s.permission_id = v_perm.id and s.enabled)
       or (v_perm.module_code = 'kids' and v_kind <> 'kids') then
      perform app.raise_domain_error('PERMISSION_NOT_DELEGABLE', 'O master nao liberou esta funcao para os lideres');
    end if;
    if not private.v39_min_pode(p_church_id, p_ministry_id, v_perm.code) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Voce so pode liberar o que voce mesmo pode fazer');
    end if;
    if not private.v39_min_voluntario(p_ministry_id, p_person_id) then
      perform app.raise_domain_error('PERSON_IS_LEADER', 'A lideranca do ministerio segue o padrao da lideranca');
    end if;
    if coalesce(private.v39_nivel_usuario(p_church_id, p_person_id), '') in ('master', 'pastor') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master altera o acesso desta pessoa');
    end if;
    if exists (select 1 from app.user_permission_overrides o
                where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.effect = 'deny' and o.revoked_at is null
                  and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
                  and (o.scope_type in ('global','church') or (o.scope_type = 'specific_record' and o.scope_id = p_ministry_id))) then
      perform app.raise_domain_error('BLOCKED_BY_MASTER', 'Esta funcao foi bloqueada pelo master para esta pessoa');
    end if;
    if p_mode = 'liberar' and not private.v39_modulo_do_nivel(p_church_id, v_cua, v_perm.module_code) then
      perform app.raise_domain_error('PERSON_WITHOUT_MODULE', 'O nivel desta pessoa nao abre este modulo. Peca ao master');
    end if;
    -- liberação feita pelo master fica como está
    if exists (select 1 from app.user_permission_overrides o
                where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id
                  and o.effect = 'allow' and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())
                  and not exists (select 1 from app.min_delegation_grants d where d.override_id = o.id)) then
      if p_mode = 'padrao' then perform app.raise_domain_error('PERMISSION_DENIED', 'Esta liberacao foi feita pelo master'); end if;
      return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
    end if;
  end if;

  update app.user_permission_overrides o
     set revoked_at = now(), revoked_by_user_account_id = v_actor, revocation_reason = v_reason
   where o.church_user_access_id = v_cua and o.permission_id = v_perm.id and o.scope_type = 'specific_record' and o.scope_id = p_ministry_id and o.revoked_at is null;
  if p_mode <> 'padrao' then
    insert into app.user_permission_overrides (church_user_access_id, permission_id, effect, scope_type, scope_id, justification, valid_from, valid_until, granted_by_user_account_id)
    values (v_cua, v_perm.id, case p_mode when 'liberar' then 'allow' else 'deny' end, 'specific_record', p_ministry_id, v_reason, now(), p_valid_until, v_actor)
    returning id into v_id;
    if not v_master then
      insert into app.min_delegation_grants (override_id, church_id, ministry_id, person_id) values (v_id, p_church_id, p_ministry_id, p_person_id);
    end if;
  end if;
  return jsonb_build_object('ok', true, 'permissao', p_permission_code, 'modo', p_mode);
end $f$;

-- Revisão do Master: o que os líderes de ministério liberaram
create or replace function app.v39_min_delegations_list(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente o master ve as liberacoes');
  end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.quando desc) from (
    select d.ministry_id "ministerioId", m.name ministerio, d.person_id "pessoaId", coalesce(pe.preferred_name, pe.full_name) pessoa,
           p.code permissao, p.name "permissaoNome", coalesce(qp.preferred_name, qp.full_name) "liberadoPor",
           o.valid_from quando, o.valid_until "valeAte", o.justification motivo,
           case when o.revoked_at is not null then 'encerrada' when o.valid_until <= now() then 'vencida' else 'ativa' end situacao,
           o.revocation_reason "motivoFim",
           (qu.person_id in (m.leader_person_id, m.assistant_person_id)
             or exists (select 1 from app.ministry_memberships l where l.ministry_id = d.ministry_id and l.person_id = qu.person_id
                           and l.membership_type in ('leader','assistant') and l.status = 'active')) is true "quemLiberouAindaLidera"
      from app.min_delegation_grants d
      join app.user_permission_overrides o on o.id = d.override_id
      join app.permissions p on p.id = o.permission_id
      join app.ministries m on m.id = d.ministry_id
      join app.people pe on pe.id = d.person_id
      join app.user_accounts qu on qu.id = o.granted_by_user_account_id
      left join app.people qp on qp.id = qu.person_id
     where d.church_id = p_church_id
     order by o.valid_from desc limit 200) x), '[]'::jsonb);
end $f$;

-- Saiu ou foi pausada na equipe: encerra só o que líder liberou. Nada é apagado.
create or replace function private.v39_min_encerra_liberacoes()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
begin
  if old.status = 'active' and not exists (
       select 1 from app.ministry_memberships m where m.ministry_id = old.ministry_id and m.person_id = old.person_id and m.status = 'active') then
    update app.user_permission_overrides o
       set revoked_at = now(), revoked_by_user_account_id = coalesce(app.current_user_account_id(), o.granted_by_user_account_id),
           revocation_reason = 'Saiu da equipe'
      from app.min_delegation_grants d
     where d.override_id = o.id and d.ministry_id = old.ministry_id and d.person_id = old.person_id and o.revoked_at is null;
  end if;
  return null;
end $f$;

drop trigger if exists trg_v39_min_encerra_liberacoes on app.ministry_memberships;
-- adiado para o fim da transação: trocar o vínculo (encerra e recria) não perde a liberação
create constraint trigger trg_v39_min_encerra_liberacoes
  after update or delete on app.ministry_memberships
  deferrable initially deferred
  for each row execute function private.v39_min_encerra_liberacoes();

revoke all on function private.v39_min_lidera(uuid,uuid), private.v39_min_voluntario(uuid,uuid), private.v39_min_encerra_liberacoes() from public, anon, authenticated;
revoke all on function app.v39_min_delegation_config_get(uuid), app.v39_min_delegation_config_set(uuid,text,boolean,text), app.v39_min_delegation_teams(uuid),
  app.v39_min_member_access_get(uuid,uuid), app.v39_min_member_access_set(uuid,uuid,uuid,text,text,text,timestamptz),
  app.v39_min_delegations_list(uuid) from public, anon;
grant execute on function app.v39_min_delegation_config_get(uuid), app.v39_min_delegation_config_set(uuid,text,boolean,text), app.v39_min_delegation_teams(uuid),
  app.v39_min_member_access_get(uuid,uuid), app.v39_min_member_access_set(uuid,uuid,uuid,text,text,text,timestamptz),
  app.v39_min_delegations_list(uuid) to authenticated;
