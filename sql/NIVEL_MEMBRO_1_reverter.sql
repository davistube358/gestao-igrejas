-- NIVEL_MEMBRO_1 · REVERTER
-- Volta app.v39_person_level_set a versao do NIVEL_PESSOA_1 (sem o nivel 'member').
-- Os niveis Membro gravados e o historico FICAM (nada e apagado). Quem tem 'member' pode ser trocado para outro nivel
-- pela ficha, mas nao volta a receber 'member'. Para limpar o nivel dos 48 do preenchimento, use a ficha (motivo + historico).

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
