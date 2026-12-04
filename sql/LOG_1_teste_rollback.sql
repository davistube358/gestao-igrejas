-- =====================================================================
-- LOG_1 · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Roda o LOG_1_aplicar (mesmo bloco), testa com um Master e uma pessoa comum reais da mesma igreja, roda o LOG_1_reverter
--   (mesmo bloco), confere que saiu tudo e desfaz.
-- Resultado esperado: ERROR: P0001: TESTE LOG_1 CONCLUIDO (nada foi gravado): T1 ... T10 reverter
-- =====================================================================
begin;
-- ---------- LOG_1_aplicar (mesmo bloco do arquivo de aplicar) ----------
do $a$
begin
  if to_regclass('app.v39_app_events') is not null then
    raise exception 'LOG_1 ABORTADO: ja aplicado (app.v39_app_events existe)';
  end if;
  if to_regprocedure('private.v39_perfis_need_master(uuid)') is null or to_regprocedure('app.v39_has_church_access(uuid)') is null then
    raise exception 'LOG_1 ABORTADO: faltam private.v39_perfis_need_master / app.v39_has_church_access';
  end if;

  /* ---------- 1. estrutura ---------- */
  create table app.v39_app_events (
    id bigint generated always as identity primary key,
    church_id uuid not null references app.churches(id),
    user_account_id uuid references app.user_accounts(id),
    kind text not null check (kind in ('login', 'logout', 'login_falhou', 'erro')),
    detail text check (char_length(detail) <= 500),
    build text check (char_length(build) <= 60),
    device text check (char_length(device) <= 120),
    occurred_at timestamptz not null default now()
  );
  comment on table app.v39_app_events is 'LOG_1: log de acessos (entrou, saiu, login recusado) e erros do app, por igreja. Leitura so do Master (app.v39_app_events_listar). Guarda de 90 dias (private.v39_app_events_limpar, pg_cron diario). Sem senha; o texto do erro passa por private.v39_log_limpa.';
  create index v39_app_events_church_time_idx on app.v39_app_events (church_id, occurred_at desc);
  create index v39_app_events_user_time_idx on app.v39_app_events (user_account_id, occurred_at desc);
  alter table app.v39_app_events enable row level security;   -- sem policy: so as funcoes abaixo leem e gravam
  revoke all on app.v39_app_events from public, anon, authenticated;

  /* ---------- 2. funções ---------- */
  /* tira do texto o que pode ser dado pessoal ou segredo: e-mail, CPF, telefone/numero longo, token */
  create or replace function private.v39_log_limpa(p text) returns text
  language sql immutable set search_path to 'pg_catalog' as $f$
    select nullif(left(trim(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(coalesce(p, ''),
      'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)?', '[token]', 'g'),
      '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[e-mail]', 'g'),
      '\d{3}\.?\d{3}\.?\d{3}-?\d{2}', '[numero]', 'g'),
      '\+?\d[\d ()-]{7,}\d', '[numero]', 'g'),
      '[[:cntrl:]]+', ' ', 'g')), 500), '')
  $f$;

  /* gravação pelo app (quem está logado): entrou, saiu, erro. A igreja chega do app mas só vale se a pessoa tem acesso ativo a ela. */
  create or replace function app.v39_app_events_registrar(p_church_id uuid, p_kind text, p_detail text default null,
                                                          p_build text default null, p_device text default null)
  returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_me uuid := app.current_user_account_id(); v_n integer;
  begin
    if v_me is null or p_church_id is null or not coalesce(app.v39_has_church_access(p_church_id), false) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso ativo a esta igreja');
    end if;
    if p_kind is null or p_kind not in ('login', 'logout', 'erro') then
      perform app.raise_domain_error('LOG_TIPO_INVALIDO', 'Tipo de registro invalido');
    end if;
    /* limite: 60 registros por pessoa por hora (um erro em laço não enche a tabela) */
    select count(*) into v_n from app.v39_app_events where user_account_id = v_me and occurred_at > now() - interval '1 hour';
    if v_n >= 60 then return false; end if;
    insert into app.v39_app_events (church_id, user_account_id, kind, detail, build, device)
    values (p_church_id, v_me, p_kind, private.v39_log_limpa(p_detail),
            nullif(left(trim(coalesce(p_build, '')), 60), ''), nullif(left(private.v39_log_limpa(p_device), 120), ''));
    return true;
  end $f$;

  /* gravação pela Edge auth (service role): login recusado. Sem senha e sem o usuário digitado (só o motivo). */
  create or replace function private.v39_app_events_servico(p_church_id uuid, p_user_account_id uuid, p_kind text,
                                                            p_detail text default null, p_device text default null)
  returns boolean language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if p_church_id is null or p_kind is null or p_kind not in ('login', 'login_falhou') then return false; end if;
    insert into app.v39_app_events (church_id, user_account_id, kind, detail, device)
    values (p_church_id, p_user_account_id, p_kind, private.v39_log_limpa(p_detail), nullif(left(private.v39_log_limpa(p_device), 120), ''));
    return true;
  end $f$;

  /* leitura: só o Master da igreja */
  create or replace function app.v39_app_events_listar(p_church_id uuid, p_dias integer default 7, p_tipo text default null,
                                                       p_limite integer default 300)
  returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_dias integer := least(greatest(coalesce(p_dias, 7), 1), 90); v_lim integer := least(greatest(coalesce(p_limite, 300), 1), 1000);
          v_desde timestamptz;
  begin
    perform private.v39_perfis_need_master(p_church_id);
    v_desde := now() - make_interval(days => v_dias);
    return jsonb_build_object(
      'dias', v_dias,
      'resumo', coalesce((select jsonb_object_agg(kind, n) from (select kind, count(*) n from app.v39_app_events
                  where church_id = p_church_id and occurred_at >= v_desde group by kind) r), '{}'::jsonb),
      'itens', coalesce((select jsonb_agg(jsonb_build_object('em', e.occurred_at, 'tipo', e.kind, 'usuario', ua.username,
                  'detalhe', e.detail, 'versao', e.build, 'aparelho', e.device) order by e.occurred_at desc)
                from (select * from app.v39_app_events where church_id = p_church_id and occurred_at >= v_desde
                        and (p_tipo is null or kind = p_tipo) order by occurred_at desc limit v_lim) e
                left join app.user_accounts ua on ua.id = e.user_account_id), '[]'::jsonb));
  end $f$;

  /* guarda de 90 dias (LGPD): aprovada pelo Diogo em 04/12/2026 */
  create or replace function private.v39_app_events_limpar() returns integer
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_n integer;
  begin
    delete from app.v39_app_events where occurred_at < now() - interval '90 days';
    get diagnostics v_n = row_count; return v_n;
  end $f$;

  revoke all on function private.v39_log_limpa(text), private.v39_app_events_servico(uuid, uuid, text, text, text),
                         private.v39_app_events_limpar() from public, anon, authenticated;
  grant execute on function private.v39_app_events_servico(uuid, uuid, text, text, text) to service_role;
  revoke all on function app.v39_app_events_registrar(uuid, text, text, text, text), app.v39_app_events_listar(uuid, integer, text, integer) from public, anon;
  grant execute on function app.v39_app_events_registrar(uuid, text, text, text, text), app.v39_app_events_listar(uuid, integer, text, integer) to authenticated;

  /* ---------- 3. limpeza diária (03:17 UTC) ---------- */
  perform cron.schedule('v39_app_events_limpar', '17 3 * * *', 'select private.v39_app_events_limpar()');
end
$a$;
-- ---------- testes ----------
do $t$
declare
  v_ch uuid; v_master text; v_comum text; v_comum_id uuid; v_outra uuid; v_r text; v_x jsonb; v_res text := ''; v_n integer;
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

  -- usuários reais: um Master e uma pessoa comum (sem Master) da mesma igreja, ambos ativos
  select cua.church_id, ua.auth_user_id::text into v_ch, v_master
    from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
    join app.access_profiles ap on ap.id = upa.profile_id join app.user_accounts ua on ua.id = cua.user_account_id
   where ap.code = 'master' and ap.is_active and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null
     and (upa.valid_until is null or upa.valid_until > now()) and (cua.ended_at is null or cua.ended_at > now())
     and exists (select 1 from app.church_user_access c2 join app.user_accounts u2 on u2.id = c2.user_account_id
                  where c2.church_id = cua.church_id and c2.status = 'active' and u2.status = 'active' and u2.auth_user_id is not null
                    and not private.v32_has_master_profile(u2.id, c2.church_id))
   limit 1;
  if v_ch is null then raise exception 'FALHOU T0 (sem igreja com Master e pessoa comum ativos)'; end if;
  select u2.auth_user_id::text, u2.id into v_comum, v_comum_id from app.church_user_access c2 join app.user_accounts u2 on u2.id = c2.user_account_id
   where c2.church_id = v_ch and c2.status = 'active' and u2.status = 'active' and u2.auth_user_id is not null
     and (c2.ended_at is null or c2.ended_at > now()) and not private.v32_has_master_profile(u2.id, c2.church_id) limit 1;
  select id into v_outra from app.churches c where not exists (select 1 from app.church_user_access x where x.church_id = c.id and x.user_account_id = v_comum_id and x.status = 'active') limit 1;

  -- T1 estrutura, RLS e grants
  if not (select relrowsecurity from pg_class where oid = 'app.v39_app_events'::regclass) then raise exception 'FALHOU T1 (RLS)'; end if;
  if has_table_privilege('authenticated', 'app.v39_app_events', 'select') or has_table_privilege('anon', 'app.v39_app_events', 'select')
     or has_function_privilege('anon', 'app.v39_app_events_registrar(uuid, text, text, text, text)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_app_events_registrar(uuid, text, text, text, text)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_app_events_listar(uuid, integer, text, integer)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_app_events_servico(uuid, uuid, text, text, text)', 'execute')
     or not has_function_privilege('service_role', 'private.v39_app_events_servico(uuid, uuid, text, text, text)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_app_events_limpar()', 'execute') then raise exception 'FALHOU T1 (grants)'; end if;
  if not exists (select 1 from cron.job where jobname = 'v39_app_events_limpar' and schedule = '17 3 * * *') then raise exception 'FALHOU T1 (cron)'; end if;
  v_res := v_res || 'T1 estrutura/RLS/grants/cron; ';

  -- T2 sem login: recusado
  v_r := pg_temp.g_como('00000000-0000-0000-0000-000000000000', format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_ch, 'erro'));
  if v_r not like 'X:%' then raise exception 'FALHOU T2 (sem conta gravou): %', v_r; end if;
  v_res := v_res || 'T2 sem conta recusado; ';

  -- T3 pessoa comum registra erro: texto limpo (e-mail, CPF, telefone, token), igreja e usuário certos
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L, %L, %L, %L)::text', v_ch, 'erro',
           'Falha ao salvar fulano@exemplo.com cpf 123.456.789-09 fone (16) 99999-1234 token eyJabc.def.ghi', 'DS-9.TESTE', 'iPhone · Safari'));
  if v_r <> 'true' then raise exception 'FALHOU T3 (nao gravou): %', v_r; end if;
  select count(*) into v_n from app.v39_app_events where church_id = v_ch and user_account_id = v_comum_id and kind = 'erro' and build = 'DS-9.TESTE'
     and detail not like '%@%' and detail not like '%123.456%' and detail not like '%99999%' and detail not like '%eyJ%'
     and detail like '%[e-mail]%' and detail like '%[numero]%' and detail like '%[token]%';
  if v_n <> 1 then raise exception 'FALHOU T3 (texto nao limpo): %', (select detail from app.v39_app_events where build = 'DS-9.TESTE' limit 1); end if;
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_ch, 'login'));
  if v_r <> 'true' then raise exception 'FALHOU T3 (login): %', v_r; end if;
  v_res := v_res || 'T3 grava erro/login com texto limpo; ';

  -- T4 tipo que só a Edge grava (login_falhou) e tipo inventado: recusados
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_ch, 'login_falhou'));
  if v_r not like 'X:%' then raise exception 'FALHOU T4 (login_falhou pelo app): %', v_r; end if;
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_ch, 'qualquer'));
  if v_r not like 'X:%' then raise exception 'FALHOU T4 (tipo inventado): %', v_r; end if;
  v_res := v_res || 'T4 tipos recusados; ';

  -- T5 igreja em que a pessoa não tem acesso: recusado
  if v_outra is not null then
    v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_outra, 'erro'));
    if v_r not like 'X:%' then raise exception 'FALHOU T5 (outra igreja gravou): %', v_r; end if;
    v_res := v_res || 'T5 outra igreja recusada; ';
  else v_res := v_res || 'T5 sem outra igreja para testar; '; end if;

  -- T6 limite de 60 por hora
  insert into app.v39_app_events (church_id, user_account_id, kind, detail) select v_ch, v_comum_id, 'erro', 'carga ' || g from generate_series(1, 60) g;
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_registrar(%L::uuid, %L)::text', v_ch, 'erro'));
  if v_r <> 'false' then raise exception 'FALHOU T6 (limite): %', v_r; end if;
  v_res := v_res || 'T6 limite 60/h; ';

  -- T7 leitura: pessoa comum recusada; direto na tabela recusado; Master lê
  v_r := pg_temp.g_como(v_comum, format('select app.v39_app_events_listar(%L::uuid)::text', v_ch));
  if v_r not like 'X:%' then raise exception 'FALHOU T7 (comum leu)'; end if;
  v_r := pg_temp.g_como(v_comum, 'select count(*)::text from app.v39_app_events');
  if v_r not like 'X:%' then raise exception 'FALHOU T7 (select direto): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_app_events_listar(%L::uuid, 7, null, 20)::text', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU T7 (master nao leu): %', v_r; end if;
  v_x := v_r::jsonb;
  if jsonb_array_length(v_x->'itens') <> 20 or (v_x->'resumo'->>'erro')::int < 61 or (v_x->'resumo'->>'login')::int < 1 then raise exception 'FALHOU T7 (conteudo): %', left(v_r, 300); end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_app_events_listar(%L::uuid, 7, %L)::text', v_ch, 'login'));
  if exists (select 1 from jsonb_array_elements((v_r::jsonb)->'itens') e where e->>'tipo' <> 'login') then raise exception 'FALHOU T7 (filtro tipo)'; end if;
  v_res := v_res || 'T7 so o Master le (com filtro); ';

  -- T8 Edge (service role): login recusado
  if not private.v39_app_events_servico(v_ch, null, 'login_falhou', 'senha incorreta', 'Android · Chrome') then raise exception 'FALHOU T8'; end if;
  if private.v39_app_events_servico(v_ch, null, 'erro', 'x') then raise exception 'FALHOU T8 (tipo erro pela Edge)'; end if;
  v_res := v_res || 'T8 Edge grava login recusado; ';

  -- T9 guarda de 90 dias
  insert into app.v39_app_events (church_id, kind, detail, occurred_at) values (v_ch, 'erro', 'velho', now() - interval '91 days'), (v_ch, 'erro', 'quase', now() - interval '89 days');
  perform private.v39_app_events_limpar();
  if exists (select 1 from app.v39_app_events where detail = 'velho') or not exists (select 1 from app.v39_app_events where detail = 'quase') then raise exception 'FALHOU T9'; end if;
  v_res := v_res || 'T9 limpa so acima de 90 dias; ';

  create temp table t_log1_res (txt text) on commit drop;
  insert into t_log1_res values (v_res);
end
$t$;
-- ---------- LOG_1_reverter (mesmo bloco do arquivo de reverter) ----------
do $r$
begin
  if to_regclass('app.v39_app_events') is null then
    raise exception 'LOG_1 REVERTER ABORTADO: LOG_1 nao esta aplicado';
  end if;
  if exists (select 1 from cron.job where jobname = 'v39_app_events_limpar') then perform cron.unschedule('v39_app_events_limpar'); end if;
  drop function app.v39_app_events_registrar(uuid, text, text, text, text);
  drop function app.v39_app_events_listar(uuid, integer, text, integer);
  drop function private.v39_app_events_servico(uuid, uuid, text, text, text);
  drop function private.v39_app_events_limpar();
  drop function private.v39_log_limpa(text);
  /* nada é apagado: a tabela fica com o que já foi gravado, sem uso e sem acesso */
  alter table app.v39_app_events rename to v39_app_events_revertido;
  alter index app.v39_app_events_pkey rename to v39_app_events_revertido_pkey;
  alter index app.v39_app_events_church_time_idx rename to v39_app_events_revertido_church_time_idx;
  alter index app.v39_app_events_user_time_idx rename to v39_app_events_revertido_user_time_idx;
  alter sequence app.v39_app_events_id_seq rename to v39_app_events_revertido_id_seq;
end
$r$;
do $v$
begin
  if to_regprocedure('app.v39_app_events_registrar(uuid, text, text, text, text)') is not null or to_regprocedure('private.v39_log_limpa(text)') is not null
     or to_regclass('app.v39_app_events') is not null or to_regclass('app.v39_app_events_revertido') is null
     or exists (select 1 from cron.job where jobname = 'v39_app_events_limpar') then
    raise exception 'FALHOU T10 (reverter)';
  end if;
  raise exception 'TESTE LOG_1 CONCLUIDO (nada foi gravado): %T10 reverter tira funcoes e cron, guarda a tabela', (select txt from t_log1_res);
end
$v$;
rollback;
