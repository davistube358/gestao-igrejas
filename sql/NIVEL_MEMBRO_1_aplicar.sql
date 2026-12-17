-- NIVEL_MEMBRO_1 (Diogo 17/12/2026): nivel "Membro" para quem NAO tem usuario no app.
--   * 'member' nao e perfil de acesso (fica fora de app.access_profiles): nao aparece no cadastro do app, no convite
--     (v39_invite_create continua exigindo nivel de acesso), em Modulos e niveis nem nas regras de permissao.
--   * app.v39_person_level_set passa a aceitar 'member' (mesmas travas: membro ativo, sem usuario, motivo, historico).
--   * Preenchimento unico: membro ativo (church_people.status 'active'), sem usuario no app, sem ministerio ativo
--     (ministry_memberships sem fim/cancelamento/recusa) e sem nivel -> 'member', com historico assinado pelo master
--     diogo.garcia e motivo. Nada e apagado.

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

  if v_novo is not null and v_novo <> 'member' then   -- NIVEL_MEMBRO_1: 'member' (Membro) e nivel so de pessoa sem usuario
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

do $b$
declare v_actor uuid; v_n int;
begin
  select id into v_actor from app.user_accounts where username = 'diogo.garcia' and status = 'active';
  if v_actor is null then raise exception 'NIVEL_MEMBRO_1: conta do master nao encontrada'; end if;
  with alvo as (
    select cp.id, cp.church_id, cp.person_id
      from app.church_people cp
      join app.people p on p.id = cp.person_id and p.status = 'active' and p.anonymized_at is null
     where cp.ended_at is null and cp.status = 'active' and cp.level_code is null
       and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id)
       and not exists (select 1 from app.ministry_memberships mm where mm.person_id = cp.person_id and mm.church_id = cp.church_id
                        and mm.ended_at is null and mm.cancelled_at is null and mm.rejected_at is null)
  ), upd as (
    update app.church_people cp set level_code = 'member', level_updated_at = now(), level_updated_by = v_actor,
           updated_at = now(), updated_by = v_actor
      from alvo where cp.id = alvo.id
    returning cp.church_id, cp.person_id
  )
  insert into app.church_people_level_history (church_id, person_id, previous_level_code, new_level_code, reason, changed_by_user_account_id)
  select church_id, person_id, null, 'member', 'NIVEL_MEMBRO_1: membro sem usuario e sem ministerio recebe o nivel Membro', v_actor from upd;
  get diagnostics v_n = row_count;
  raise notice 'NIVEL_MEMBRO_1: % pessoas com nivel Membro', v_n;
end $b$;
