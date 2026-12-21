-- EMAIL_AVISOS_1: e-mail dos avisos importantes. TESTE: nada é gravado.
do $t$
declare v_uid uuid; v_auth uuid; v_ch uuid; v_j jsonb;
begin
  /* EMAIL_AVISOS_1: resumo por e-mail dos avisos importantes nao lidos apos 24h. */
  create table private.email_aviso_cfg (
    id boolean primary key default true check (id),
    ativo boolean not null default true,
    horas int not null default 24,
    desde timestamptz not null default now()
  );
  insert into private.email_aviso_cfg default values;
  create table private.email_aviso_enviado (
    notification_id uuid primary key references app.notifications(id) on delete cascade,
    user_account_id uuid not null,
    enviado_em timestamptz not null default now()
  );
  create index email_aviso_enviado_conta_idx on private.email_aviso_enviado (user_account_id, enviado_em);
  create table app.email_aviso_pref (
    user_account_id uuid primary key references app.user_accounts(id),
    enabled boolean not null,
    updated_at timestamptz not null default now()
  );
  alter table app.email_aviso_pref enable row level security;
  revoke all on app.email_aviso_pref from public, anon, authenticated;

  /* A propria pessoa consulta (sem parametro) ou liga/desliga. */
  create function app.v39_email_pref(p_enabled boolean default null) returns boolean
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_ua uuid := app.current_user_account_id();
  begin
    if v_ua is null or not exists (select 1 from app.user_accounts u join app.church_user_access c on c.user_account_id = u.id
        where u.id = v_ua and u.status = 'active' and c.status = 'active') then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if p_enabled is not null then
      insert into app.email_aviso_pref (user_account_id, enabled) values (v_ua, p_enabled)
      on conflict (user_account_id) do update set enabled = excluded.enabled, updated_at = now();
    end if;
    return coalesce((select enabled from app.email_aviso_pref where user_account_id = v_ua), true);
  end $f$;

  /* Somente a funcao de envio: 1 e-mail por pessoa por dia, com os pendentes. Titulos sem nomes. */
  create function app.v39_email_avisos_claim(p_limite int default 20) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_out jsonb;
  begin
    with pend as (
      select n.id, n.user_account_id, n.created_at, au.email,
             case when n.notification_type ~ '^(lar_de_vida|kids_escala)' then n.title else 'Aviso importante' end as titulo
        from app.notifications n
        join private.email_aviso_cfg c on c.id and c.ativo
        join app.user_accounts u on u.id = n.user_account_id and u.status = 'active'
        join auth.users au on au.id = u.auth_user_id and au.email_confirmed_at is not null and au.email !~* '\.(local|invalid|test)$'
       where n.status = 'unread' and n.priority = 'high' and n.notification_type <> 'kids_lembrete'
         and n.created_at >= c.desde and n.created_at <= now() - make_interval(hours => c.horas) and n.created_at > now() - interval '7 days'
         and exists (select 1 from app.church_user_access a where a.user_account_id = u.id and a.church_id = n.church_id and a.status = 'active')
         and not exists (select 1 from app.email_aviso_pref p where p.user_account_id = u.id and not p.enabled)
         and not exists (select 1 from private.email_aviso_enviado e where e.notification_id = n.id)
         and not exists (select 1 from private.email_aviso_enviado e where e.user_account_id = u.id and e.enviado_em > now() - interval '23 hours')
    ), contas as (
      select user_account_id from pend group by user_account_id order by min(created_at) limit least(greatest(p_limite, 1), 50)
    ), pego as (
      insert into private.email_aviso_enviado (notification_id, user_account_id)
      select p.id, p.user_account_id from pend p join contas using (user_account_id)
      on conflict do nothing returning notification_id
    ), grupo as (
      select p.email, array_agg(p.id) as ids, count(*) as total, (array_agg(p.titulo order by p.created_at desc))[1:8] as titulos
        from pend p join pego g on g.notification_id = p.id group by p.email
    )
    select coalesce(jsonb_agg(jsonb_build_object('email', email, 'ids', ids, 'total', total, 'titulos', titulos)), '[]'::jsonb) into v_out from grupo;
    return v_out;
  end $f$;

  /* Falhou o envio: devolve os avisos para a proxima rodada. */
  create function app.v39_email_avisos_undo(p_ids uuid[]) returns void
  language sql security definer set search_path to 'pg_catalog', 'private' as $f$
    delete from private.email_aviso_enviado where notification_id = any (p_ids) $f$;

  create function private.email_avisos_tick() returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private', 'extensions' as $f$
  declare c private.push_cfg; v_key text; v_hora int := extract(hour from now() at time zone 'America/Sao_Paulo');
  begin
    if v_hora < 8 or v_hora >= 20 then return 'fora_do_horario'; end if;
    if not exists (select 1 from private.email_aviso_cfg where id and ativo) then return 'desligado'; end if;
    select * into c from private.push_cfg where id;
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'push_chave_interna';
    perform net.http_post(url := c.edge_url, body := jsonb_build_object('canal', 'email'),
      headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', c.edge_key, 'Authorization', 'Bearer ' || c.edge_key, 'x-push-chave', v_key),
      timeout_milliseconds := 25000);
    return 'chamou';
  end $f$;

  revoke all on function app.v39_email_pref(boolean), app.v39_email_avisos_claim(int), app.v39_email_avisos_undo(uuid[]), private.email_avisos_tick()
    from public, anon, authenticated;
  grant execute on function app.v39_email_pref(boolean) to authenticated;
  grant execute on function app.v39_email_avisos_claim(int), app.v39_email_avisos_undo(uuid[]) to service_role;
  select u.id, u.auth_user_id, a.church_id into v_uid, v_auth, v_ch from app.user_accounts u
    join app.church_user_access a on a.user_account_id = u.id and a.status = 'active'
    join auth.users au on au.id = u.auth_user_id and au.email_confirmed_at is not null and au.email !~* '\.(local|invalid|test)$'
   where u.status = 'active' limit 1;
  update private.email_aviso_cfg set desde = now() - interval '3 days';
  update app.notifications set status = 'read', read_at = now() where status = 'unread';
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status, created_at) values
    (v_ch, v_uid, 'lar_de_vida_distribuicao', 'Lar de Vida sem responsável', 'Fulano de Teste', 'high', 'unread', now() - interval '25 hours'),
    (v_ch, v_uid, 'kids_lembrete', 'Lembrete', 'x', 'high', 'unread', now() - interval '25 hours'),
    (v_ch, v_uid, 'comunicado', 'Comunicado comum', 'x', 'normal', 'unread', now() - interval '25 hours'),
    (v_ch, v_uid, 'lar_de_vida_atraso', 'Recente', 'x', 'high', 'unread', now() - interval '1 hour');
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  if not app.v39_email_pref() then raise exception 'FALHOU E1'; end if;
  if app.v39_email_pref(false) then raise exception 'FALHOU E2'; end if;
  if jsonb_array_length(app.v39_email_avisos_claim(20)) <> 0 then raise exception 'FALHOU E3 desligado recebeu'; end if;
  perform app.v39_email_pref(true);
  v_j := app.v39_email_avisos_claim(20);
  if jsonb_array_length(v_j) <> 1 or (v_j->0->>'total')::int <> 1 then raise exception 'FALHOU E4 %', v_j; end if;
  if v_j::text like '%Fulano%' then raise exception 'FALHOU E5 nome no e-mail'; end if;
  if jsonb_array_length(app.v39_email_avisos_claim(20)) <> 0 then raise exception 'FALHOU E6 repetiu'; end if;
  perform app.v39_email_avisos_undo(array(select jsonb_array_elements_text(v_j->0->'ids')::uuid));
  if jsonb_array_length(app.v39_email_avisos_claim(20)) <> 1 then raise exception 'FALHOU E7 undo'; end if;
  if has_function_privilege('authenticated', 'app.v39_email_avisos_claim(int)', 'execute') then raise exception 'FALHOU E8 grant'; end if;
  raise exception 'TESTE EMAIL_AVISOS_1 CONCLUIDO (nada foi gravado): E1-E8 ok';
end $t$;
