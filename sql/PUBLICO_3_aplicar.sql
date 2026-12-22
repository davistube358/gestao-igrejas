-- PUBLICO_3 · Pedidos "Quero conhecer" guardados por 6 meses (decisao do Diogo, 22/12/2026).
-- APLICADO em 22/12/2026 (migration publico_3; agendamento diario publico_pedidos_limpar).
-- Depois disso os dados da pessoa sao anonimizados (o registro fica, sem nome, celular, bairro, nota e hash do IP),
-- inclusive o texto do aviso enviado. Roda todo dia pelo pg_cron.

create or replace function private.v39_pub_limpar() returns integer
language plpgsql security definer set search_path = pg_catalog, app as $f$
declare v_ids uuid[];
begin
  with alvo as (
    update app.public_requests
       set name = 'Removido', phone = '0000000000', district = null, ip_hash = null, note = null
     where created_at < now() - interval '6 months' and phone <> '0000000000'
    returning id)
  select array_agg(id) into v_ids from alvo;
  if v_ids is null then return 0; end if;
  update app.notifications set body = 'Pedido antigo: os dados foram removidos.'
   where source_type = 'public_request' and source_id = any(v_ids);
  return cardinality(v_ids);
end $f$;

revoke all on function private.v39_pub_limpar() from public, anon, authenticated;

select cron.schedule('publico_pedidos_limpar', '17 6 * * *', 'select private.v39_pub_limpar()');
