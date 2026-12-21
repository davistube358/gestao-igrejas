-- =====================================================================
-- AGENDA_ACOES_1 · REVERTER — agenda da Igreja e dos GCs: cor, ações (tipo "Outro") com conclusão e lembretes no sino
-- Colunas novas: color, reminder_minutes, done_at, done_by_user_account_id (church_events e growth_group_meetings).
-- Novas RPCs: app.v39_agenda_extra_save e app.v39_agenda_concluir. Cron v39-agenda-lembretes (1 min) -> app.notifications.
-- Nada é apagado. Rodar ANTES o AGENDA_ACOES_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- =====================================================================
-- As colunas e os dados ficam (nada é apagado); saem o cron, as RPCs, os triggers novos e a exceção da trava.
-- O "Quem vê" (função, policy, filtros de leitura e guarda de escrita) FICA: tirar exporia itens restritos a todos.
select cron.unschedule('v39-agenda-lembretes');
drop trigger if exists trg_v39_agenda_lembrete on app.church_events;
drop trigger if exists trg_v39_agenda_lembrete on app.growth_group_meetings;
drop trigger if exists trg_v39_acao_guard on app.church_events;
drop trigger if exists trg_v39_acao_guard on app.growth_group_meetings;
drop function if exists app.v39_agenda_extra_save(uuid, text, uuid, jsonb);
drop function if exists app.v39_agenda_concluir(uuid, text, uuid, boolean);
drop function if exists private.v39_agenda_pode(uuid, text, uuid, boolean);
drop function if exists private.v39_agenda_lembretes();
drop function if exists private.v39_agenda_lembrete_cancelar();
drop function if exists private.v39_agenda_acao_guard();
do $p$
declare fn text; d text; i int; j int;
begin
  foreach fn in array array['private.v39_trava_guard_evento()','private.v39_trava_guard_gc_meeting()'] loop
    d := pg_get_functiondef(fn::regprocedure);
    i := position('/* AGENDA_ACOES_1' in d);
    continue when i = 0;
    j := position('if now() > private.v39_trava' in d);
    execute left(d, i - 1) || substr(d, j);
  end loop;
end $p$;
