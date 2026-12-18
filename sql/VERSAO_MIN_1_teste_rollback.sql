-- =====================================================================
-- VERSAO_MIN_1 · TESTE COM ROLLBACK (termina em ERRO de proposito; nada fica gravado)
-- Resultado esperado: ERROR: P0001: TESTE VERSAO_MIN_1 CONCLUIDO (nada foi gravado): T1 ... T4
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
do $t$
declare v_ok boolean; v_n integer; v_au text; v_msg text := '';
begin
  -- T1: linha unica com minimo 0
  select min_rev into v_n from app.v39_app_minimo where id = 1;
  if v_n is distinct from 0 then raise exception 'T1 FALHOU: minimo inicial %', v_n; end if;
  v_msg := v_msg || 'T1 ok; ';
  -- T2: segunda linha e recusada
  begin insert into app.v39_app_minimo (id, min_rev) values (2, 5); raise exception 'T2 FALHOU: aceitou id 2';
  exception when check_violation then v_msg := v_msg || 'T2 ok; '; end;
  -- T3: sem sessao a funcao recusa
  begin perform app.v39_app_versao_minima(); raise exception 'T3 FALHOU: respondeu sem sessao';
  exception when others then
    if sqlerrm like 'T3 FALHOU%' then raise; end if; v_msg := v_msg || 'T3 ok; '; end;
  -- T4: com sessao simulada devolve o minimo
  select ua.auth_user_id::text into v_au from app.user_accounts ua where ua.status = 'active' and ua.auth_user_id is not null limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au, true);
  update app.v39_app_minimo set min_rev = 7 where id = 1;
  if app.v39_app_versao_minima() is distinct from 7 then raise exception 'T4 FALHOU: nao devolveu 7'; end if;
  v_msg := v_msg || 'T4 ok';
  raise exception 'TESTE VERSAO_MIN_1 CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;
rollback;
