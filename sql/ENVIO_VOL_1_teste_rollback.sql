-- ENVIO_VOL_1: teste com rollback (nada e gravado).
-- ENVIO_VOL_1: volume de mensagens por dia na Agenda de envios e limite diário diferente para um dia escolhido.
-- O limite padrão do número (app.atend_channels.daily_auto_limit) não muda; a exceção vale só para a data.
-- Nada é apagado: trocar ou remover a exceção encerra a linha anterior (replaced_at).
create table app.atend_day_limits (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  day date not null,
  daily_limit integer not null check (daily_limit between 1 and 1000),
  reason text not null,
  created_at timestamptz not null default now(),
  created_by_user_account_id uuid not null references app.user_accounts(id),
  replaced_at timestamptz,
  replaced_by_user_account_id uuid references app.user_accounts(id)
);
create unique index atend_day_limits_ativo on app.atend_day_limits (church_id, day) where replaced_at is null;
alter table app.atend_day_limits enable row level security;
revoke all on app.atend_day_limits from public, anon, authenticated;

create function private.atend_church_today(p_church_id uuid) returns date
language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
  select (now() at time zone coalesce((select nullif(timezone, '') from app.churches where id = p_church_id), 'America/Sao_Paulo'))::date
$f$;

create function private.atend_day_limit(p_church_id uuid, p_day date, p_padrao integer) returns integer
language sql stable security definer set search_path to 'pg_catalog', 'app' as $f$
  select coalesce((select d.daily_limit from app.atend_day_limits d
                    where d.church_id = p_church_id and d.day = p_day and d.replaced_at is null), p_padrao)
$f$;
revoke all on function private.atend_church_today(uuid) from public, anon, authenticated;
revoke all on function private.atend_day_limit(uuid, date, integer) from public, anon, authenticated;

-- o envio passa a usar o limite do dia (troca só o trecho do limite nas duas funções)
do $p$
declare d text; n text;
begin
  d := pg_get_functiondef('private.atend_broadcast_run()'::regprocedure);
  n := replace(d, 'least(100, k.daily_auto_limit - (',
                  'least(100, private.atend_day_limit(b.church_id, private.atend_church_today(b.church_id), k.daily_auto_limit) - (');
  if n = d then raise exception 'ENVIO_VOL_1: trecho do limite nao encontrado em atend_broadcast_run'; end if;
  execute n;
  d := pg_get_functiondef('app.edge_atend_enqueue_auto(uuid,text,uuid,text,text,timestamptz)'::regprocedure);
  n := replace(d, 'if v_n >= k.daily_auto_limit then',
                  'if v_n >= private.atend_day_limit(p_church_id, private.atend_church_today(p_church_id), k.daily_auto_limit) then');
  if n = d then raise exception 'ENVIO_VOL_1: trecho do limite nao encontrado em edge_atend_enqueue_auto'; end if;
  execute n;
end $p$;

/* Volume por dia: enviadas = o que já consumiu o limite; programadas = quem ainda vai entrar na fila
   (comunicados agendados ou enviando, por WhatsApp). p_ignore tira um comunicado da conta (o que está em edição).
   Envios automáticos dos módulos não têm previsão. */
create function app.atend_volume(p_church_id uuid, p_ignore uuid default null) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_tz text; v_hoje date; v_lim integer; v_dias jsonb;
begin
  select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = p_church_id;
  v_hoje := private.atend_church_today(p_church_id);
  select daily_auto_limit into v_lim from app.atend_channels
   where church_id = p_church_id and is_active and provider <> 'simulador'
   order by (connection_status = 'connected') desc, created_at limit 1;
  with env as (
    select (s.created_at at time zone v_tz)::date dia, count(*)::int n from app.atend_auto_sends s
     where s.church_id = p_church_id and s.created_at > now() - interval '62 days' group by 1),
  prog as (
    select greatest((b.scheduled_at at time zone v_tz)::date, v_hoje) dia, count(*)::int n
      from app.atend_broadcasts b
      cross join lateral private.atend_broadcast_people(b.church_id, b.audience, b.audience_ref, b.audience_people) x(pid)
      cross join lateral private.atend_person_phone(x.pid) f
     where b.church_id = p_church_id and b.status in ('scheduled','sending') and 'whatsapp' = any (b.channels)
       and b.id is distinct from p_ignore and f.digits is not null and f.allowed
       and not exists (select 1 from app.atend_broadcast_recipients r where r.broadcast_id = b.id and r.person_id = x.pid)
       and not exists (select 1 from app.atend_contacts ct where ct.church_id = p_church_id and ct.opted_out_at is not null
                          and private.atend_phone_keys(ct.phone_digits) && private.atend_phone_keys(f.digits))
     group by 1),
  exc as (select d.day dia, d.daily_limit lim from app.atend_day_limits d
           where d.church_id = p_church_id and d.replaced_at is null and d.day > v_hoje - 62),
  dias as (select dia from env union select dia from prog union select dia from exc)
  select coalesce(jsonb_object_agg(to_char(dias.dia, 'YYYY-MM-DD'), jsonb_build_object(
           'enviadas', coalesce(env.n, 0), 'programadas', coalesce(prog.n, 0),
           'limite', coalesce(exc.lim, v_lim), 'ajustado', exc.lim is not null)), '{}'::jsonb)
    into v_dias
    from dias left join env using (dia) left join prog using (dia) left join exc using (dia);
  return jsonb_build_object('limite', v_lim, 'hoje', to_char(v_hoje, 'YYYY-MM-DD'), 'dias', v_dias,
    'usadas24h', (select count(*) from app.atend_auto_sends where church_id = p_church_id and created_at > now() - interval '24 hours'));
end $f$;

create function app.atend_day_limit_set(p_church_id uuid, p_day date, p_limit integer, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_r text := left(btrim(coalesce(p_reason, '')), 300);
begin
  if length(v_r) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  if p_day is null or p_day < private.atend_church_today(p_church_id) then
    perform app.raise_domain_error('DAY_INVALID', 'Escolha hoje ou um dia futuro'); end if;
  if p_limit is not null and p_limit not between 1 and 1000 then
    perform app.raise_domain_error('LIMIT_INVALID', 'Limite de 1 a 1000'); end if;
  update app.atend_day_limits set replaced_at = now(), replaced_by_user_account_id = v_me
   where church_id = p_church_id and day = p_day and replaced_at is null;
  if p_limit is not null then
    insert into app.atend_day_limits (church_id, day, daily_limit, reason, created_by_user_account_id)
    values (p_church_id, p_day, p_limit, v_r, v_me);
  end if;
  perform private.atend_log(p_church_id, 'settings', p_church_id, 'day_limit', v_r, jsonb_build_object('dia', p_day, 'limite', p_limit));
  return jsonb_build_object('ok', true, 'dia', p_day, 'limite', p_limit);
end $f$;
revoke all on function app.atend_volume(uuid, uuid) from public, anon;
revoke all on function app.atend_day_limit_set(uuid, date, integer, text) from public, anon;
grant execute on function app.atend_volume(uuid, uuid) to authenticated;
grant execute on function app.atend_day_limit_set(uuid, date, integer, text) to authenticated;

do $t$
declare c uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; au text; r jsonb; v_hoje date; v_lim int; a int; b int; v_usadas int; v_bc uuid; v_q int;
begin
  select ua.auth_user_id::text into au from app.user_accounts ua where ua.id = '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  if au is null then raise exception 'T0 FALHOU: usuario de teste ausente'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', au, true);
  v_hoje := private.atend_church_today(c);
  r := app.atend_volume(c);
  v_lim := (r ->> 'limite')::int; v_usadas := (r ->> 'usadas24h')::int;
  if v_lim is null or r -> 'dias' is null then raise exception 'T1 FALHOU: %', r; end if;
  a := coalesce((r #>> array['dias', v_hoje::text, 'programadas'])::int, 0);
  perform app.atend_day_limit_set(c, v_hoje, 400, 'teste');
  r := app.atend_volume(c);
  if (r #>> array['dias', v_hoje::text, 'limite'])::int <> 400 or not (r #>> array['dias', v_hoje::text, 'ajustado'])::boolean then raise exception 'T2 FALHOU'; end if;
  if private.atend_day_limit(c, v_hoje, v_lim) <> 400 or private.atend_day_limit(c, v_hoje + 1, v_lim) <> v_lim then raise exception 'T3 FALHOU'; end if;
  perform app.atend_day_limit_set(c, v_hoje, 450, 'teste 2');
  select count(*) into b from app.atend_day_limits where church_id = c and day = v_hoje;
  if b <> 2 or private.atend_day_limit(c, v_hoje, v_lim) <> 450 then raise exception 'T4 FALHOU: historico'; end if;
  perform app.atend_day_limit_set(c, v_hoje, null, 'voltar ao padrao');
  if private.atend_day_limit(c, v_hoje, v_lim) <> v_lim then raise exception 'T5 FALHOU'; end if;
  begin perform app.atend_day_limit_set(c, v_hoje - 1, 200, 'passado'); raise exception 'T6 FALHOU';
  exception when others then if sqlerrm like 'T6%' then raise; end if; end;
  begin perform app.atend_day_limit_set(c, v_hoje, 5000, 'alto demais'); raise exception 'T7 FALHOU';
  exception when others then if sqlerrm like 'T7%' then raise; end if; end;
  -- envio respeita a excecao: com limite do dia igual ao ja usado, nada entra na fila
  if v_usadas > 0 then
    perform app.atend_day_limit_set(c, v_hoje, greatest(1, v_usadas), 'travar');
    select count(*) into a from app.atend_broadcast_recipients where church_id = c;
    perform private.atend_broadcast_run();
    select count(*) into b from app.atend_broadcast_recipients where church_id = c;
    if b <> a then raise exception 'T8 FALHOU: enfileirou % acima do limite', b - a; end if;
  end if;
  -- sem login nao passa
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  begin perform app.atend_volume(c); raise exception 'T9 FALHOU';
  exception when others then if sqlerrm like 'T9%' then raise; end if; end;
  begin perform app.atend_day_limit_set(c, v_hoje, 200, 'sem login'); raise exception 'T10 FALHOU';
  exception when others then if sqlerrm like 'T10%' then raise; end if; end;
  raise exception 'TESTE ENVIO_VOL_1 CONCLUIDO (nada foi gravado): T1-T10 ok; limite %, usadas 24h %, programadas hoje %', v_lim, v_usadas, coalesce((r #>> array['dias', v_hoje::text, 'programadas'])::int, 0);
end $t$;
