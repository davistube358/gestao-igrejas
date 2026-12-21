-- PUSH_1: push no celular. TESTE: nada é gravado.
do $t$
declare v_uid uuid; v_auth uuid; v_ch uuid; v_j jsonb; v_t text; v_n int;
begin
  create table app.push_subscriptions (
    id uuid primary key default gen_random_uuid(),
    user_account_id uuid not null references app.user_accounts(id),
    endpoint text not null unique,
    p256dh text not null,
    auth_key text not null,
    user_agent text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    revoked_at timestamptz,
    revoke_reason text
  );
  alter table app.push_subscriptions enable row level security;
  revoke all on app.push_subscriptions from public, anon, authenticated;
  create index push_subscriptions_conta_idx on app.push_subscriptions (user_account_id) where revoked_at is null;

  create table private.push_cfg (
    id boolean primary key default true check (id),
    ativo boolean not null default true,
    public_key text,
    edge_url text not null,
    edge_key text not null,
    desde timestamptz not null default now(),
    ultima_chamada timestamptz
  );
  insert into private.push_cfg (edge_url, edge_key)
  select regexp_replace(edge_url, '/atend$', '/push'), edge_key from private.atend_cfg where id;

  create table private.push_sent (
    notification_id uuid primary key references app.notifications(id) on delete cascade,
    claimed_at timestamptz not null default now()
  );

  if not exists (select 1 from vault.secrets where name = 'push_chave_interna') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'push_chave_interna');
  end if;

  /* Aparelho: chamado pelo app logado. So https e servicos de push conhecidos. */
  /* Pendentes anteriores ao push: na 1a ativacao de cada conta vao os 5 mais recentes e um resumo do restante. */
  create table private.push_atraso (notification_id uuid primary key references app.notifications(id) on delete cascade);
  create table private.push_atraso_conta (
    user_account_id uuid primary key references app.user_accounts(id),
    restantes int not null default 0,
    resumo_em timestamptz,
    criado_em timestamptz not null default now()
  );

  create function app.v39_push_register(p_endpoint text, p_p256dh text, p_auth text, p_user_agent text default null)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_ua uuid := app.current_user_account_id();
  begin
    if v_ua is null or not exists (select 1 from app.user_accounts u join app.church_user_access c on c.user_account_id = u.id
        where u.id = v_ua and u.status = 'active' and c.status = 'active') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if coalesce(length(p_endpoint), 0) not between 20 and 1000
       or p_endpoint !~ '^https://(fcm\.googleapis\.com|android\.googleapis\.com|[a-z0-9.-]+\.push\.services\.mozilla\.com|[a-z0-9.-]+\.push\.apple\.com|[a-z0-9.-]+\.notify\.windows\.com)/'
       or coalesce(length(p_p256dh), 0) not between 20 and 200 or coalesce(length(p_auth), 0) not between 8 and 100 then
      perform app.raise_domain_error('PUSH_INVALID', 'Este aparelho devolveu um registro invalido');
    end if;
    insert into app.push_subscriptions (user_account_id, endpoint, p256dh, auth_key, user_agent)
    values (v_ua, p_endpoint, p_p256dh, p_auth, left(p_user_agent, 300))
    on conflict (endpoint) do update set user_account_id = excluded.user_account_id, p256dh = excluded.p256dh,
      auth_key = excluded.auth_key, user_agent = excluded.user_agent, updated_at = now(), revoked_at = null, revoke_reason = null;
    insert into private.push_atraso_conta (user_account_id) values (v_ua) on conflict do nothing;
    if found then
      with pend as (
        select n.id, row_number() over (order by n.created_at desc) as pos from app.notifications n
         where n.user_account_id = v_ua and n.status = 'unread'
           and not exists (select 1 from private.push_sent s where s.notification_id = n.id)
      ), novos as (
        insert into private.push_atraso (notification_id) select id from pend where pos <= 5 on conflict do nothing
      ), velhos as (
        insert into private.push_sent (notification_id) select id from pend where pos > 5 on conflict do nothing
      )
      update private.push_atraso_conta set restantes = (select count(*) from pend where pos > 5) where user_account_id = v_ua;
    end if;
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.v39_push_remove(p_endpoint text, p_motivo text default 'saiu do app')
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  begin
    update app.push_subscriptions set revoked_at = now(), revoke_reason = left(p_motivo, 200)
     where (p_endpoint is null or endpoint = p_endpoint) and user_account_id = app.current_user_account_id() and revoked_at is null;
    return jsonb_build_object('ok', true);
  end $f$;

  create function app.v39_push_public_key() returns text language sql stable security definer
  set search_path to 'pg_catalog', 'private' as $f$ select public_key from private.push_cfg where id and app.current_user_account_id() is not null $f$;

  /* Somente a funcao de envio (service_role). */
  create function app.v39_push_worker(p_chave text) returns jsonb language plpgsql security definer
  set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if p_chave is null or p_chave is distinct from (select decrypted_secret from vault.decrypted_secrets where name = 'push_chave_interna') then
      return jsonb_build_object('ok', false);
    end if;
    return jsonb_build_object('ok', true,
      'publicKey', (select public_key from private.push_cfg where id),
      'privateKey', (select decrypted_secret from vault.decrypted_secrets where name = 'push_vapid_private'));
  end $f$;

  create function app.v39_push_keys_set(p_public text, p_private text) returns void language plpgsql security definer
  set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    perform 1 from private.push_cfg where id and public_key is null for update;
    if not found then return; end if;
    perform vault.create_secret(p_private, 'push_vapid_private');
    update private.push_cfg set public_key = p_public where id;
  end $f$;

  /* Separa os avisos novos (uma vez cada) e devolve um envio por aparelho.
     Texto completo so para comunicado e escalas; Lar de Vida so o titulo; o resto e generico (tela bloqueada). */
  create function app.v39_push_claim(p_limite int default 100) returns jsonb language plpgsql security definer
  set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_out jsonb;
  begin
    with pend as (
      select n.id from app.notifications n, private.push_cfg c
       where c.id and c.ativo and n.status = 'unread'
         and ((n.created_at >= c.desde and n.created_at > now() - interval '12 hours')
              or exists (select 1 from private.push_atraso t where t.notification_id = n.id))
         and not exists (select 1 from private.push_sent s where s.notification_id = n.id)
         and exists (select 1 from app.push_subscriptions p where p.user_account_id = n.user_account_id and p.revoked_at is null)
       order by n.created_at limit least(greatest(p_limite, 1), 200)
    ), pego as (
      insert into private.push_sent (notification_id) select id from pend on conflict do nothing returning notification_id
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', n.id, 'endpoint', p.endpoint, 'p256dh', p.p256dh, 'auth', p.auth_key, 'urgente', n.priority = 'high',
             'titulo', case when n.notification_type = 'comunicado' or n.notification_type ~ '^(kids_escala|kids_lembrete|min_)'
                              or n.notification_type ~ '^lar_de_vida' then n.title else '2Gather' end,
             'corpo', case when n.notification_type = 'comunicado' or n.notification_type ~ '^(kids_escala|kids_lembrete|min_)'
                           then left(n.body, 180) else 'Você tem um novo aviso. Toque para abrir.' end)), '[]'::jsonb)
      into v_out
      from pego g join app.notifications n on n.id = g.notification_id
      join app.user_accounts u on u.id = n.user_account_id and u.status = 'active'
      join app.church_user_access a on a.user_account_id = u.id and a.church_id = n.church_id and a.status = 'active'
      join app.push_subscriptions p on p.user_account_id = n.user_account_id and p.revoked_at is null;
    with r as (
      update private.push_atraso_conta t set resumo_em = now() from private.push_cfg c
       where c.id and c.ativo and t.restantes > 0 and t.resumo_em is null
         and exists (select 1 from app.push_subscriptions p where p.user_account_id = t.user_account_id and p.revoked_at is null)
      returning t.user_account_id, t.restantes
    )
    select v_out || coalesce(jsonb_agg(jsonb_build_object(
             'id', 'atraso-' || r.user_account_id, 'endpoint', p.endpoint, 'p256dh', p.p256dh, 'auth', p.auth_key, 'urgente', false,
             'titulo', '2Gather', 'corpo', 'Você tem mais ' || r.restantes || ' aviso(s) não lido(s). Toque para abrir.')), '[]'::jsonb)
      into v_out
      from r join app.push_subscriptions p on p.user_account_id = r.user_account_id and p.revoked_at is null;
    return v_out;
  end $f$;

  create function app.v39_push_dead(p_endpoints text[]) returns void language sql security definer
  set search_path to 'pg_catalog', 'app' as $f$
    update app.push_subscriptions set revoked_at = now(), revoke_reason = 'aparelho nao existe mais'
     where endpoint = any (p_endpoints) and revoked_at is null $f$;

  create function private.push_tick() returns text language plpgsql security definer
  set search_path to 'pg_catalog', 'app', 'private', 'extensions' as $f$
  declare c private.push_cfg; v_key text;
  begin
    select * into c from private.push_cfg where id;
    if not found or not c.ativo then return 'desligado'; end if;
    if c.public_key is not null and not exists (
         select 1 from app.notifications n where n.status = 'unread'
            and ((n.created_at >= c.desde and n.created_at > now() - interval '12 hours')
                 or exists (select 1 from private.push_atraso t where t.notification_id = n.id))
            and not exists (select 1 from private.push_sent s where s.notification_id = n.id)
            and exists (select 1 from app.push_subscriptions p where p.user_account_id = n.user_account_id and p.revoked_at is null))
       and not exists (select 1 from private.push_atraso_conta t where t.restantes > 0 and t.resumo_em is null) then
      return 'sem_trabalho';
    end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'push_chave_interna';
    perform net.http_post(url := c.edge_url, body := '{}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key, 'Authorization', 'Bearer ' || c.edge_key, 'x-push-chave', v_key),
      timeout_milliseconds := 25000);
    update private.push_cfg set ultima_chamada = now() where id;
    return 'chamou';
  end $f$;

  revoke all on function app.v39_push_register(text, text, text, text), app.v39_push_remove(text, text), app.v39_push_public_key(),
    app.v39_push_worker(text), app.v39_push_keys_set(text, text), app.v39_push_claim(int), app.v39_push_dead(text[]), private.push_tick()
    from public, anon, authenticated;
  grant execute on function app.v39_push_register(text, text, text, text), app.v39_push_remove(text, text), app.v39_push_public_key() to authenticated;
  grant execute on function app.v39_push_worker(text), app.v39_push_keys_set(text, text), app.v39_push_claim(int), app.v39_push_dead(text[]) to service_role;
  select u.id, u.auth_user_id, a.church_id into v_uid, v_auth, v_ch from app.user_accounts u
    join app.church_user_access a on a.user_account_id = u.id and a.status = 'active'
    join app.churches c on c.id = a.church_id and c.name ilike '%Demonstra%'
   where u.status = 'active' and u.auth_user_id is not null limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  begin perform app.v39_push_register('https://exemplo.invalido/xxxxxxxxxxxxxxxx', repeat('a', 87), repeat('b', 22));
    raise exception 'FALHOU T1';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, status, created_at)
  select v_ch, v_uid, 'comunicado', 'TESTE antigo ' || g, 'texto', 'unread', now() - interval '3 days' - g * interval '1 minute' from generate_series(1, 7) g;
  select greatest(count(*) - 5, 0) into v_n from app.notifications where user_account_id = v_uid and status = 'unread';
  perform app.v39_push_register('https://fcm.googleapis.com/fcm/send/TESTE-PUSH-1', repeat('a', 87), repeat('b', 22));
  v_j := app.v39_push_claim(200);
  if jsonb_array_length(v_j) <> 6 then raise exception 'FALHOU T10 %', jsonb_array_length(v_j); end if;
  if v_j::text not like '%mais ' || v_n || ' aviso%' then raise exception 'FALHOU T11 resumo'; end if;
  perform app.v39_push_register('https://fcm.googleapis.com/fcm/send/TESTE-PUSH-1', repeat('a', 87), repeat('b', 22));
  if jsonb_array_length(app.v39_push_claim(200)) <> 0 then raise exception 'FALHOU T12 repetiu atraso'; end if;
  update private.push_cfg set desde = now() - interval '1 minute';
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status)
  values (v_ch, v_uid, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável', 'O Lar de Vida de Fulano de Teste...', 'high', 'unread');
  v_j := app.v39_push_claim(200);
  if jsonb_array_length(v_j) < 1 then raise exception 'FALHOU T2 %', v_j; end if;
  if v_j::text like '%Fulano de Teste%' then raise exception 'FALHOU T3 nome na tela bloqueada'; end if;
  if jsonb_array_length(app.v39_push_claim(200)) <> 0 then raise exception 'FALHOU T4 repetiu'; end if;
  perform app.v39_push_keys_set('PUB_TESTE', 'PRIV_TESTE');
  if (app.v39_push_worker('errada')->>'ok')::boolean then raise exception 'FALHOU T5'; end if;
  select decrypted_secret into v_t from vault.decrypted_secrets where name = 'push_chave_interna';
  if app.v39_push_worker(v_t)->>'privateKey' <> 'PRIV_TESTE' then raise exception 'FALHOU T6'; end if;
  perform app.v39_push_register('https://fcm.googleapis.com/fcm/send/TESTE-PUSH-2', repeat('a', 87), repeat('b', 22));
  perform app.v39_push_remove(null);
  if exists (select 1 from app.push_subscriptions where revoked_at is null) then raise exception 'FALHOU T9'; end if;
  perform app.v39_push_register('https://fcm.googleapis.com/fcm/send/TESTE-PUSH-1', repeat('a', 87), repeat('b', 22));
  perform app.v39_push_dead(array['https://fcm.googleapis.com/fcm/send/TESTE-PUSH-1']);
  if exists (select 1 from app.push_subscriptions where revoked_at is null) then raise exception 'FALHOU T7'; end if;
  if has_function_privilege('authenticated', 'app.v39_push_claim(int)', 'execute') then raise exception 'FALHOU T8 grant'; end if;
  raise exception 'TESTE PUSH_1 CONCLUIDO (nada foi gravado): T1-T12 ok';
end $t$;
