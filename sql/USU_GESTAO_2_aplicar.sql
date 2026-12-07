-- =====================================================================
-- USU_GESTAO_2 · APLICAR (só depois do teste com rollback passar e com aprovação do Diogo)
--   Excluir pessoa que tem usuário do app exclui (revoga) o usuário também. Só o master; nunca o próprio; nunca o último master.
-- =====================================================================
begin;
-- USU_GESTAO_2 · corpo comum (igual no _aplicar e no _teste_rollback). Não rodar sozinho.
-- Pedido do Diogo (06/12/2026): ao excluir uma pessoa que tem acesso ao app, o usuário dela também é excluído.
-- Excluir usuário = revogar (nada é apagado), igual ao USU_GESTAO_1:
--   * acesso desta igreja revogado, perfis com validade encerrada, histórico com motivo;
--   * se a conta não tiver acesso em outra igreja: conta revogada, nome de usuário vira excluido_<id>, e-mail do login vira
--     excluido-<uid>@excluido.invalid (libera o e-mail para um novo cadastro), login bloqueado e sessões encerradas.
-- Travas: só o master exclui pessoa que tem usuário; ninguém exclui o próprio cadastro; o único master da igreja não sai.

do $g$
begin
  if to_regprocedure('app.v39_save_person(uuid,jsonb)') is null
     or to_regprocedure('private.v32_has_master_profile(uuid,uuid)') is null
     or to_regprocedure('private.v32_count_other_masters(uuid,uuid)') is null
     or to_regclass('app.church_user_access') is null or to_regclass('app.user_accounts') is null then
    raise exception 'USU_GESTAO_2 ABORTADO: estrutura nao encontrada. Nada foi alterado.';
  end if;
end $g$;

create or replace function private.usu2_pessoa_excluida(p_church_id uuid, p_person_id uuid, p_actor uuid)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
declare
  ua app.user_accounts%rowtype; c record; v_n integer := 0; v_outros integer;
  c_motivo constant text := 'Cadastro da pessoa excluido no app';
  v_mail text;
begin
  for ua in select * from app.user_accounts where person_id = p_person_id and status <> 'revoked' order by created_at for update loop
    -- usuário sem acesso nesta igreja: a exclusão da pessoa aqui não mexe nele
    if not exists (select 1 from app.church_user_access where user_account_id = ua.id and church_id = p_church_id
                      and status in ('active', 'suspended', 'pending')) then
      continue;
    end if;
    if ua.id = p_actor then
      perform app.raise_domain_error('SELF_ACTION_FORBIDDEN', 'Voce nao pode excluir o proprio cadastro');
    end if;
    if p_actor is null or not private.v32_has_master_profile(p_actor, p_church_id) then
      perform app.raise_domain_error('PERSON_HAS_USER', 'Esta pessoa tem usuario do app; somente o master exclui o cadastro',
        jsonb_build_object('usuario', ua.username));
    end if;
    if private.v32_has_master_profile(ua.id, p_church_id) and private.v32_count_other_masters(p_church_id, ua.id) = 0 then
      perform app.raise_domain_error('LAST_MASTER_PROTECTED', 'Nao e possivel excluir o unico master ativo da igreja');
    end if;

    for c in select cua.id, cua.status from app.church_user_access cua
              where cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status in ('active', 'suspended', 'pending') loop
      update app.church_user_access set status = 'revoked', ended_at = greatest(now(), coalesce(started_at, now())),
             end_reason = c_motivo, updated_by = p_actor where id = c.id;
      update app.user_profile_assignments set valid_until = greatest(now(), valid_from)
       where church_user_access_id = c.id and (valid_until is null or valid_until > now());
      insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id,
                                      previous_status, new_status, reason, metadata)
      values ('revoked', p_church_id, c.id, ua.id, p_actor, c.status, 'revoked', c_motivo,
              jsonb_build_object('acao', 'usuario_excluido_com_pessoa', 'usuario', ua.username, 'pessoa', p_person_id));
    end loop;

    select count(*) into v_outros from app.church_user_access
     where user_account_id = ua.id and status in ('active', 'suspended', 'pending');
    if v_outros = 0 then
      update app.user_accounts set status = 'revoked', revoked_at = now(),
             username = 'excluido_' || substr(replace(ua.id::text, '-', ''), 1, 12), updated_by = p_actor
       where id = ua.id;
      if ua.auth_user_id is not null then
        v_mail := 'excluido-' || ua.auth_user_id::text || '@excluido.invalid';
        update auth.users set email = v_mail, email_confirmed_at = coalesce(email_confirmed_at, now()),
               banned_until = now() + interval '100 years', updated_at = now()
         where id = ua.auth_user_id;
        update auth.identities set identity_data = jsonb_set(coalesce(identity_data, '{}'::jsonb), '{email}', to_jsonb(v_mail)), updated_at = now()
         where user_id = ua.auth_user_id and provider = 'email';
        delete from auth.sessions where user_id = ua.auth_user_id;
      end if;
    end if;
    v_n := v_n + 1;
  end loop;
  return v_n;
end $f$;
revoke all on function private.usu2_pessoa_excluida(uuid, uuid, uuid) from public, anon, authenticated;

-- v39_save_person: ao excluir a pessoa (deleted=true), exclui também o usuário dela (antes de encerrar GC e vínculo)
do $p$
declare
  c_fn_md5 constant text := '1086d8f432c5f17161180d8b4ceb868c';   -- v39_save_person lido em 06/12/2026 (depois do CAD_FIX_1)
  c_needle constant text := E'  if v_del then\r\n    for v_m in select growth_group_id';
  c_patch  constant text := E'  if v_del then\r\n    perform private.usu2_pessoa_excluida(p_church_id, v_id, v_actor);   /* USU_GESTAO_2 */\r\n    for v_m in select growth_group_id';
  v_def text; v_n integer;
begin
  v_def := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('/* USU_GESTAO_2 */' in v_def) > 0 then return; end if;
  if md5(v_def) <> c_fn_md5 then raise exception 'USU_GESTAO_2: v39_save_person mudou desde a leitura (md5 %); revisar', md5(v_def); end if;
  v_n := (length(v_def) - length(replace(v_def, c_needle, ''))) / length(c_needle);
  if v_n <> 1 then raise exception 'USU_GESTAO_2: trecho do v39_save_person encontrado % vezes', v_n; end if;
  execute replace(v_def, c_needle, c_patch);
end $p$;

commit;
