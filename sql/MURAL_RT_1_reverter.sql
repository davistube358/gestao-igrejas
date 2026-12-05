-- MURAL_RT_1_reverter: tira os gatilhos, a tabela do Realtime e as funções. O app volta a atualizar só a cada 2 minutos.
-- app.rt_sinais só guarda "canal + hora" (sem dado pessoal, sem histórico), por isso pode sair.
drop trigger if exists g2_rt_mural on app.wall_posts;
drop trigger if exists g2_rt_mural on app.prayer_requests;
drop trigger if exists g2_rt_mural on app.wall_reactions;
drop trigger if exists g2_rt_mural on app.prayer_request_intercessions;
drop trigger if exists g2_rt_avisos on app.notifications;
do $p$
begin
  if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'app' and tablename = 'rt_sinais') then
    alter publication supabase_realtime drop table app.rt_sinais;
  end if;
end $p$;
drop table if exists app.rt_sinais;
drop function if exists private.v39_rt_mural_trg();
drop function if exists private.v39_rt_avisos_trg();
drop function if exists private.v39_rt_sinal(text);
drop function if exists private.v39_rt_pode(text);
