-- WA_GRUPOS_1_aplicar: grupos de WhatsApp liberados para ENVIO de comunicados (tabela + RPCs; a fila não é tocada).
-- Corpo idêntico ao do teste. Rode só depois do WA_GRUPOS_1_teste_rollback passar e com aprovação do Diogo.
begin;
do $a$ begin
  if to_regprocedure('private.atend_master_ou_pastor(uuid)') is null then raise exception 'WA_GRUPOS_1: falta o ATEND_LIMPAR_EQUIPE_1'; end if;
  if to_regclass('app.atend_wa_groups') is not null then raise exception 'WA_GRUPOS_1 já está aplicado'; end if;
end $a$;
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
commit;
