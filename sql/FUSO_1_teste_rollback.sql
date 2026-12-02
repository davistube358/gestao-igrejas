-- =====================================================================
-- FUSO_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   Simula, só nesta sessão (set local), o fuso padrão America/Sao_Paulo e confere:
--   T1 "hoje" do banco passa a ser o "hoje" de Brasília
--   T2 datas/horas gravadas (timestamptz) continuam sendo o mesmo instante (nada muda nos dados)
--   T3 a hora devolvida ao app sai com -03:00 (o app lê; conferido no código)
--   T4 funções que já usam "at time zone" continuam iguais
--   T5 nenhum papel tem fuso próprio que anule o padrão do banco
-- =====================================================================
begin;
do $t$
declare v_res text := ''; v_antes bigint; v_depois bigint; v_txt text; v_n int; v_br_antes date; v_br_depois date;
begin
  -- leitura em UTC (como hoje)
  set local timezone to 'UTC';
  select extract(epoch from max(created_at))::bigint into v_antes from app.access_requests;
  v_br_antes := (now() at time zone 'America/Sao_Paulo')::date;

  -- como fica com o padrão de Brasília
  set local timezone to 'America/Sao_Paulo';

  -- T1
  if current_date <> (now() at time zone 'America/Sao_Paulo')::date then
    raise exception 'FALHOU T1: current_date=% Brasilia=%', current_date, (now() at time zone 'America/Sao_Paulo')::date; end if;
  v_res := v_res || 'T1 ok (hoje=' || current_date || '); ';

  -- T2
  select extract(epoch from max(created_at))::bigint into v_depois from app.access_requests;
  if v_antes is distinct from v_depois then raise exception 'FALHOU T2: instante mudou (% x %)', v_antes, v_depois; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3
  v_txt := to_jsonb(now())::text;
  if v_txt !~ '-0[23]:00"$' then raise exception 'FALHOU T3: %', v_txt; end if;
  v_res := v_res || 'T3 ok (' || v_txt || '); ';

  -- T4
  v_br_depois := (now() at time zone 'America/Sao_Paulo')::date;
  if v_br_antes <> v_br_depois then raise exception 'FALHOU T4'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  select count(*) into v_n from pg_db_role_setting s where array_to_string(s.setconfig, ';') ilike '%timezone%';
  if v_n > 0 then raise exception 'FALHOU T5: % papel(is)/banco ja com fuso proprio', v_n; end if;
  v_res := v_res || 'T5 ok';

  raise exception 'TESTE FUSO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
commit;
