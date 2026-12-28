-- CAT_FUNC_7: comunicados e relatórios no cadastro de funções + marca "ainda sem efeito" (não muda acesso)
-- Aplicar depois do teste com rollback.

insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order, permission_codes) values
  ('F113', 'Comunicação', 'Criar comunicado com inscrição e cobrar resposta', 'Gestor do Atendimento e Master: montar o formulário, lembrar quem não respondeu e cancelar inscrição. Comunicado com valor precisa de quem também cria cobranças no Financeiro.', array['adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 1130, array['atend.manage']),
  ('F114', 'Comunicação', 'Ver quem respondeu ao comunicado', 'Gestor do Atendimento, Tesouraria e Master.', array['adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 1140, array[]::text[]),
  ('F115', 'Comunicação', 'Responder um comunicado com inscrição', 'Quem está no público do comunicado, enquanto ele estiver aberto.', array['todos'], 'Já vale para todos', null, 1150, array[]::text[]),
  ('F116', 'Relatórios', 'Abrir os Relatórios', 'Master, Pastor e Supervisor. Quem vê valores de culto também abre. Cada número segue o acesso que a pessoa tem no módulo.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 1160, array[]::text[])
  on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail,
    how_released = excluded.how_released, where_text = excluded.where_text, where_target = excluded.where_target,
    sort_order = excluded.sort_order, permission_codes = excluded.permission_codes, updated_at = now();

insert into app.permission_no_effect (permission_id, note)
  select p.id, 'CAT_FUNC_7: nenhuma tela ou função do app usa (conferido em 27/12/2026)' from app.permissions p
   where p.code in ('communication.announcements.manage','communication.announcements.view','communication.notifications.manage','communication.outbound.send',
      'communication.prayer.manage','communication.private_messages.use','communication.wall.manage','communication.wall.view',
      'reports.access.manage','reports.audit','reports.catalog.view','reports.definitions.manage','reports.execute','reports.export','reports.pdf.generate','reports.presets.manage','reports.share',
      'files.archive','files.audit','files.delete','files.download','files.manage','files.migration.manage','files.repositories.manage','files.share','files.upload')
  on conflict (permission_id) do nothing;

select (select count(*) from app.function_catalog where is_active) as funcoes,
       (select count(*) from app.permission_no_effect where is_active) as sem_efeito;
