-- EMAIL_AVISOS_2: teto diario de 50 e-mails de aviso. TESTE: nada e gravado.
do $t$
declare v_uid uuid; v_ch uuid;
begin
  alter table private.email_aviso_cfg add column teto_dia int not null default 50;

  create or replace function app.v39_email_avisos_claim(p_limite int default 20) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_out jsonb; v_resta int;
  begin
    /* teto diario (dia de Sao Paulo): 1 pessoa com envio hoje = 1 e-mail */
    select greatest(c.teto_dia - (select count(distinct e.user_account_id) from private.email_aviso_enviado e
             where (e.enviado_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date), 0)::int
      into v_resta from private.email_aviso_cfg c where c.id;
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
      select user_account_id from pend group by user_account_id order by min(created_at) limit least(greatest(p_limite, 1), 50, coalesce(v_resta, 0))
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
  select u.id, a.church_id into v_uid, v_ch from app.user_accounts u
    join app.church_user_access a on a.user_account_id = u.id and a.status = 'active'
    join auth.users au on au.id = u.auth_user_id and au.email_confirmed_at is not null and au.email !~* '\.(local|invalid|test)$'
   where u.status = 'active' and not exists (select 1 from app.email_aviso_pref p where p.user_account_id = u.id and not p.enabled)
     and not exists (select 1 from private.email_aviso_enviado e where e.user_account_id = u.id) limit 1;
  update private.email_aviso_cfg set desde = now() - interval '3 days';
  update app.notifications set status = 'read', read_at = now() where status = 'unread';
  insert into app.notifications (church_id, user_account_id, notification_type, title, body, priority, status, created_at)
  values (v_ch, v_uid, 'lar_de_vida_atraso', 'TESTE teto', 'x', 'high', 'unread', now() - interval '25 hours');
  update private.email_aviso_cfg set teto_dia = 0;
  if jsonb_array_length(app.v39_email_avisos_claim(20)) <> 0 then raise exception 'FALHOU C1 teto zero enviou'; end if;
  update private.email_aviso_cfg set teto_dia = 50;
  if jsonb_array_length(app.v39_email_avisos_claim(20)) <> 1 then raise exception 'FALHOU C2'; end if;
  if has_function_privilege('authenticated', 'app.v39_email_avisos_claim(int)', 'execute') then raise exception 'FALHOU C3 grant'; end if;
  raise exception 'TESTE EMAIL_AVISOS_2 CONCLUIDO (nada foi gravado): C1-C3 ok';
end $t$;
