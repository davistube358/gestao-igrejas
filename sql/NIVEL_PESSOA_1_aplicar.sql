-- =====================================================================
-- NIVEL_PESSOA_1 · APLICAR (Diogo, 17/12/2026)
-- "Nível na igreja" também para quem NÃO tem usuário no app (membros e visitantes que já viraram membro),
-- para filtrar pessoas e ações da igreja.
--
-- Regras:
--   R1 Um nível por pessoa (base única). Quem tem usuário ativo no app: vale o nível do acesso
--      (user_profile_assignments, troca por app.change_user_profile, como hoje). Quem não tem: vale
--      app.church_people.level_code, gravado por app.v39_person_level_set.
--   R2 Visitante (status 'visiting') não recebe nível: só depois de virar membro (status 'active'),
--      o que acontece pela regra das 3 presenças no GC ou pela decisão "Ficou" do Lar de Vida.
--      Instituto, inativo e encerrado também não recebem (o nível já gravado é mantido, nada é apagado).
--   R3 Quem grava: a mesma permissão de hoje para trocar nível (access.user.change_profile).
--      Pastor só pelo master; master não é nível de pessoa sem usuário. Motivo obrigatório.
--   R4 Toda troca fica no histórico (app.church_people_level_history, imutável).
--   R5 Leitura para filtros: app.v39_person_levels devolve o nível efetivo (usuário > pessoa) de todas
--      as pessoas da igreja, só para quem vê usuários (access.user.view), a mesma regra do campo atual.
-- =====================================================================

alter table app.church_people
  add column if not exists level_code text,
  add column if not exists level_updated_at timestamptz,
  add column if not exists level_updated_by uuid references app.user_accounts(id);

comment on column app.church_people.level_code is
  'NIVEL_PESSOA_1: nível na igreja de quem não tem usuário no app (code de app.access_profiles com level_order). Quem tem usuário usa o nível do acesso.';

create table if not exists app.church_people_level_history (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  person_id uuid not null references app.people(id),
  previous_level_code text,
  new_level_code text,
  reason text not null check (length(btrim(reason)) >= 3),
  changed_by_user_account_id uuid not null references app.user_accounts(id),
  changed_at timestamptz not null default now()
);
create index if not exists church_people_level_history_person_idx
  on app.church_people_level_history (church_id, person_id, changed_at desc);
alter table app.church_people_level_history enable row level security;
revoke all on app.church_people_level_history from anon, authenticated;

drop trigger if exists church_people_level_history_prevent_update on app.church_people_level_history;
create trigger church_people_level_history_prevent_update before update on app.church_people_level_history
  for each row execute function audit.prevent_mutation();
drop trigger if exists church_people_level_history_prevent_delete on app.church_people_level_history;
create trigger church_people_level_history_prevent_delete before delete on app.church_people_level_history
  for each row execute function audit.prevent_mutation();

-- Nível do acesso ao app (usuário ativo ou suspenso na igreja), ou null
create or replace function private.v39_nivel_usuario(p_church_id uuid, p_person_id uuid)
returns text
language sql stable security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select ap.code
    from app.user_accounts ua
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
         and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
         and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
    join app.access_profiles ap on ap.id = upa.profile_id and (ap.level_order is not null or ap.code = 'master')
   where ua.person_id = p_person_id
   order by upa.is_primary desc, ap.code = 'master' desc, ap.level_order desc nulls last
   limit 1;
$f$;
revoke all on function private.v39_nivel_usuario(uuid, uuid) from public, anon, authenticated;

create or replace function app.v39_person_level_set(p_church_id uuid, p_person_id uuid, p_level_code text, p_reason text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_cp app.church_people%rowtype;
  v_novo text := nullif(btrim(coalesce(p_level_code, '')), '');
  v_motivo text := nullif(btrim(coalesce(p_reason, '')), '');
  v_master boolean;
begin
  if v_actor is null or app.current_church_user_access_id(p_church_id) is null then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not app.has_permission('access.user.change_profile', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para trocar o nivel');
  end if;
  if v_motivo is null or length(v_motivo) < 3 then
    perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo');
  end if;

  select * into v_cp from app.church_people
   where church_id = p_church_id and person_id = p_person_id and ended_at is null
   order by started_at desc nulls last limit 1 for update;
  if v_cp.id is null then perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada nesta igreja'); end if;
  if exists (select 1 from app.people p where p.id = p_person_id and (p.anonymized_at is not null or p.status = 'merged')) then
    perform app.raise_domain_error('PERSON_ANONYMIZED', 'Pessoa anonimizada ou mesclada');
  end if;

  if private.v39_nivel_usuario(p_church_id, p_person_id) is not null
     or exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                 where ua.person_id = p_person_id and cua.church_id = p_church_id
                   and cua.status in ('active', 'suspended') and (cua.ended_at is null or cua.ended_at > now())) then
    perform app.raise_domain_error('LEVEL_FROM_USER', 'Esta pessoa tem usuario no app: o nivel e o do acesso');
  end if;

  if v_cp.status <> 'active' then
    perform app.raise_domain_error('LEVEL_NOT_ELIGIBLE',
      'Nivel so para membro (visitante passa a membro com 3 presencas no GC ou pelo Lar de Vida)',
      jsonb_build_object('status', v_cp.status));
  end if;

  if v_novo is not null then
    if v_novo = 'master' or not exists (select 1 from app.access_profiles ap
                                         where ap.code = v_novo and ap.is_active and ap.level_order is not null) then
      perform app.raise_domain_error('LEVEL_NOT_AVAILABLE', 'Nivel indisponivel', jsonb_build_object('level', v_novo));
    end if;
  end if;
  if v_novo is not distinct from v_cp.level_code then
    perform app.raise_domain_error('LEVEL_UNCHANGED', 'A pessoa ja tem este nivel');
  end if;

  v_master := private.v32_has_master_profile(v_actor, p_church_id);
  if (v_novo = 'pastor' or v_cp.level_code = 'pastor') and not v_master then
    perform app.raise_domain_error('PROFILE_CHANGE_RESTRICTED', 'Somente o master da o nivel pastor ou altera um pastor');
  end if;

  update app.church_people
     set level_code = v_novo, level_updated_at = now(), level_updated_by = v_actor, updated_at = now(), updated_by = v_actor
   where id = v_cp.id;
  insert into app.church_people_level_history (church_id, person_id, previous_level_code, new_level_code, reason, changed_by_user_account_id)
  values (p_church_id, p_person_id, v_cp.level_code, v_novo, v_motivo, v_actor);

  return jsonb_build_object('ok', true, 'personId', p_person_id, 'nivel', coalesce(v_novo, ''), 'anterior', coalesce(v_cp.level_code, ''));
end $f$;
revoke all on function app.v39_person_level_set(uuid, uuid, text, text) from public, anon;
grant execute on function app.v39_person_level_set(uuid, uuid, text, text) to authenticated;

-- Nível efetivo de cada pessoa da igreja (para a ficha e os filtros). origem: 'usuario' | 'pessoa'
create or replace function app.v39_person_levels(p_church_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
begin
  if app.current_user_account_id() is null or app.current_church_user_access_id(p_church_id) is null then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not app.has_permission('access.user.view', p_church_id, 'church', p_church_id) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', x.person_id, 'nivel', x.nivel, 'origem', x.origem,
                                        'elegivel', x.status = 'active' and x.origem <> 'usuario'))
      from (
        select cp.person_id, cp.status,
               coalesce(u.code, cp.level_code) nivel,
               case when u.code is not null then 'usuario' else 'pessoa' end origem
          from app.church_people cp
          left join lateral (select private.v39_nivel_usuario(p_church_id, cp.person_id) code) u on true
         where cp.church_id = p_church_id and cp.ended_at is null
           and (u.code is not null or cp.level_code is not null or cp.status = 'active')
      ) x
  ), '[]'::jsonb);
end $f$;
revoke all on function app.v39_person_levels(uuid) from public, anon;
grant execute on function app.v39_person_levels(uuid) to authenticated;
