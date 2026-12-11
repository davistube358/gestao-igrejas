-- ATEND_PERM_2 · APLICAR: só a descrição do módulo Atendimento WhatsApp.
update app.access_modules set description = 'Conversas do WhatsApp da igreja com IA e equipe. Não é dado por nível: use os adicionais Atendente WhatsApp ou Gestor do Atendimento, na ficha da pessoa.'
 where code = 'atendimento' and kind = 'nivel'
returning code, description;
