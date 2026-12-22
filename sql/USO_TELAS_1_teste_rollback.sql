-- USO_TELAS_1 · TESTE (termina em raise: nada e gravado)
-- Telas abertas por pessoa/dia, para saber o que e usado de verdade. So o nome da tela.
-- Reverter: drop de app.v39_tela_registrar (a tabela fica) e reaplicar private.v39_app_events_limpar do USO_1.
do $t$
declare v_ch uuid; v_master text; v_comum text; v_comum_id uuid; v_r text; v_n integer;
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

  if has_table_privilege('authenticated', 'app.v39_app_telas', 'select')
     or has_function_privilege('anon', 'app.v39_tela_registrar(uuid, text, text)', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;

  v_r := pg_temp.g_como('00000000-0000-0000-0000-000000000000', format('select app.v39_tela_registrar(%L::uuid, %L)::text', v_ch, 'inicio'));
  if v_r not like 'X:%' then raise exception 'FALHOU T2 (sem conta gravou): %', v_r; end if;

  v_r := pg_temp.g_como(v_comum, format('select app.v39_tela_registrar(%L::uuid, %L, %L)::text', v_ch, 'gcs', 'ger'));
  if v_r <> 'true' then raise exception 'FALHOU T3: %', v_r; end if;
  v_r := pg_temp.g_como(v_comum, format('select app.v39_tela_registrar(%L::uuid, %L, %L)::text', v_ch, 'gcs', 'ger'));
  select count(*) into v_n from app.v39_app_telas where church_id = v_ch and user_account_id = v_comum_id and tela = 'gcs' and vezes = 2;
  if v_n <> 1 then raise exception 'FALHOU T4 (2 aberturas no mesmo dia devem virar 1 linha)'; end if;

  v_r := pg_temp.g_como(v_comum, format('select app.v39_tela_registrar(%L::uuid, %L)::text', v_ch, 'nome de pessoa 123'));
  if v_r <> 'false' then raise exception 'FALHOU T5 (texto livre aceito): %', v_r; end if;

  insert into app.v39_app_telas (church_id, user_account_id, dia, tela) values (v_ch, v_comum_id, current_date - 100, 'inicio');
  perform private.v39_app_events_limpar();
  if exists (select 1 from app.v39_app_telas where dia < current_date - 90) then raise exception 'FALHOU T6 (limpeza)'; end if;

  raise exception 'TESTE USO_TELAS_1 CONCLUIDO (nada foi gravado): T1 grants; T2 sem conta; T3-T4 uma linha por tela por dia; T5 nome invalido; T6 limpeza 90 dias';
end
$t$;
