-- ATEND_PERM_2 · REVERTER: volta a descrição do ATEND_PERM_1.
update app.access_modules set description = 'Conversas do WhatsApp da igreja com IA e equipe. Dado por pessoa: adicionais Atendente WhatsApp e Gestor do Atendimento.'
 where code = 'atendimento' and kind = 'nivel'
returning code, description;
