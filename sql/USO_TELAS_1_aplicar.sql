-- USO_TELAS_1 · APLICAR (so depois do teste)
-- Telas abertas por pessoa/dia, para saber o que e usado de verdade. So o nome da tela.
-- Reverter: drop de app.v39_tela_registrar (a tabela fica) e reaplicar private.v39_app_events_limpar do USO_1.
begin;
do $a$
begin
  if to_regclass('app.v39_app_telas') is not null then
    raise exception 'USO_TELAS_1 ABORTADO: ja aplicado (app.v39_app_telas existe)';
  end if;
  if to_regclass('app.v39_app_uso') is null then
    raise exception 'USO_TELAS_1 ABORTADO: falta o USO_1';
  end if;

  create table app.v39_app_telas (
    church_id uuid not null references app.churches(id),
    user_account_id uuid not null references app.user_accounts(id),
    dia date not null,
    modo text not null default '' check (char_length(modo) <= 10),
    tela text not null check (tela ~ '^[a-z]{1,30}$'),
    vezes integer not null default 1,
    ultimo_em timestamptz not null default now(),
    primary key (church_id, user_account_id, dia, modo, tela)
  );
  comment on table app.v39_app_telas is 'USO_TELAS_1: quantas vezes cada pessoa abriu cada tela por dia (so o nome da tela, sem conteudo). Sem leitura pelo app. Guarda de 90 dias.';
  create index v39_app_telas_church_dia_idx on app.v39_app_telas (church_id, dia desc);
  alter table app.v39_app_telas enable row level security;   -- sem policy: so a funcao abaixo grava
  revoke all on app.v39_app_telas from public, anon, authenticated;

  create or replace function app.v39_tela_registrar(p_church_id uuid, p_tela text, p_modo text default '')
  returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := app.current_user_account_id();
          v_tela text := coalesce(p_tela, '');
          v_modo text := left(coalesce(p_modo, ''), 10);
  begin
    if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ativo a esta igreja');
    end if;
    if v_tela !~ '^[a-z]{1,30}$' or v_modo !~ '^[a-z]{0,10}$' then return false; end if;
    insert into app.v39_app_telas as t (church_id, user_account_id, dia, modo, tela)
    values (p_church_id, v_me, (now() at time zone 'America/Sao_Paulo')::date, v_modo, v_tela)
    on conflict (church_id, user_account_id, dia, modo, tela) do update
      set vezes = least(t.vezes + 1, 10000), ultimo_em = now();
    return true;
  end $f$;

  create or replace function private.v39_app_events_limpar() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_n integer; v_u integer; v_t integer;
  begin
    delete from app.v39_app_events where occurred_at < now() - interval '90 days';
    get diagnostics v_n = row_count;
    delete from app.v39_app_uso where dia < current_date - 90;
    get diagnostics v_u = row_count;
    delete from app.v39_app_telas where dia < current_date - 90;
    get diagnostics v_t = row_count;
    return v_n + v_u + v_t;
  end $f$;

  revoke all on function private.v39_app_events_limpar() from public, anon, authenticated;
  revoke all on function app.v39_tela_registrar(uuid, text, text) from public, anon;
  grant execute on function app.v39_tela_registrar(uuid, text, text) to authenticated;
end
$a$;
commit;
