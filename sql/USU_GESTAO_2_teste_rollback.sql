-- =====================================================================
-- USU_GESTAO_2 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
--   Excluir pessoa que tem usuário do app exclui (revoga) o usuário também.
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

do $t$
declare
  c_church constant uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  c_master_auth constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- master (Diogo)
  c_master_ua   constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  c_master_pes  constant uuid := 'e8a71c7a-a04c-452e-b843-9f847328ad91';
  c_alvo_ua  constant uuid := '2ed784dc-a4d5-4afb-aed7-1fd598932a8c';     -- conta de teste ativa (não master)
  c_alvo_pes constant uuid := '465e6e87-f433-40f7-8903-ff1d1af0f63d';
  c_alvo_auth constant uuid := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';
  c_outro_pes constant uuid := '1e6a6884-e6f4-414b-a7ff-9f0952726baf';    -- outra conta de teste (acesso ativo)
  c_sem_usu  constant uuid := 'ce187935-0664-47d8-af9a-305966e1d7cc';     -- pessoa sem usuário (Instituto)
  v_log text := ''; v_ok boolean; v_r jsonb; v_n int; ua app.user_accounts%rowtype; v_mail text; v_ban timestamptz;
begin
  if position('/* USU_GESTAO_2 */' in pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure)) = 0 then
    raise exception 'T1 falhou: trecho ausente no v39_save_person'; end if;
  v_log := v_log || 'T1 ok';

  -- T2: quem não é master não exclui pessoa com usuário
  v_ok := false;
  begin perform private.usu2_pessoa_excluida(c_church, c_outro_pes, c_alvo_ua);
  exception when others then v_ok := sqlerrm like 'PERSON_HAS_USER%'; if not v_ok then raise exception 'T2 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T2 falhou: nao master excluiu'; end if;
  v_log := v_log || ' | T2 ok';

  -- T3: ninguém exclui o próprio cadastro
  v_ok := false;
  begin perform private.usu2_pessoa_excluida(c_church, c_master_pes, c_master_ua);
  exception when others then v_ok := sqlerrm like 'SELF_ACTION_FORBIDDEN%'; if not v_ok then raise exception 'T3 erro inesperado: %', sqlerrm; end if; end;
  if not v_ok then raise exception 'T3 falhou'; end if;
  v_log := v_log || ' | T3 ok';

  -- T4: pessoa sem usuário: nada a fazer
  v_n := private.usu2_pessoa_excluida(c_church, c_sem_usu, c_master_ua);
  if v_n <> 0 then raise exception 'T4 falhou: %', v_n; end if;
  v_log := v_log || ' | T4 ok';

  -- T5: master exclui a pessoa pelo caminho do app (v39_save_person deleted=true) -> usuário revogado
  perform set_config('request.jwt.claims', json_build_object('sub', c_master_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_master_auth::text, true);
  if app.current_user_account_id() is distinct from c_master_ua then raise exception 'T5: usuario simulado errado'; end if;
  v_r := app.v39_save_person(c_church, jsonb_build_object('id', c_alvo_pes, 'deleted', true));
  select * into ua from app.user_accounts where id = c_alvo_ua;
  if ua.status <> 'revoked' or ua.revoked_at is null or ua.username not like 'excluido\_%' then
    raise exception 'T5 falhou: conta %/%', ua.status, ua.username; end if;
  if exists (select 1 from app.church_user_access where user_account_id = c_alvo_ua and status in ('active','suspended','pending')) then
    raise exception 'T5 falhou: acesso continua'; end if;
  if exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
              where cua.user_account_id = c_alvo_ua and (upa.valid_until is null or upa.valid_until > now())) then
    raise exception 'T5 falhou: perfil continua valido'; end if;
  select email, banned_until into v_mail, v_ban from auth.users where id = c_alvo_auth;
  if v_mail <> 'excluido-' || c_alvo_auth || '@excluido.invalid' or v_ban < now() + interval '50 years' then
    raise exception 'T5 falhou: auth % %', v_mail, v_ban; end if;
  if exists (select 1 from auth.sessions where user_id = c_alvo_auth) then raise exception 'T5 falhou: sessao continua'; end if;
  if not exists (select 1 from app.access_history where user_account_id = c_alvo_ua and metadata->>'acao' = 'usuario_excluido_com_pessoa') then
    raise exception 'T5 falhou: historico ausente'; end if;
  if exists (select 1 from app.church_people where person_id = c_alvo_pes and church_id = c_church and ended_at is null) then
    raise exception 'T5 falhou: pessoa nao foi excluida'; end if;
  v_log := v_log || ' | T5 ok (' || coalesce(v_r->>'status', '?') || ')';

  -- T6: excluir de novo não falha (conta já revogada é ignorada)
  v_r := app.v39_save_person(c_church, jsonb_build_object('id', c_alvo_pes, 'deleted', true));
  v_log := v_log || ' | T6 ok';

  raise exception 'TESTE USU_GESTAO_2 CONCLUIDO (nada foi gravado): %', v_log;
end $t$;
