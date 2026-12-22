-- VAQ_1 · REVERTER. Só funciona enquanto não houver dados (nada é apagado). As despesas criadas ficam no Financeiro.
do $r$
declare v_def text := pg_get_functiondef('app.v39_min_media_can_write(text)'::regprocedure);
begin
  if exists (select 1 from app.v39_vaq) or exists (select 1 from app.v39_vaq_pedido) then raise exception 'Há vaquinhas ou pedidos gravados: não reverter'; end if;
  execute replace(v_def, '(logo|faixa|vaq)', '(logo|faixa)');
end $r$;
drop trigger v39_vaq_pedido_avisar on app.financial_expenses;
drop function app.v39_vaq_painel(uuid,uuid), app.v39_vaq_save(uuid,jsonb), app.v39_vaq_baixa(uuid,jsonb), app.v39_vaq_estorno(uuid,uuid,text),
  app.v39_vaq_cancelar(uuid,uuid,text), app.v39_vaq_pedido_enviar(uuid,jsonb), app.v39_vaq_pedido_cancelar(uuid,uuid,text);
drop function private.v39_vaq_pedido_avisar(), private.v39_vaq_recalc(uuid), private.v39_vaq_lider(uuid,uuid);
drop table app.v39_vaq_pedido, app.v39_vaq_lanc, app.v39_vaq;
