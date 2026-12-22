-- USO_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
begin;
do $a$
begin
  if to_regclass('app.v39_app_uso') is not null then
    raise exception 'USO_1 ABORTADO: ja aplicado (app.v39_app_uso existe)';
  end if;
  if to_regclass('app.v39_app_events') is null or to_regprocedure('private.v39_perfis_need_master(uuid)') is null then
    raise exception 'USO_1 ABORTADO: falta o LOG_1';
  end if;

  create table app.v39_app_uso (
    church_id uuid not null references app.churches(id),
    user_account_id uuid not null references app.user_accounts(id),
    dia date not null,
    primeiro_em timestamptz not null default now(),
    ultimo_em timestamptz not null default now(),
    aberturas integer not null default 1,
    instalado boolean not null default false,
    build text check (char_length(build) <= 60),
    device text check (char_length(device) <= 120),
    primary key (church_id, user_account_id, dia)
  );
  comment on table app.v39_app_uso is 'USO_1: um registro por pessoa por dia em que abriu o app (mesmo ja logada). Leitura so do Master (app.v39_uso_resumo). Guarda de 90 dias (private.v39_app_events_limpar).';
  create index v39_app_uso_church_dia_idx on app.v39_app_uso (church_id, dia desc);
  alter table app.v39_app_uso enable row level security;   -- sem policy: so as funcoes abaixo leem e gravam
  revoke all on app.v39_app_uso from public, anon, authenticated;

  create or replace function app.v39_uso_registrar(p_church_id uuid, p_build text default null, p_device text default null,
                                                   p_instalado boolean default false)
  returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := app.current_user_account_id();
  begin
    if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ativo a esta igreja');
    end if;
    insert into app.v39_app_uso as u (church_id, user_account_id, dia, instalado, build, device)
    values (p_church_id, v_me, (now() at time zone 'America/Sao_Paulo')::date, coalesce(p_instalado, false),
            nullif(left(trim(coalesce(p_build, '')), 60), ''), nullif(left(private.v39_log_limpa(p_device), 120), ''))
    on conflict (church_id, user_account_id, dia) do update
      set ultimo_em = now(), aberturas = least(u.aberturas + 1, 10000), instalado = u.instalado or excluded.instalado,
          build = coalesce(excluded.build, u.build), device = coalesce(excluded.device, u.device);
    return true;
  end $f$;

  create or replace function app.v39_uso_resumo(p_church_id uuid, p_dias integer default 14)
  returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_dias integer := least(greatest(coalesce(p_dias, 14), 1), 90);
          v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  begin
    perform private.v39_perfis_need_master(p_church_id);
    return (
      with j as (select * from app.v39_app_uso where church_id = p_church_id and dia > v_hoje - v_dias),
      p as (select user_account_id, count(*) dias, max(ultimo_em) ultimo, bool_or(instalado) instalado,
                   (array_agg(device order by ultimo_em desc))[1] device, (array_agg(build order by ultimo_em desc))[1] build
              from j group by user_account_id)
      select jsonb_build_object(
        'dias', v_dias,
        'desde', (select min(dia) from app.v39_app_uso where church_id = p_church_id),
        'hoje', (select count(distinct user_account_id) from j where dia = v_hoje),
        'periodo', (select count(*) from p),
        'instalado', (select count(*) from p where p.instalado),
        'por_dia', coalesce((select jsonb_agg(jsonb_build_object('dia', d.dia, 'n', d.n) order by d.dia desc)
                              from (select dia, count(*) n from j group by dia) d), '[]'::jsonb),
        'pessoas', coalesce((select jsonb_agg(jsonb_build_object('usuario', ua.username, 'dias', p.dias, 'ultimo', p.ultimo,
                              'instalado', p.instalado, 'aparelho', p.device, 'versao', p.build) order by p.dias desc, p.ultimo desc)
                              from p join app.user_accounts ua on ua.id = p.user_account_id), '[]'::jsonb)));
  end $f$;

  /* mesma limpeza diaria do LOG_1 (cron ja existe), agora tambem do uso */
  create or replace function private.v39_app_events_limpar() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_n integer; v_u integer;
  begin
    delete from app.v39_app_events where occurred_at < now() - interval '90 days';
    get diagnostics v_n = row_count;
    delete from app.v39_app_uso where dia < current_date - 90;
    get diagnostics v_u = row_count;
    return v_n + v_u;
  end $f$;

  revoke all on function private.v39_app_events_limpar() from public, anon, authenticated;
  revoke all on function app.v39_uso_registrar(uuid, text, text, boolean), app.v39_uso_resumo(uuid, integer) from public, anon;
  grant execute on function app.v39_uso_registrar(uuid, text, text, boolean), app.v39_uso_resumo(uuid, integer) to authenticated;
end
$a$;
do $t$
declare v_ch uuid; v_master text; v_comum text; v_comum_id uuid; v_r text; v_x jsonb; v_n integer;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 200); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;

  select cua.church_id, ua.auth_user_id::text into v_ch, v_master
    from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
    join app.access_profiles ap on ap.id = upa.profile_id join app.user_accounts ua on ua.id = cua.user_account_id
   where ap.code = 'master' and ap.is_active and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null
     and (upa.valid_until is null or upa.valid_until > now()) and (cua.ended_at is null or cua.ended_at > now())
     and exists (select 1 from app.church_user_access c2 join app.user_accounts u2 on u2.id = c2.user_account_id
                  where c2.church_id = cua.church_id and c2.status = 'active' and u2.status = 'active' and u2.auth_user_id is not null
                    and (c2.ended_at is null or c2.ended_at > now()) and not private.v32_has_master_profile(u2.id, c2.church_id))
   limit 1;
  if v_ch is null then raise exception 'FALHOU T0 (sem igreja com Master e pessoa comum)'; end if;
  select u2.auth_user_id::text, u2.id into v_comum, v_comum_id from app.church_user_access c2 join app.user_accounts u2 on u2.id = c2.user_account_id
   where c2.church_id = v_ch and c2.status = 'active' and u2.status = 'active' and u2.auth_user_id is not null
     and (c2.ended_at is null or c2.ended_at > now()) and not private.v32_has_master_profile(u2.id, c2.church_id) limit 1;

  if has_table_privilege('authenticated', 'app.v39_app_uso', 'select')
     or has_function_privilege('anon', 'app.v39_uso_registrar(uuid, text, text, boolean)', 'execute')
     or has_function_privilege('anon', 'app.v39_uso_resumo(uuid, integer)', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;

  v_r := pg_temp.g_como('00000000-0000-0000-0000-000000000000', format('select app.v39_uso_registrar(%L::uuid)::text', v_ch));
  if v_r not like 'X:%' then raise exception 'FALHOU T2 (sem conta gravou): %', v_r; end if;

  v_r := pg_temp.g_como(v_comum, format('select app.v39_uso_registrar(%L::uuid, %L, %L, false)::text', v_ch, 'TESTE', 'Android'));
  if v_r <> 'true' then raise exception 'FALHOU T3: %', v_r; end if;
  v_r := pg_temp.g_como(v_comum, format('select app.v39_uso_registrar(%L::uuid, %L, %L, true)::text', v_ch, 'TESTE', 'Android'));
  select count(*) into v_n from app.v39_app_uso where church_id = v_ch and user_account_id = v_comum_id and aberturas = 2 and instalado;
  if v_n <> 1 then raise exception 'FALHOU T4 (2 aberturas no mesmo dia devem virar 1 linha)'; end if;

  v_r := pg_temp.g_como(v_comum, format('select app.v39_uso_resumo(%L::uuid)::text', v_ch));
  if v_r not like 'X:%' then raise exception 'FALHOU T5 (nao Master leu)'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_uso_resumo(%L::uuid)::text', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU T6: %', v_r; end if;
  v_x := v_r::jsonb;
  if (v_x->>'hoje')::int <> 1 or (v_x->>'periodo')::int <> 1 or (v_x->>'instalado')::int <> 1
     or jsonb_array_length(v_x->'pessoas') <> 1 then raise exception 'FALHOU T6 (numeros): %', v_x; end if;

  insert into app.v39_app_uso (church_id, user_account_id, dia) values (v_ch, v_comum_id, current_date - 100);
  perform private.v39_app_events_limpar();
  if exists (select 1 from app.v39_app_uso where dia < current_date - 90) then raise exception 'FALHOU T7 (limpeza)'; end if;

  raise exception 'TESTE USO_1 CONCLUIDO (nada foi gravado): T1 grants; T2 sem conta; T3-T4 uma linha por dia; T5 so Master; T6 numeros; T7 limpeza 90 dias';
end
$t$;
rollback;
