-- CAT_FUNC_7: teste com rollback (nada é gravado)
do $t$
declare
  v_antes text; v_depois text; v_f0 int; v_f1 int; v_s0 int; v_s1 int; v_colide text; v_inexist text; v_descr text; v_usada text;
  v_sql_acesso constant text := $q$select md5(concat(
      (select count(*) from app.permissions), ':', (select count(*) from app.profile_permissions), ':',
      (select count(*) from app.level_permission_defaults), ':', (select count(*) from app.access_module_functions), ':',
      (select count(*) from app.user_permission_overrides), ':', (select count(*) from app.user_profile_assignments)))$q$;
begin
  execute v_sql_acesso into v_antes;
  select count(*) into v_f0 from app.function_catalog;
  select count(*) into v_s0 from app.permission_no_effect where is_active;
  select string_agg(code, ', ') into v_colide from app.function_catalog where substr(code, 2)::int > 112;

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

  execute v_sql_acesso into v_depois;
  select count(*) into v_f1 from app.function_catalog;
  select count(*) into v_s1 from app.permission_no_effect where is_active;
  select string_agg(x, ', ') into v_inexist from app.function_catalog c, unnest(c.permission_codes) x
   where not exists (select 1 from app.permissions p where p.code = x and p.is_active);
  select string_agg(p.code, ', ') into v_descr from app.permission_no_effect n join app.permissions p on p.id = n.permission_id
   where n.is_active and exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));
  -- marcada sem efeito e mesmo assim citada em função ou regra do banco
  select string_agg(p.code, ', ') into v_usada from app.permission_no_effect n join app.permissions p on p.id = n.permission_id
   where n.note like 'CAT_FUNC_7%' and (
     exists (select 1 from pg_proc f join pg_namespace s on s.oid = f.pronamespace where s.nspname in ('app','private') and position('''' || p.code || '''' in f.prosrc) > 0)
     or exists (select 1 from pg_policies y where position('''' || p.code || '''' in coalesce(y.qual,'') || coalesce(y.with_check,'')) > 0));

  raise exception 'TESTE CAT_FUNC_7 CONCLUIDO (nada foi gravado): funcoes % -> % | sem efeito % -> % | colisao=% | inexistentes=% | sem efeito descritas=% | marcada e usada=% | acesso inalterado=%',
    v_f0, v_f1, v_s0, v_s1, coalesce(v_colide,'nenhuma'), coalesce(v_inexist,'nenhuma'), coalesce(v_descr,'nenhuma'), coalesce(v_usada,'nenhuma'), v_antes = v_depois;
end $t$;
