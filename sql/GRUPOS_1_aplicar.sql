-- GRUPOS_1_aplicar: grupos de envio salvos no Mensagens (por nível na igreja ou pessoas escolhidas) e o público Grupo
-- nos comunicados e nas mensagens de culto/evento. Corpo idêntico ao do teste. Rode só depois do GRUPOS_1_teste_rollback passar.
begin;
do $a$
begin
  if to_regprocedure('app.atend_broadcast_pause(uuid,uuid)') is null then raise exception 'GRUPOS_1: falta o AGENDA_1'; end if;
  if to_regclass('app.msg_groups') is not null then raise exception 'GRUPOS_1 já está aplicado'; end if;
end $a$;
-- ===== GRUPOS_1 (corpo) =====
-- Grupos de envio salvos no módulo Mensagens. Dois tipos:
--   niveis : pelo nível na igreja (o do usuário; sem usuário, o nível gravado na pessoa; "_sem" = sem nível). Calculado na hora do envio.
--   pessoas: pessoas escolhidas à mão (1 a 500).
-- Comunicados e mensagens de evento ganham o público 'group' (audience_ref = grupo).
-- Nada é apagado: grupo é inativado com motivo; histórico em app.msg_group_history.
create table app.msg_groups (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  name text not null check (length(btrim(name)) between 1 and 80),
  kind text not null check (kind in ('niveis','pessoas')),
  levels text[],
  include_visitors boolean not null default false,
  people uuid[],
  status text not null default 'active' check (status in ('active','inactive')),
  inactivated_at timestamptz, inactive_reason text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id),
  check ((kind = 'niveis') = (levels is not null and cardinality(levels) >= 1)),
  check ((kind = 'pessoas') = (people is not null and cardinality(people) between 1 and 500)),
  check ((status = 'inactive') = (inactivated_at is not null and inactive_reason is not null))
);
create unique index msg_groups_nome_uq on app.msg_groups (church_id, lower(btrim(name))) where status = 'active';
create table app.msg_group_history (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  group_id uuid not null references app.msg_groups(id),
  action text not null check (action in ('created','updated','inactivated')),
  reason text, metadata jsonb not null default '{}'::jsonb,
  performed_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now()
);
create index msg_group_history_grupo_ix on app.msg_group_history (group_id, created_at);
alter table app.msg_groups enable row level security;
alter table app.msg_group_history enable row level security;
revoke all on app.msg_groups, app.msg_group_history from public, anon, authenticated;

-- níveis aceitos num grupo (códigos do banco + "_sem")
create function private.msg_niveis(p_church_id uuid) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', x.code, 'nome', x.nome) order by x.ord desc, x.nome), '[]'::jsonb)
    from (select ap.code, ap.name nome, case when ap.code = 'master' then 99 else ap.level_order end ord
            from app.access_profiles ap where ap.code = 'master' or ap.code in (select distinct lm.level_code from app.level_modules lm)
          union all select '_sem', 'Sem nível', -1) x
$f$;

-- quem está no grupo (pela regra salva), na hora em que é chamado
create function private.msg_group_spec_people(p_church_id uuid, p_kind text, p_levels text[], p_vis boolean, p_people uuid[]) returns setof uuid
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select cp.person_id
    from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = p_church_id and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null
     and cp.status not in ('closed','transferred','inactive')
     and case p_kind
           when 'pessoas' then cp.person_id = any(p_people)
           when 'niveis' then (p_vis or cp.status <> 'visiting')
                and coalesce(private.v39_nivel_usuario(p_church_id, cp.person_id), cp.level_code, '_sem') = any(p_levels)
           else false end
$f$;
create function private.msg_group_people(p_church_id uuid, p_group_id uuid) returns setof uuid
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select x from app.msg_groups g, private.msg_group_spec_people(g.church_id, g.kind, g.levels, g.include_visitors, g.people) x
   where g.id = p_group_id and g.church_id = p_church_id and g.status = 'active'
$f$;
revoke all on function private.msg_niveis(uuid), private.msg_group_spec_people(uuid,text,text[],boolean,uuid[]), private.msg_group_people(uuid,uuid) from public, anon, authenticated;

-- lê e confere a regra vinda da tela
create function private.msg_group_spec(p_church_id uuid, p jsonb, out o_kind text, out o_levels text[], out o_vis boolean, out o_people uuid[])
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  begin
    o_kind := p ->> 'tipo'; o_vis := coalesce((p ->> 'incluirVisitantes')::boolean, false);
    if o_kind = 'niveis' then
      o_levels := nullif(array(select distinct x from jsonb_array_elements_text(case when jsonb_typeof(p -> 'niveis') = 'array' then p -> 'niveis' else '[]'::jsonb end) x), '{}'::text[]);
      if o_levels is null then perform app.raise_domain_error('GROUP_INVALID', 'Escolha pelo menos um nivel'); end if;
      if exists (select 1 from unnest(o_levels) x where not exists (select 1 from jsonb_array_elements(private.msg_niveis(p_church_id)) n where n ->> 'codigo' = x)) then
        perform app.raise_domain_error('GROUP_INVALID', 'Nivel invalido'); end if;
      o_people := null;
    elsif o_kind = 'pessoas' then
      o_people := private.atend_people_arr(p -> 'pessoas'); o_levels := null; o_vis := false;
      if o_people is null or cardinality(o_people) not between 1 and 500 then
        perform app.raise_domain_error('PEOPLE_INVALID', 'Escolha de 1 a 500 pessoas'); end if;
      if exists (select 1 from unnest(o_people) x where not exists (
                   select 1 from app.church_people cp where cp.person_id = x and cp.church_id = p_church_id and cp.ended_at is null)) then
        perform app.raise_domain_error('PEOPLE_INVALID', 'Pessoa fora desta igreja'); end if;
    else
      perform app.raise_domain_error('GROUP_INVALID', 'Tipo de grupo invalido');
    end if;
  end $f$;
revoke all on function private.msg_group_spec(uuid, jsonb) from public, anon, authenticated;

create function private.msg_group_json(g app.msg_groups) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select jsonb_build_object('id', g.id, 'nome', g.name, 'tipo', g.kind, 'niveis', to_jsonb(g.levels), 'incluirVisitantes', g.include_visitors,
    'pessoas', (select jsonb_agg(jsonb_build_object('id', pp.id, 'nome', pp.full_name) order by pp.full_name) from app.people pp where pp.id = any(g.people)),
    'status', g.status, 'inativadoEm', g.inactivated_at, 'motivo', g.inactive_reason, 'atualizadoEm', g.updated_at,
    'qtd', (select count(*) from private.msg_group_people(g.church_id, g.id)))
$f$;
revoke all on function private.msg_group_json(app.msg_groups) from public, anon, authenticated;

-- lista: quem administra o Mensagens ou cria eventos (para escolher o grupo na mensagem do evento)
create function app.msg_groups_list(p_church_id uuid, p_inativos boolean default false) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := app.current_user_account_id();
  begin
    if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false)
       or not (coalesce(private.v39_pode(p_church_id, 'atend.manage'), false) or coalesce(private.v39_pode(p_church_id, 'worship.create'), false)) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao: atend.manage'); end if;
    return jsonb_build_object(
      'grupos', coalesce((select jsonb_agg(private.msg_group_json(g) order by g.status, lower(g.name)) from app.msg_groups g
                           where g.church_id = p_church_id and (p_inativos or g.status = 'active')), '[]'::jsonb),
      'niveis', private.msg_niveis(p_church_id),
      'podeEditar', coalesce(private.v39_pode(p_church_id, 'atend.manage'), false));
  end $f$;

-- prévia antes de salvar: quantas pessoas e quantas têm WhatsApp
create function app.msg_group_preview(p_church_id uuid, p jsonb) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s record; v jsonb;
  begin
    select * into s from private.msg_group_spec(p_church_id, p);
    with g as (select x.pid, f.digits, f.allowed from private.msg_group_spec_people(p_church_id, s.o_kind, s.o_levels, s.o_vis, s.o_people) x(pid)
                 left join lateral private.atend_person_phone(x.pid) f on true)
    select jsonb_build_object('pessoas', count(*), 'comWhatsApp', count(*) filter (where g.digits is not null and coalesce(g.allowed, true)),
             'nomes', coalesce((select jsonb_agg(z.full_name order by z.full_name) from (select pp.full_name from g g2 join app.people pp on pp.id = g2.pid order by pp.full_name limit 60) z), '[]'::jsonb))
      into v from g;
    return v;
  end $f$;

create function app.msg_group_save(p_church_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); s record; g app.msg_groups; v_id uuid := nullif(p ->> 'id', '')::uuid;
          v_nome text := btrim(coalesce(p ->> 'nome', ''));
  begin
    if length(v_nome) not between 1 and 80 then perform app.raise_domain_error('GROUP_INVALID', 'Nome do grupo de 1 a 80 letras'); end if;
    select * into s from private.msg_group_spec(p_church_id, p);
    if exists (select 1 from app.msg_groups x where x.church_id = p_church_id and x.status = 'active' and lower(btrim(x.name)) = lower(v_nome) and x.id is distinct from v_id) then
      perform app.raise_domain_error('GROUP_DUPLICATE', 'Ja existe um grupo com esse nome'); end if;
    if v_id is null then
      insert into app.msg_groups (church_id, name, kind, levels, include_visitors, people, created_by_user_account_id, updated_by_user_account_id)
      values (p_church_id, v_nome, s.o_kind, s.o_levels, s.o_vis, s.o_people, v_me, v_me) returning * into g;
      insert into app.msg_group_history (church_id, group_id, action, metadata, performed_by_user_account_id)
      values (p_church_id, g.id, 'created', jsonb_build_object('tipo', g.kind, 'niveis', to_jsonb(g.levels), 'pessoas', cardinality(g.people)), v_me);
    else
      select * into g from app.msg_groups where id = v_id and church_id = p_church_id for update;
      if not found or g.status <> 'active' then perform app.raise_domain_error('NOT_FOUND', 'Grupo nao encontrado'); end if;
      insert into app.msg_group_history (church_id, group_id, action, metadata, performed_by_user_account_id)
      values (p_church_id, g.id, 'updated', jsonb_build_object('antes', jsonb_build_object('nome', g.name, 'tipo', g.kind, 'niveis', to_jsonb(g.levels),
              'incluirVisitantes', g.include_visitors, 'pessoas', to_jsonb(g.people))), v_me);
      update app.msg_groups set name = v_nome, kind = s.o_kind, levels = s.o_levels, include_visitors = s.o_vis, people = s.o_people,
             updated_at = now(), updated_by_user_account_id = v_me where id = g.id returning * into g;
    end if;
    return private.msg_group_json(g);
  end $f$;

create function app.msg_group_inactivate(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); g app.msg_groups; v_uso integer;
  begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into g from app.msg_groups where id = p_id and church_id = p_church_id for update;
    if not found or g.status <> 'active' then perform app.raise_domain_error('NOT_FOUND', 'Grupo nao encontrado'); end if;
    select count(*) into v_uso from app.atend_broadcasts b where b.church_id = p_church_id and b.audience = 'group' and b.audience_ref = g.id
       and b.status in ('scheduled','sending','paused');
    if v_uso > 0 then perform app.raise_domain_error('GROUP_IN_USE', 'Este grupo esta em ' || v_uso || ' envio(s) agendado(s) ou em andamento; cancele ou troque o publico antes'); end if;
    if exists (select 1 from app.church_event_messages m where m.church_id = p_church_id and m.audience = 'group' and m.audience_ref = g.id) then
      perform app.raise_domain_error('GROUP_IN_USE', 'Este grupo esta na mensagem de um culto ou evento; troque o publico antes'); end if;
    update app.msg_groups set status = 'inactive', inactivated_at = now(), inactive_reason = btrim(p_reason), updated_at = now(), updated_by_user_account_id = v_me
     where id = g.id returning * into g;
    insert into app.msg_group_history (church_id, group_id, action, reason, performed_by_user_account_id) values (p_church_id, g.id, 'inactivated', btrim(p_reason), v_me);
    return private.msg_group_json(g);
  end $f$;
revoke all on function app.msg_groups_list(uuid, boolean), app.msg_group_preview(uuid, jsonb), app.msg_group_save(uuid, jsonb), app.msg_group_inactivate(uuid, uuid, text) from public, anon;
grant execute on function app.msg_groups_list(uuid, boolean), app.msg_group_preview(uuid, jsonb), app.msg_group_save(uuid, jsonb), app.msg_group_inactivate(uuid, uuid, text) to authenticated;

-- público 'group' nos comunicados e nas mensagens de evento
alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check, drop constraint atend_broadcasts_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check check (audience in ('all','members','visitors','gc','ministry','people','group')),
  add constraint atend_broadcasts_check check ((audience in ('gc','ministry','group')) = (audience_ref is not null));
alter table app.church_event_messages drop constraint church_event_messages_audience_check, drop constraint church_event_messages_check;
alter table app.church_event_messages add constraint church_event_messages_audience_check check (audience in ('all','members','visitors','gc','ministry','people','group')),
  add constraint church_event_messages_check check ((audience in ('gc','ministry','group')) = (audience_ref is not null));

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'GRUPOS_1: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_check_audience(uuid,text,uuid,uuid[])'::regprocedure, array[
  'not in (''all'',''members'',''visitors'',''gc'',''ministry'',''people'') then', 'not in (''all'',''members'',''visitors'',''gc'',''ministry'',''people'',''group'') then', '1',
  '    if p_audience = ''people'' then', '    if p_audience = ''group'' and not exists (select 1 from app.msg_groups where id = p_ref and church_id = p_church_id and status = ''active'') then
      perform app.raise_domain_error(''AUDIENCE_INVALID'', ''Grupo nao encontrado''); end if;
    if p_audience = ''people'' then', '1']);
select pg_temp.troca('private.atend_broadcast_people(uuid,text,uuid,uuid[])'::regprocedure, array[
  '             else false end', '             when ''group'' then p.id in (select private.msg_group_people(p_church_id, p_ref))
             else false end', '1']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud not in (''gc'',''ministry'') then v_ref := null;', 'if v_aud not in (''gc'',''ministry'',''group'') then v_ref := null;', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud not in (''gc'',''ministry'') then v_ref := null;', 'if v_aud not in (''gc'',''ministry'',''group'') then v_ref := null;', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  'when ''ministry'' then (select name from app.ministries where id = b.audience_ref) end,', 'when ''ministry'' then (select name from app.ministries where id = b.audience_ref) when ''group'' then (select ''Grupo: '' || name from app.msg_groups where id = b.audience_ref) end,', '1']);
select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  'when ''ministry'' then (select name from app.ministries where id = m.audience_ref) end,', 'when ''ministry'' then (select name from app.ministries where id = m.audience_ref) when ''group'' then (select ''Grupo: '' || name from app.msg_groups where id = m.audience_ref) end,', '1']);

commit;

select to_regclass('app.msg_groups') is not null as tabela_ok,
       to_regprocedure('app.msg_group_save(uuid,jsonb)') is not null as salvar_ok,
       position('msg_group_people' in pg_get_functiondef('private.atend_broadcast_people(uuid,text,uuid,uuid[])'::regprocedure)) > 0 as publico_ok,
       position('msg_groups' in pg_get_functiondef('private.evmsg_json(app.church_event_messages)'::regprocedure)) > 0 as evento_ok;
