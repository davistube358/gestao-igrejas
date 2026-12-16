-- LOGIN_EMAIL_1 (16/12/2026): entrar com o usuário OU com o e-mail de login, com a mesma senha.
--   Muita gente digitava o e-mail no campo Usuário. Usuário nunca tem "@" (app.is_valid_username), então
--   texto com "@" é tratado como e-mail; sem "@", tudo igual ao de hoje.
--   private.v39_login_resolve: e-mail -> usuário (conta do app pelo e-mail do Supabase Auth; sem conta, o último
--   pedido de acesso com esse e-mail). A senha continua conferida pelo Supabase Auth na Edge "auth".
--   app.edge_login_precheck e app.edge_login_register_event passam a usar o resolve; o resto não muda.
--   Vale também para "Reenviar confirmação" e "Já tenho usuário e senha" (Google), que usam o mesmo precheck.
--   Nada é apagado. Sem mudança de tabela.

begin;

create or replace function private.v39_login_resolve(p_login text)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'app', 'auth', 'private'
as $function$
declare
  v_mail text := lower(trim(coalesce(p_login, '')));
  v_user text;
begin
  if v_mail = '' then return null; end if;
  if position('@' in v_mail) = 0 then
    return app.normalize_username(p_login);
  end if;
  select ua.username into v_user
    from app.user_accounts ua join auth.users u on u.id = ua.auth_user_id
   where lower(u.email::text) = v_mail
   limit 1;
  if v_user is not null then return v_user; end if;
  select ar.requested_username into v_user
    from app.access_requests ar
   where lower(ar.email) = v_mail and ar.requested_auth_user_id is not null and ar.requested_username is not null
   order by ar.requested_at desc
   limit 1;
  return v_user;
end;
$function$;

revoke all on function private.v39_login_resolve(text) from public, anon, authenticated;

create or replace function app.edge_login_precheck(p_username text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'app', 'auth', 'private'
as $function$
declare
  v_username text := private.v39_login_resolve(p_username);   -- LOGIN_EMAIL_1: usuário ou e-mail de login
  v_ua       app.user_accounts%rowtype;
  v_req      app.access_requests%rowtype;
  v_locked   timestamptz;
  v_email    text;
begin
  if v_username is null or not coalesce(app.is_valid_username(v_username), false) then
    return jsonb_build_object('state', 'unknown');
  end if;
  select * into v_ua from app.user_accounts where username = v_username;
  if found then
    select u.email::text into v_email from auth.users u where u.id = v_ua.auth_user_id;
    if v_ua.status = 'active' then
      select s.locked_until into v_locked from private.auth_login_state s where s.user_account_id = v_ua.id;
      if v_locked is not null and v_locked > now() then
        insert into private.auth_login_events(user_account_id, event_type) values (v_ua.id, 'locked');
        return jsonb_build_object('state', 'locked', 'user_account_id', v_ua.id);
      end if;
      if v_locked is not null then
        update private.auth_login_state set failed_attempts = 0, locked_until = null, updated_at = now()
         where user_account_id = v_ua.id;
      end if;
      if not exists (select 1 from app.church_user_access cua
                      where cua.user_account_id = v_ua.id and cua.status = 'active'
                        and (cua.ended_at is null or cua.ended_at > now())) then
        return jsonb_build_object('state', 'blocked', 'user_account_id', v_ua.id,
                                  'auth_user_id', v_ua.auth_user_id, 'login_email', v_email);
      end if;
      return jsonb_build_object('state', 'active', 'user_account_id', v_ua.id, 'auth_user_id', v_ua.auth_user_id,
                                'login_email', v_email, 'must_change_password', v_ua.must_change_password);
    elsif v_ua.status = 'pending' then
      return jsonb_build_object('state', 'pending', 'user_account_id', v_ua.id,
                                'auth_user_id', v_ua.auth_user_id, 'login_email', v_email);
    else
      return jsonb_build_object('state', 'blocked', 'user_account_id', v_ua.id,
                                'auth_user_id', v_ua.auth_user_id, 'login_email', v_email);
    end if;
  end if;
  select * into v_req from app.access_requests where requested_username = v_username order by requested_at desc limit 1;
  if found and v_req.requested_auth_user_id is not null then
    return jsonb_build_object(
      'state', case when v_req.status in ('pending', 'under_review', 'correction_requested') then 'pending'
                    when v_req.status in ('rejected', 'cancelled') then 'refused' else 'unknown' end,
      'auth_user_id', v_req.requested_auth_user_id, 'login_email', v_req.email);
  end if;
  return jsonb_build_object('state', 'unknown');
end;
$function$;

create or replace function app.edge_login_register_event(p_username text, p_motivo text, p_church_id uuid default null::uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
-- LOG_1C: registra em app.v39_app_events (kind login_falhou) as recusas de login que o LOG_1B não pega.
--   p_motivo: email_nao_confirmado | usuario_inexistente | cadastro_pendente | cadastro_recusado | conta_bloqueada | conta_travada
--   Conta existente: uma linha por igreja com acesso ativo; sem acesso ativo, a igreja do último pedido de acesso.
--   Só pedido de acesso (sem conta): a igreja do pedido.
--   Usuário inexistente: só na igreja p_church_id (a configurada na Edge), com o usuário mascarado, no máximo 30 por hora.
--   Nunca dá erro para a Edge: qualquer falha aqui é ignorada.
-- LOGIN_EMAIL_1: p_username pode ser o e-mail de login (resolvido para o usuário); o digitado mascarado segue o texto original.
declare
  v_user text := private.v39_login_resolve(p_username);
  v_dig  text := app.normalize_username(p_username);
  v_ua uuid; v_ua_status text;
  v_req_church uuid;
  v_det text; v_n int := 0;
begin
  if p_motivo is null or p_motivo not in ('email_nao_confirmado', 'usuario_inexistente', 'cadastro_pendente',
                                          'cadastro_recusado', 'conta_bloqueada', 'conta_travada') then
    return;
  end if;

  begin
    v_det := case p_motivo
      when 'email_nao_confirmado' then 'e-mail ainda não confirmado'
      when 'usuario_inexistente'  then 'usuário não encontrado'
      when 'cadastro_pendente'    then 'cadastro aguardando liberação'
      when 'cadastro_recusado'    then 'cadastro recusado'
      when 'conta_bloqueada'      then 'conta sem acesso ativo'
      when 'conta_travada'        then 'conta travada por tentativas (10 minutos)'
    end;

    if p_motivo = 'usuario_inexistente' then
      if p_church_id is null or not exists (select 1 from app.churches c where c.id = p_church_id and c.status = 'active') then
        return;
      end if;
      if (select count(*) from app.v39_app_events e
           where e.church_id = p_church_id and e.kind = 'login_falhou' and e.user_account_id is null
             and e.detail like 'usuário não encontrado%' and e.occurred_at > now() - interval '1 hour') >= 30 then
        return;   -- trava contra robô enchendo a tabela
      end if;
      perform private.v39_app_events_servico(p_church_id, null, 'login_falhou',
        v_det || ' · digitado: ' || coalesce(left(v_dig, 2), '') || repeat('*', greatest(coalesce(length(v_dig), 0) - 2, 0)), null);
      return;
    end if;

    if v_user is null then return; end if;

    select ua.id, ua.status into v_ua, v_ua_status from app.user_accounts ua where ua.username = v_user;
    select ar.church_id into v_req_church from app.access_requests ar
     where ar.requested_username = v_user order by ar.requested_at desc limit 1;

    if v_ua is not null then
      with ins as (
        select private.v39_app_events_servico(a.church_id, v_ua, 'login_falhou', v_det, null) ok
          from app.church_user_access a
         where a.user_account_id = v_ua and a.status = 'active' and (a.ended_at is null or a.ended_at > now())
      ) select count(*) into v_n from ins;
      if v_n = 0 and v_req_church is not null then
        perform private.v39_app_events_servico(v_req_church, v_ua, 'login_falhou', v_det, null);
      end if;
    elsif v_req_church is not null then
      -- sem conta ainda: a lista não tem como mostrar o usuário pela conta, então vai no texto
      perform private.v39_app_events_servico(v_req_church, null, 'login_falhou', v_det || ' · usuário ' || v_user, null);
    end if;
  exception when others then
    null;
  end;
end
$function$;

commit;
