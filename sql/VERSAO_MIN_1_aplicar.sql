-- =====================================================================
-- VERSAO_MIN_1 · APLICAR (rode so depois do VERSAO_MIN_1_teste_rollback passar)
--   Revisao minima do app, guardada no banco (linha unica app.v39_app_minimo).
--   O app (window.G2_REV) pergunta por app.v39_app_versao_minima() (so quem esta logado); se estiver abaixo,
--   apaga os caches, desregistra o service worker e recarrega. Nenhum dado do aparelho (cadastros pendentes) e apagado.
--   Quem altera o minimo e so o Diogo, por SQL (VERSAO_MIN_1_definir.sql). Nenhuma funcao de escrita para o app.
-- =====================================================================
begin;
do $a$
begin
  if to_regclass('app.v39_app_minimo') is not null then
    raise exception 'VERSAO_MIN_1 ABORTADO: ja aplicado (app.v39_app_minimo existe)';
  end if;
  create table app.v39_app_minimo (
    id smallint primary key default 1 check (id = 1),
    min_rev integer not null default 0 check (min_rev >= 0),
    updated_at timestamptz not null default now()
  );
  comment on table app.v39_app_minimo is 'VERSAO_MIN_1: revisao minima do app (window.G2_REV). Linha unica. Quem esta abaixo limpa o cache e recarrega. Alterada so pelo Diogo, por SQL (VERSAO_MIN_1_definir.sql).';
  insert into app.v39_app_minimo (id, min_rev) values (1, 0);
  alter table app.v39_app_minimo enable row level security;   -- sem policy: so a funcao abaixo le
  revoke all on app.v39_app_minimo from public, anon, authenticated;
  create or replace function app.v39_app_versao_minima() returns integer
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app' as $f$
  begin
    if app.current_user_account_id() is null then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sessao invalida');
    end if;
    return (select min_rev from app.v39_app_minimo where id = 1);
  end $f$;
  revoke all on function app.v39_app_versao_minima() from public, anon;
  grant execute on function app.v39_app_versao_minima() to authenticated;
end $a$;
commit;
