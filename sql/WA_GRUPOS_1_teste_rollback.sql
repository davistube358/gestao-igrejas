-- WA_GRUPOS_1_teste_rollback: grupos de WhatsApp liberados para envio (só tabela e RPCs; a fila não é tocada).
-- Testa dentro de uma transação e desfaz tudo.
--   T1 liberar (prefixo group: some) e listar; T2 reliberar atualiza; T3 inativar com motivo, reliberar não reativa, reativar;
--   T4 permissões (sem acesso, atend.manage sem ser Master/Pastor); T5 tabelas fechadas ao navegador; T6 o reverter volta tudo.
-- Resultado esperado: ERROR: P0001: TESTE WA_GRUPOS_1 CONCLUIDO (nada foi gravado): T1 T2 T3 T4 T5 T6
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_pastor text; v_manage text; v_sem text; v_r text; v_j jsonb; v_g uuid; v_res text := '';
begin
  if to_regprocedure('private.atend_master_ou_pastor(uuid)') is null then raise exception 'TESTE WA_GRUPOS_1: falta o ATEND_LIMPAR_EQUIPE_1'; end if;
  if to_regclass('app.atend_wa_groups') is not null then raise exception 'WA_GRUPOS_1 já está aplicado'; end if;
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  for v_r in select au from t_us loop
    if v_pastor is null and pg_temp.g_sub(v_r, format('select private.atend_master_ou_pastor(%L)::text', v_ch)) = 'true' then v_pastor := v_r; end if;
    if v_manage is null and pg_temp.g_sub(v_r, format('select (private.v39_pode(%L, %L) and not private.atend_master_ou_pastor(%L))::text', v_ch, 'atend.manage', v_ch)) = 'true' then v_manage := v_r; end if;
    if v_sem is null and pg_temp.g_sub(v_r, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage')) = 'false' then v_sem := v_r; end if;
  end loop;
  if v_pastor is null then raise exception 'TESTE WA_GRUPOS_1: ninguém Master/Pastor na igreja de teste'; end if;
  if not exists (select 1 from app.atend_channels where church_id = v_ch and is_active and provider <> 'simulador') then
    raise exception 'TESTE WA_GRUPOS_1: igreja de teste sem canal de WhatsApp ativo'; end if;

  execute $corpo$
-- ===== WA_GRUPOS_1 (corpo) =====
-- Grupos de WhatsApp liberados para ENVIO de comunicados. Os grupos vêm da Zapster (Edge atend, ação gruposListar);
-- aqui só se grava id, nome, total de participantes e se é grupo de avisos. Nenhum telefone nem participante é gravado.
-- Só envio: o webhook continua ignorando tudo que vem de grupo. Liberar, inativar e reativar: só Master/Pastor.
-- Nada é apagado: grupo é inativado com motivo; histórico em app.atend_wa_group_history.
create table app.atend_wa_groups (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  channel_id uuid not null,
  external_group_id text not null check (external_group_id ~ '^[A-Za-z0-9._@-]{3,80}$'),
  name text not null check (length(btrim(name)) between 1 and 120),
  participants_count integer check (participants_count >= 0),
  is_announcement boolean,
  last_seen_at timestamptz,
  status text not null default 'active' check (status in ('active','inactive')),
  inactivated_at timestamptz, inactive_reason text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  created_by_user_account_id uuid references app.user_accounts(id),
  updated_by_user_account_id uuid references app.user_accounts(id),
  check ((status = 'inactive') = (inactivated_at is not null and inactive_reason is not null)),
  unique (church_id, id),
  unique (church_id, external_group_id),
  foreign key (church_id, channel_id) references app.atend_channels (church_id, id)
);
create table app.atend_wa_group_history (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  wa_group_id uuid not null references app.atend_wa_groups(id),
  action text not null check (action in ('released','updated','inactivated','reactivated')),
  reason text, metadata jsonb not null default '{}'::jsonb,
  performed_by_user_account_id uuid references app.user_accounts(id),
  created_at timestamptz not null default now()
);
create index atend_wa_group_history_ix on app.atend_wa_group_history (wa_group_id, created_at);
alter table app.atend_wa_groups enable row level security;
alter table app.atend_wa_group_history enable row level security;
revoke all on app.atend_wa_groups, app.atend_wa_group_history from public, anon, authenticated;

create function private.atend_wa_group_json(g app.atend_wa_groups) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select jsonb_build_object('id', g.id, 'idExterno', g.external_group_id, 'nome', g.name, 'total', g.participants_count,
           'avisos', g.is_announcement, 'status', g.status, 'motivo', g.inactive_reason, 'visto', g.last_seen_at)
$f$;
revoke all on function private.atend_wa_group_json(app.atend_wa_groups) from public, anon, authenticated;

-- lista: quem administra o Mensagens (atend.manage); só Master/Pastor liberam, inativam e reativam
create function app.atend_wa_groups_list(p_church_id uuid, p_inativos boolean default false) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage');
  begin
    return jsonb_build_object(
      'grupos', coalesce((select jsonb_agg(private.atend_wa_group_json(g) order by g.status, lower(g.name)) from app.atend_wa_groups g
                           where g.church_id = p_church_id and (p_inativos or g.status = 'active')), '[]'::jsonb),
      'podeLiberar', coalesce(private.atend_master_ou_pastor(p_church_id), false));
  end $f$;

-- liberar: recebe {grupos:[{id,nome,total,avisos}]} (a Edge confere com a Zapster antes). Grupo novo entra ativo;
-- grupo ativo tem nome/total atualizados; grupo inativo NÃO é reativado em silêncio (volta em "inativos").
create function app.atend_wa_group_release(p_church_id uuid, p jsonb) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_canal uuid; x jsonb; v_ext text; v_nome text; v_tot integer;
          v_av boolean; g app.atend_wa_groups; v_novos integer := 0; v_atual integer := 0; v_inat integer := 0;
  begin
    if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Só Master ou Pastor liberam grupos'); end if;
    if jsonb_typeof(p -> 'grupos') is distinct from 'array' or jsonb_array_length(p -> 'grupos') not between 1 and 50 then
      perform app.raise_domain_error('GROUP_INVALID', 'Informe de 1 a 50 grupos'); end if;
    select c.id into v_canal from app.atend_channels c where c.church_id = p_church_id and c.is_active and c.provider <> 'simulador' order by c.created_at limit 1;
    if v_canal is null then perform app.raise_domain_error('SEM_CANAL', 'A igreja não tem canal de WhatsApp ativo'); end if;
    for x in select * from jsonb_array_elements(p -> 'grupos') loop
      v_ext := regexp_replace(btrim(coalesce(x ->> 'id', '')), '^group:', '');
      v_nome := btrim(coalesce(x ->> 'nome', ''));
      if v_ext !~ '^[A-Za-z0-9._@-]{3,80}$' then perform app.raise_domain_error('GROUP_INVALID', 'ID de grupo inválido'); end if;
      if length(v_nome) = 0 then v_nome := 'Grupo sem nome'; end if;
      v_nome := left(v_nome, 120);
      v_tot := case when (x ->> 'total') ~ '^\d{1,6}$' then (x ->> 'total')::integer end;
      v_av := case when x ->> 'avisos' in ('true','false') then (x ->> 'avisos')::boolean end;
      select * into g from app.atend_wa_groups w where w.church_id = p_church_id and w.external_group_id = v_ext for update;
      if not found then
        insert into app.atend_wa_groups (church_id, channel_id, external_group_id, name, participants_count, is_announcement, last_seen_at,
                                         created_by_user_account_id, updated_by_user_account_id)
        values (p_church_id, v_canal, v_ext, v_nome, v_tot, v_av, now(), v_me, v_me) returning * into g;
        insert into app.atend_wa_group_history (church_id, wa_group_id, action, metadata, performed_by_user_account_id)
        values (p_church_id, g.id, 'released', jsonb_build_object('nome', v_nome), v_me);
        v_novos := v_novos + 1;
      elsif g.status = 'inactive' then
        v_inat := v_inat + 1;
      else
        update app.atend_wa_groups set name = v_nome, participants_count = v_tot, is_announcement = v_av, last_seen_at = now(),
               channel_id = v_canal, updated_at = now(), updated_by_user_account_id = v_me where id = g.id;
        v_atual := v_atual + 1;
      end if;
    end loop;
    return jsonb_build_object('novos', v_novos, 'atualizados', v_atual, 'inativos', v_inat);
  end $f$;

create function app.atend_wa_group_inactivate(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); g app.atend_wa_groups;
  begin
    if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Só Master ou Pastor inativam grupos'); end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into g from app.atend_wa_groups where id = p_id and church_id = p_church_id for update;
    if not found or g.status <> 'active' then perform app.raise_domain_error('NOT_FOUND', 'Grupo não encontrado'); end if;
    update app.atend_wa_groups set status = 'inactive', inactivated_at = now(), inactive_reason = btrim(p_reason),
           updated_at = now(), updated_by_user_account_id = v_me where id = g.id returning * into g;
    insert into app.atend_wa_group_history (church_id, wa_group_id, action, reason, performed_by_user_account_id)
    values (p_church_id, g.id, 'inactivated', btrim(p_reason), v_me);
    return private.atend_wa_group_json(g);
  end $f$;

create function app.atend_wa_group_reactivate(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); g app.atend_wa_groups;
  begin
    if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Só Master ou Pastor reativam grupos'); end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
    select * into g from app.atend_wa_groups where id = p_id and church_id = p_church_id for update;
    if not found or g.status <> 'inactive' then perform app.raise_domain_error('NOT_FOUND', 'Grupo não encontrado'); end if;
    update app.atend_wa_groups set status = 'active', inactivated_at = null, inactive_reason = null,
           updated_at = now(), updated_by_user_account_id = v_me where id = g.id returning * into g;
    insert into app.atend_wa_group_history (church_id, wa_group_id, action, reason, performed_by_user_account_id)
    values (p_church_id, g.id, 'reactivated', btrim(p_reason), v_me);
    return private.atend_wa_group_json(g);
  end $f$;

revoke all on function app.atend_wa_groups_list(uuid, boolean), app.atend_wa_group_release(uuid, jsonb),
  app.atend_wa_group_inactivate(uuid, uuid, text), app.atend_wa_group_reactivate(uuid, uuid, text) from public, anon;
grant execute on function app.atend_wa_groups_list(uuid, boolean), app.atend_wa_group_release(uuid, jsonb),
  app.atend_wa_group_inactivate(uuid, uuid, text), app.atend_wa_group_reactivate(uuid, uuid, text) to authenticated;
  $corpo$;

  -- T1: liberar (com prefixo group:) e listar
  v_r := pg_temp.g_como(v_pastor, format($q$select app.atend_wa_group_release(%L, %L::jsonb)::text$q$, v_ch,
         '{"grupos":[{"id":"group:5500000000000-1111111111","nome":"Grupo Teste A","total":12,"avisos":false},{"id":"5500000000000-2222222222","nome":"Grupo Teste B","total":3,"avisos":true}]}'));
  if v_r not like '%"novos": 2%' then raise exception 'T1 liberar: %', v_r; end if;
  v_j := (pg_temp.g_como(v_pastor, format('select app.atend_wa_groups_list(%L)::text', v_ch)))::jsonb;
  if jsonb_array_length(v_j -> 'grupos') <> 2 or (v_j ->> 'podeLiberar') <> 'true' then raise exception 'T1 lista: %', v_j; end if;
  if not exists (select 1 from app.atend_wa_groups where church_id = v_ch and external_group_id = '5500000000000-1111111111') then
    raise exception 'T1: prefixo group: deveria ter sido retirado'; end if;
  v_res := v_res || 'T1 ';

  -- T2: reliberar atualiza nome e total, sem duplicar
  v_r := pg_temp.g_como(v_pastor, format($q$select app.atend_wa_group_release(%L, %L::jsonb)::text$q$, v_ch,
         '{"grupos":[{"id":"5500000000000-1111111111","nome":"Grupo Teste A2","total":15,"avisos":false}]}'));
  if v_r not like '%"atualizados": 1%' or (select count(*) from app.atend_wa_groups where church_id = v_ch) <> 2
     or not exists (select 1 from app.atend_wa_groups where external_group_id = '5500000000000-1111111111' and name = 'Grupo Teste A2' and participants_count = 15) then
    raise exception 'T2: %', v_r; end if;
  v_res := v_res || 'T2 ';

  -- T3: inativar exige motivo; reliberar não reativa; reativar volta
  select id into v_g from app.atend_wa_groups where external_group_id = '5500000000000-1111111111';
  if pg_temp.g_como(v_pastor, format('select app.atend_wa_group_inactivate(%L, %L, %L)::text', v_ch, v_g, 'x')) not like 'X:%' then raise exception 'T3: motivo curto deveria falhar'; end if;
  v_r := pg_temp.g_como(v_pastor, format('select app.atend_wa_group_inactivate(%L, %L, %L)::text', v_ch, v_g, 'Grupo encerrado'));
  if v_r like 'X:%' or (select status from app.atend_wa_groups where id = v_g) <> 'inactive' then raise exception 'T3 inativar: %', v_r; end if;
  v_r := pg_temp.g_como(v_pastor, format($q$select app.atend_wa_group_release(%L, %L::jsonb)::text$q$, v_ch,
         '{"grupos":[{"id":"5500000000000-1111111111","nome":"Grupo Teste A2","total":15,"avisos":false}]}'));
  if v_r not like '%"inativos": 1%' or (select status from app.atend_wa_groups where id = v_g) <> 'inactive' then raise exception 'T3 não reativa: %', v_r; end if;
  v_r := pg_temp.g_como(v_pastor, format('select app.atend_wa_group_reactivate(%L, %L, %L)::text', v_ch, v_g, 'Voltou a usar'));
  if v_r like 'X:%' or (select status from app.atend_wa_groups where id = v_g) <> 'active' then raise exception 'T3 reativar: %', v_r; end if;
  if (select count(*) from app.atend_wa_group_history where wa_group_id = v_g) <> 3 then raise exception 'T3 histórico'; end if;
  v_res := v_res || 'T3 ';

  -- T4: permissões
  if v_sem is not null and pg_temp.g_como(v_sem, format('select app.atend_wa_groups_list(%L)::text', v_ch)) not like 'X:%' then raise exception 'T4: sem atend.manage não pode listar'; end if;
  if v_manage is not null then
    if pg_temp.g_como(v_manage, format('select app.atend_wa_groups_list(%L)::text', v_ch)) like 'X:%' then raise exception 'T4: atend.manage deveria listar'; end if;
    if pg_temp.g_como(v_manage, format($q$select app.atend_wa_group_release(%L, %L::jsonb)::text$q$, v_ch, '{"grupos":[{"id":"5500000000000-3333333333","nome":"X"}]}')) not like 'X:%' then raise exception 'T4: só Master/Pastor liberam'; end if;
    if pg_temp.g_como(v_manage, format('select app.atend_wa_group_inactivate(%L, %L, %L)::text', v_ch, v_g, 'tentativa')) not like 'X:%' then raise exception 'T4: só Master/Pastor inativam'; end if;
  end if;
  v_res := v_res || 'T4' || case when v_manage is null then '(sem usuário atend.manage não-pastor) ' else ' ' end;

  -- T5: tabelas fechadas ao navegador
  if pg_temp.g_como(v_pastor, 'select count(*)::text from app.atend_wa_groups') not like 'X:%' then raise exception 'T5: leitura direta deveria ser negada'; end if;
  v_res := v_res || 'T5 ';

  -- T6: o reverter volta tudo (recusa com dados; sem dados, remove)
  begin execute $rev$
-- ===== WA_GRUPOS_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_wa_groups) or exists (select 1 from app.atend_wa_group_history) then
    raise exception 'WA_GRUPOS_1 reverter: há grupos liberados ou histórico gravado; o reverter não apaga dados';
  end if;
end $g$;
drop function app.atend_wa_groups_list(uuid, boolean);
drop function app.atend_wa_group_release(uuid, jsonb);
drop function app.atend_wa_group_inactivate(uuid, uuid, text);
drop function app.atend_wa_group_reactivate(uuid, uuid, text);
drop function private.atend_wa_group_json(app.atend_wa_groups);
drop table app.atend_wa_group_history;
drop table app.atend_wa_groups;
  $rev$; raise exception 'T6: reverter deveria recusar com dados'; exception when others then if sqlerrm not like '%não apaga dados%' then raise exception 'T6: %', sqlerrm; end if; end;
  delete from app.atend_wa_group_history; delete from app.atend_wa_groups;
  execute $rev$
-- ===== WA_GRUPOS_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_wa_groups) or exists (select 1 from app.atend_wa_group_history) then
    raise exception 'WA_GRUPOS_1 reverter: há grupos liberados ou histórico gravado; o reverter não apaga dados';
  end if;
end $g$;
drop function app.atend_wa_groups_list(uuid, boolean);
drop function app.atend_wa_group_release(uuid, jsonb);
drop function app.atend_wa_group_inactivate(uuid, uuid, text);
drop function app.atend_wa_group_reactivate(uuid, uuid, text);
drop function private.atend_wa_group_json(app.atend_wa_groups);
drop table app.atend_wa_group_history;
drop table app.atend_wa_groups;
  $rev$;
  if to_regclass('app.atend_wa_groups') is not null or to_regprocedure('app.atend_wa_groups_list(uuid,boolean)') is not null then raise exception 'T6: reverter não removeu'; end if;
  v_res := v_res || 'T6';
  raise exception 'TESTE WA_GRUPOS_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
