-- CAT_FUNC_5: teste com rollback (nada é gravado)
do $t$
declare
  v_antes text; v_depois text; v_novos int; v_falta text; v_inexist text; v_semef text; v_total int; v_total0 int; v_colide text;
  v_sql_acesso constant text := $q$select md5(concat(
      (select count(*) from app.permissions), ':', (select count(*) from app.profile_permissions), ':',
      (select count(*) from app.level_permission_defaults), ':', (select count(*) from app.access_module_functions), ':',
      (select count(*) from app.user_permission_overrides), ':', (select count(*) from app.user_profile_assignments)))$q$;
begin
  execute v_sql_acesso into v_antes;
  select count(*) into v_total0 from app.function_catalog;
  select string_agg(code, ', ') into v_colide from app.function_catalog where substr(code, 2)::int > 60;

  insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order, permission_codes) values
    ('F61', 'Cultos e eventos', 'Ver os cultos', 'Todos os níveis e o Master.', array['todos'], 'Já vale para todos', 'usuarios', 600, array['worship.view']),
    ('F62', 'Cultos e eventos', 'Marcar presença no culto', 'Todos os níveis e o Master.', array['todos'], 'Já vale para todos', 'usuarios', 610, array['worship.attendance.manage']),
    ('F63', 'Cultos e eventos', 'Criar e alterar cultos', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 620, array['worship.create','worship.update']),
    ('F64', 'Cultos e eventos', 'Aprovar eventos para a igreja toda', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 630, array['worship.events.approve']),
    ('F65', 'Cultos e eventos', 'Ver eventos da liderança', 'Líder, Supervisor, Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 640, array['worship.events.leadership_view']),
    ('F66', 'Cultos e eventos', 'Cadastrar locais', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 650, array['worship.locations.manage']),
    ('F67', 'Cultos e eventos', 'Lançar dízimos e ofertas do culto e evento', 'Secretaria, Tesouraria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Secretaria ou Tesouraria)', 'usuarios', 660, array['worship.financial.report']),
    ('F68', 'Cultos e eventos', 'Ver os dízimos e ofertas lançados', 'Secretaria, Tesouraria, Pastor com acesso financeiro e exclusões e Master.', array['adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 670, array['worship.financial.view']),
    ('F69', 'Usuários e acessos', 'Ver usuários e acessos', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 680, array['access.user.view','access.view']),
    ('F70', 'Usuários e acessos', 'Ver e aprovar pedidos de acesso', 'Pastor e Master. Só o Master aprova alguém como Pastor ou Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 690, array['access.request.view','access.request.approve']),
    ('F71', 'Usuários e acessos', 'Alterar o nível de um usuário', 'Pastor e Master. Só o Master dá ou tira Pastor, Master e acessos sensíveis. O Pastor não altera o próprio nível.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 700, array['access.user.change_profile']),
    ('F72', 'Usuários e acessos', 'Suspender e reativar acesso', 'Pastor e Master. Ninguém suspende o próprio acesso, só o Master age sobre um Master e o único Master não pode ser suspenso.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 710, array['access.user.suspend','access.user.reactivate']),
    ('F73', 'Usuários e acessos', 'Redefinir senha de um usuário', 'Pastor e Master. Senha de Master, de Pastor ou de quem tem acesso sensível, só o Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 720, array['auth.user.reset_password']),
    ('F74', 'Usuários e acessos', 'Corrigir usuário e e-mail de login', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', 'usuarios', 730, array['auth.user.correct_login']),
    ('F75', 'Atendimento WhatsApp', 'Ver as conversas do WhatsApp', 'Atendente WhatsApp, Gestor do Atendimento e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Atendente ou Gestor do Atendimento)', 'usuarios', 740, array['atend.conversations.view']),
    ('F76', 'Atendimento WhatsApp', 'Responder, assumir e encerrar conversas', 'Atendente WhatsApp, Gestor do Atendimento e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Atendente ou Gestor do Atendimento)', 'usuarios', 750, array['atend.conversations.reply']),
    ('F77', 'Atendimento WhatsApp', 'Ver conversas sensíveis', 'Gestor do Atendimento e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Gestor do Atendimento)', 'usuarios', 760, array['atend.sensitive.view']),
    ('F78', 'Atendimento WhatsApp', 'Configurar o atendimento e os envios', 'Gestor do Atendimento e Master: respostas automáticas, inteligência artificial e envios para grupos de pessoas.', array['adicional'], 'Ficha da pessoa, em Usuários (Gestor do Atendimento)', 'usuarios', 770, array['atend.manage']),
    ('F79', 'Gabinete', 'Abrir o Gabinete', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 780, array['pastoral.cabinet.view']),
    ('F80', 'Gabinete', 'Ter agenda pastoral e atender', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 790, array['pastoral.care']),
    ('F81', 'Gabinete', 'Agendar atendimentos pastorais', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 800, array['pastoral.schedule']),
    ('F82', 'Planejamento Estratégico', 'Ver o planejamento estratégico', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 810, array['planning.view']),
    ('F83', 'Planejamento Estratégico', 'Definir o planejamento estratégico', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 820, array['planning.manage']),
    ('F84', 'Treinamentos e reuniões', 'Criar treinamento ou reunião', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 830, array['general_meetings.create']),
    ('F85', 'Instituto', 'Abrir o Instituto', 'Pastor, Secretaria, Voluntário Instituto, Professor do Instituto, Profissional de saúde e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 840, array['institute.view']),
    ('F86', 'Instituto', 'Gerenciar cursos, turmas e matrículas', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 850, array['institute.courses.manage','institute.offerings.manage','institute.enrollments.manage']),
    ('F87', 'Instituto', 'Gerenciar aulas, agendamentos e presenças', 'Pastor, Secretaria, Voluntário Instituto e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 860, array['institute.sessions.manage','institute.attendance.manage']),
    ('F88', 'Instituto', 'Lançar presença nas próprias aulas', 'Professor do Instituto e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Professor do Instituto)', 'usuarios', 870, array['institute.classes.teach']),
    ('F89', 'Instituto', 'Gerenciar a equipe do Instituto', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 880, array['institute.staff.manage']),
    ('F90', 'Instituto', 'Atender na agenda de saúde', 'Profissional de saúde e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Profissional de saúde)', 'usuarios', 890, array['institute.care.health']),
    ('F91', 'Instituto', 'Atender na agenda pastoral do Instituto', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 900, array['institute.care.pastoral']),
    ('F92', 'Instituto', 'Ver os nomes dos pacientes em todas as agendas', 'Secretaria e Master.', array['adicional'], 'Ficha da pessoa, em Usuários (Secretaria)', 'usuarios', 910, array['institute.patient_names.view']),
    ('F93', 'Farmácia e Mercado Solidário', 'Abrir a Farmácia Solidária', 'Pastor, Secretaria, Voluntário Instituto, Profissional de saúde e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 920, array['pharmacy.view']),
    ('F94', 'Farmácia e Mercado Solidário', 'Receitas e entregas da Farmácia', 'Profissional de saúde e Master: receitas, entregas, estornos e limites.', array['adicional'], 'Ficha da pessoa, em Usuários (Profissional de saúde)', 'usuarios', 930, array['pharmacy.prescriptions.view','pharmacy.prescriptions.manage','pharmacy.deliveries.create','pharmacy.deliveries.complete','pharmacy.deliveries.reverse','pharmacy.limits.manage']),
    ('F95', 'Farmácia e Mercado Solidário', 'Auditar a Farmácia', 'Só o Master.', array['master'], 'Não se libera por padrão: só o Master', 'usuarios', 940, array['pharmacy.audit']),
    ('F96', 'Farmácia e Mercado Solidário', 'Ver o estoque e cadastrar produtos solidários', 'Pastor, Secretaria, Voluntário Instituto, Profissional de saúde e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 950, array['solidarity_inventory.view','solidarity_inventory.products.manage']),
    ('F97', 'Farmácia e Mercado Solidário', 'Abrir o Mercado Solidário, registrar entrega e movimentar estoque', 'Pastor, Secretaria, Voluntário Instituto e Master. A entrega registrada já fica concluída.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 960, array['solidarity_market.view','solidarity_market.deliveries.create','solidarity_market.inventory.entry','solidarity_market.inventory.adjust']),
    ('F98', 'Farmácia e Mercado Solidário', 'Estornar no Mercado e definir limites', 'Pastor, Secretaria e Master. Quem registrou a entrega pode estornar a própria no mesmo dia.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 970, array['solidarity_market.deliveries.reverse','solidarity_market.inventory.reverse','solidarity_market.limits.manage'])
  on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail,
    how_released = excluded.how_released, where_text = excluded.where_text, where_target = excluded.where_target,
    sort_order = excluded.sort_order, permission_codes = excluded.permission_codes, updated_at = now();
  
  execute v_sql_acesso into v_depois;
  select count(*) into v_total from app.function_catalog;
  select string_agg(p.code, ', ') into v_falta from app.permissions p join app.access_module_functions f on f.permission_id = p.id
   where p.is_active and f.module_code in ('cultos','access','atendimento','pastoral','planning','training','config','institute')
     and not exists (select 1 from app.permission_no_effect n where n.permission_id = p.id and n.is_active)
     and not exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));
  select string_agg(x, ', ') into v_inexist from app.function_catalog c, unnest(c.permission_codes) x
   where not exists (select 1 from app.permissions p where p.code = x and p.is_active);
  select string_agg(p.code, ', ') into v_semef from app.permission_no_effect n join app.permissions p on p.id = n.permission_id
   where n.is_active and exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));

  raise exception 'TESTE CAT_FUNC_5 CONCLUIDO (nada foi gravado): total % -> % | colisao=% | sem descricao=% | inexistentes=% | sem efeito descritas=% | acesso inalterado=%',
    v_total0, v_total, coalesce(v_colide,'nenhuma'), coalesce(v_falta,'nenhuma'), coalesce(v_inexist,'nenhuma'), coalesce(v_semef,'nenhuma'), v_antes = v_depois;
end $t$;
