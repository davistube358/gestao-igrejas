-- CAT_FUNC_3: teste com rollback (nada é gravado)
do $t$
declare
  v_antes text; v_depois text; v_itens int; v_falta text; v_inexist text; v_semef text; v_total int; v_total0 int;
  v_sql_acesso constant text := $q$select md5(concat(
      (select count(*) from app.permissions), ':', (select count(*) from app.profile_permissions), ':',
      (select count(*) from app.level_permission_defaults), ':', (select count(*) from app.access_module_functions), ':',
      (select count(*) from app.user_permission_overrides), ':', (select count(*) from app.user_profile_assignments)))$q$;
begin
  execute v_sql_acesso into v_antes;
  select count(*) into v_total0 from app.function_catalog;

  alter table app.function_catalog add column if not exists permission_codes text[];
  
  insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order, permission_codes) values
    ('F36', 'Financeiro', 'Ver o livro financeiro e os comprovantes', 'Lançamentos, saldos e os arquivos anexados. Master, Tesouraria e Pastor com acesso financeiro e exclusões.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria ou acesso financeiro do Pastor)', 'usuarios', 400, array['financial.book.view','financial.evidence.view']),
    ('F37', 'Financeiro', 'Ver e exportar relatórios financeiros', 'Relatórios e resultados por origem. Master, Tesouraria e Pastor com acesso financeiro e exclusões. Exportar: só Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria ou acesso financeiro do Pastor)', 'usuarios', 410, array['financial.reports.view','financial.reports.export','financial.sources.view']),
    ('F38', 'Financeiro', 'Lançar despesa e enviar para aprovação', 'Secretaria, Tesouraria e Master. Quem não vê todas as despesas enxerga só as que lançou.', array['adicional'], 'Ficha da pessoa, em Usuários (Secretaria ou Tesouraria)', 'usuarios', 420, array['financial.expenses.create','financial.expenses.submit']),
    ('F39', 'Financeiro', 'Ver todas as despesas', 'Master, Tesouraria e Pastor com acesso financeiro e exclusões.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria ou acesso financeiro do Pastor)', 'usuarios', 430, array['financial.expenses.view']),
    ('F40', 'Financeiro', 'Aprovar, recusar ou pedir correção de despesa', 'Master e Pastor com acesso financeiro e exclusões. A Tesouraria não aprova. Vale também para a correção de receita, e quem pediu não decide o próprio pedido (menos o Master).', array['adicional'], 'Ficha da pessoa, em Usuários (acesso financeiro do Pastor)', 'usuarios', 440, array['financial.expenses.approve','financial.expenses.reject','financial.expenses.request_correction']),
    ('F41', 'Financeiro', 'Pagar despesa e estornar pagamento', 'Tesouraria e Master. Aprovar não é pagar.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 450, array['financial.expenses.pay','financial.expenses.reverse']),
    ('F42', 'Financeiro', 'Lançar receita e saldo inicial, corrigir e estornar', 'Tesouraria e Master. A correção de receita já lançada espera aprovação.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 460, array['financial.movements.create','financial.movements.update','financial.movements.reverse']),
    ('F43', 'Financeiro', 'Transferir entre contas e repassar entre igrejas', 'Tesouraria e Master. O repasse exige Tesouraria ou Master nas duas igrejas.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 470, array['financial.transfers.manage']),
    ('F44', 'Financeiro', 'Cadastrar e alterar contas bancárias', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 480, array['financial.accounts.manage']),
    ('F45', 'Financeiro', 'Cadastrar categorias e plano de contas', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 490, array['financial.categories.manage']),
    ('F46', 'Financeiro', 'Cadastrar cartões e tratar faturas', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 500, array['financial.cards.manage']),
    ('F47', 'Financeiro', 'Cadastrar contas fixas e boletos', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 510, array['financial.recurrences.manage','financial.bills.manage']),
    ('F48', 'Financeiro', 'Conciliar o extrato do banco', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 520, array['financial.reconciliation.manage']),
    ('F49', 'Financeiro', 'Ver campanhas e votos', 'Master, Tesouraria e Pastor com acesso financeiro e exclusões.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria ou acesso financeiro do Pastor)', 'usuarios', 530, array['financial.campaigns.view']),
    ('F50', 'Financeiro', 'Criar e gerenciar campanhas', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 540, array['financial.campaigns.manage']),
    ('F51', 'Financeiro', 'Registrar, alterar e cancelar compromissos', 'Tesouraria e Master. Compromisso não é receita.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 550, array['financial.commitments.create','financial.commitments.update','financial.commitments.cancel']),
    ('F52', 'Financeiro', 'Receber compromisso e estornar o recebimento', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 560, array['financial.commitments.receive','financial.commitments.reverse']),
    ('F53', 'Financeiro', 'Enviar mensagem a participante de campanha', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 570, array['financial.commitments.communicate']),
    ('F54', 'Financeiro', 'Lançar no Financeiro os valores de outros módulos, e estornar', 'Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Tesouraria)', 'usuarios', 580, array['financial.sources.post','financial.sources.reverse'])
  on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail,
    how_released = excluded.how_released, where_text = excluded.where_text, where_target = excluded.where_target,
    sort_order = excluded.sort_order, permission_codes = excluded.permission_codes, updated_at = now();
  
  update app.function_catalog set title = 'Cadastrar igrejas e instituições do Financeiro', detail = 'Do Pastor, só quem tem o acesso financeiro e exclusões. O Master e a Tesouraria seguem como estavam. Contas bancárias são liberadas pela Tesouraria.', updated_at = now() where code = 'F31';
  
  execute v_sql_acesso into v_depois;
  select count(*) into v_itens from app.function_catalog where area = 'Financeiro';
  select count(*) into v_total from app.function_catalog;
  select string_agg(p.code, ', ') into v_falta from app.permissions p
   where p.code like 'financial.%' and p.is_active
     and not exists (select 1 from app.permission_no_effect n where n.permission_id = p.id and n.is_active)
     and not exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));
  select string_agg(x, ', ') into v_inexist from app.function_catalog c, unnest(c.permission_codes) x
   where not exists (select 1 from app.permissions p where p.code = x and p.is_active);
  select string_agg(p.code, ', ') into v_semef from app.permission_no_effect n join app.permissions p on p.id = n.permission_id
   where n.is_active and exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));

  raise exception 'TESTE CAT_FUNC_3 CONCLUIDO (nada foi gravado): itens Financeiro=% | total % -> % | sem descricao=% | inexistentes=% | sem efeito descritas=% | acesso inalterado=%',
    v_itens, v_total0, v_total, coalesce(v_falta,'nenhuma'), coalesce(v_inexist,'nenhuma'), coalesce(v_semef,'nenhuma'), v_antes = v_depois;
end $t$;
