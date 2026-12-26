-- CAT_FUNC_4: cadastro de funções de Pessoas (só descrição; não muda acesso de ninguém)
-- Aplicar depois do teste com rollback. Depende do CAT_FUNC_3 (coluna permission_codes).

insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order, permission_codes) values
  ('F55', 'Pessoas', 'Cadastrar pessoas', 'Todos os níveis e o Master. O app avisa quando a pessoa parece já estar cadastrada.', array['todos'], 'Já vale para todos', 'usuarios', 500, array['people.create']),
  ('F56', 'Pessoas', 'Ver a base de pessoas', 'Discípulo, Líder, Supervisor, Pastor, Secretaria, voluntário do Lar de Vida e Master veem a lista e a busca completas. Quem é só Voluntário não vê a lista.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 510, array['people.view']),
  ('F57', 'Pessoas', 'Ver pessoas com cadastro restrito', 'Pastor, Secretaria e Master.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 520, array['people.view_restricted']),
  ('F58', 'Pessoas', 'Alterar o cadastro e o CPF', 'Pastor, Secretaria e Master. Quem cadastrou a pessoa pode corrigir o cadastro por 48 horas, menos o CPF.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 530, array['people.update']),
  ('F59', 'Pessoas', 'Colocar ou remover a foto', 'Colocar: Pastor e Master. Remover: também quem pode alterar o cadastro.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 540, array['people.photo.manage']),
  ('F60', 'Pessoas', 'Editar as etapas da jornada', 'Pastor, Secretaria e Master. A mudança vale para a igreja toda.', array['nivel','adicional'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 550, array['people.journey.manage'])
on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail,
  how_released = excluded.how_released, where_text = excluded.where_text, where_target = excluded.where_target,
  sort_order = excluded.sort_order, permission_codes = excluded.permission_codes, updated_at = now();

select code, title, how_released from app.function_catalog where area = 'Pessoas' order by sort_order;
