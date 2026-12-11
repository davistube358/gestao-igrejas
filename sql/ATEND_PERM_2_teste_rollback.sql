-- ATEND_PERM_2 · TESTE (nada é gravado): descrição do módulo Atendimento WhatsApp deixa claro que não é dado por nível.
do $t$
declare n int; d text;
begin
  update app.access_modules set description = 'Conversas do WhatsApp da igreja com IA e equipe. Não é dado por nível: use os adicionais Atendente WhatsApp ou Gestor do Atendimento, na ficha da pessoa.'
   where code = 'atendimento' and kind = 'nivel';
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'T1 FALHOU: % linha(s) alterada(s)', n; end if;
  select description into d from app.access_modules where code = 'atendimento';
  if d not like '%Não é dado por nível%' then raise exception 'T2 FALHOU: %', d; end if;
  if exists (select 1 from app.level_modules where module_code = 'atendimento' and enabled) then
    raise exception 'T3 FALHOU: algum nível ainda tem o módulo atendimento ligado';
  end if;
  raise exception 'TESTE ATEND_PERM_2 CONCLUIDO (nada foi gravado): T1-T3 ok';
end $t$;
