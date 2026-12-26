-- CAT_FUNC_4: teste com rollback (nada é gravado)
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
  
  execute v_sql_acesso into v_depois;
  select count(*) into v_itens from app.function_catalog where area = 'Pessoas';
  select count(*) into v_total from app.function_catalog;
  select string_agg(p.code, ', ') into v_falta from app.permissions p
   where p.code like 'people.%' and p.is_active
     and not exists (select 1 from app.permission_no_effect n where n.permission_id = p.id and n.is_active)
     and not exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));
  select string_agg(x, ', ') into v_inexist from app.function_catalog c, unnest(c.permission_codes) x
   where not exists (select 1 from app.permissions p where p.code = x and p.is_active);
  select string_agg(p.code, ', ') into v_semef from app.permission_no_effect n join app.permissions p on p.id = n.permission_id
   where n.is_active and exists (select 1 from app.function_catalog c where p.code = any (c.permission_codes));

  raise exception 'TESTE CAT_FUNC_4 CONCLUIDO (nada foi gravado): itens Pessoas=% | total % -> % | sem descricao=% | inexistentes=% | sem efeito descritas=% | acesso inalterado=%',
    v_itens, v_total0, v_total, coalesce(v_falta,'nenhuma'), coalesce(v_inexist,'nenhuma'), coalesce(v_semef,'nenhuma'), v_antes = v_depois;
end $t$;
