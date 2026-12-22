-- USO_1 · APLICAR (só depois do USO_1_teste_rollback passar)
-- Quem usa o app de verdade: um registro por pessoa por dia, mesmo sem novo login. Só o Master lê.
-- Reverter: drop das funções app.v39_uso_registrar/v39_uso_resumo (a tabela fica) e reaplicar private.v39_app_events_limpar do LOG_1.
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
commit;
