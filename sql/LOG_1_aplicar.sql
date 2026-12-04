-- =====================================================================
-- LOG_1 · APLICAR (rode só depois do LOG_1_teste_rollback passar)
--   Log de acessos e erros do app, por igreja (app.v39_app_events):
--   - o app grava entrou / saiu / erro por app.v39_app_events_registrar (conta e acesso ativos à igreja; 60 por hora por pessoa);
--   - a Edge auth (service role) grava login recusado por private.v39_app_events_servico;
--   - só o Master lê, por app.v39_app_events_listar (até 90 dias, filtro por tipo);
--   - texto do erro sem e-mail, CPF, telefone ou token (private.v39_log_limpa); sem senha;
--   - guarda de 90 dias (LGPD, aprovada pelo Diogo em 04/12/2026): pg_cron diário 03:17 UTC.
-- =====================================================================
begin;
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
commit;
