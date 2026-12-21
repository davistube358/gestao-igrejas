-- EMAIL_AVISOS_2: teto diario de 50 e-mails de aviso (o resto fica para o dia seguinte).
do $a$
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
end $a$;
