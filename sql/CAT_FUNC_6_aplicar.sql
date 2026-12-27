-- CAT_FUNC_6: GC, Ministérios e Kids no cadastro de funções (só descrição; não muda acesso)
-- Aplicar depois do teste com rollback.

insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order, permission_codes) values
  ('F99', 'GC', 'Criar GC', 'Pastor, Supervisor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 990, array['gcs.create']),
  ('F100', 'GC', 'Ver o GC e os encontros', 'Quem é do GC (líder, co-líder, anfitrião e participantes), o supervisor do setor, o Pastor e o Master. Voluntário participante, só se o Master liberar.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1000, array['gcs.view','gcs.meetings.view']),
  ('F101', 'GC', 'Fazer a chamada, editar o encontro e montar a escala', 'Liderança e participantes do GC, o Pastor e o Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1010, array['gcs.attendance.manage','gcs.meetings.update','gcs.assignments.manage']),
  ('F102', 'GC', 'Abrir encontro do GC', 'Líder, co-líder, supervisor do setor, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1020, array['gcs.meetings.create']),
  ('F103', 'GC', 'Alterar o GC e a situação das pessoas', 'Líder, co-líder, supervisor do setor, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1030, array['gcs.update','gcs.manage_memberships']),
  ('F104', 'GC', 'Lançar dízimos e ofertas do GC', 'Líder, co-líder, supervisor do setor, Master e o Pastor com acesso financeiro e exclusões.', array['vinculo','adicional'], 'No cadastro do GC, do ministério ou do setor', null, 1040, array['gcs.financial.report']),
  ('F105', 'GC', 'Encerrar ou reativar o GC', 'Supervisor do setor, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1050, array['gcs.status']),
  ('F106', 'GC', 'Excluir o GC', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 1060, array['gcs.delete']),
  ('F107', 'Ministérios', 'Criar ministérios e cuidar de todos', 'Pastor e Master.', array['nivel'], 'Nível ou adicional da pessoa, em Usuários', 'usuarios', 1070, array['ministries.manage']),
  ('F108', 'Ministérios', 'Ver o ministério', 'A equipe do ministério, o Pastor e o Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1080, array['ministries.view']),
  ('F109', 'Ministérios', 'Cuidar da equipe, funções, eventos e escalas', 'Líder ou auxiliar, só no próprio ministério, o Pastor e o Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1090, array['ministries.details.manage','ministries.functions.manage','ministries.members.manage','ministries.events.manage','ministries.schedules.manage']),
  ('F110', 'Ministérios', 'Responder convite de escala', 'Quem é da equipe do ministério.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 1100, array['ministries.schedules.respond']),
  ('F111', 'Kids', 'Check-in, cadastro e ficha da criança', 'Líder e voluntários da equipe do Kids, o Pastor e o Master: entrada e saída, família, ficha e autorização do responsável.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1110, array['kids.checkin','kids.register','kids.child_profile','kids.consent']),
  ('F112', 'Kids', 'Inativar família e passar de turma', 'Líder ou auxiliar do Kids, o Pastor e o Master. Inclui decidir trocas de escala.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 1120, array['kids.families.manage','kids.graduate'])
on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail,
  how_released = excluded.how_released, where_text = excluded.where_text, where_target = excluded.where_target,
  sort_order = excluded.sort_order, permission_codes = excluded.permission_codes, updated_at = now();

update app.function_catalog set title = 'Cuidar de treinamentos e reuniões',
  detail = 'Criar, editar e fazer a chamada: Pastor e Master. Quem é responsável pela reunião também faz a chamada.', updated_at = now()
 where code = 'F84';
update app.function_catalog set permission_codes = array['privacy.manage','privacy.requests.manage','audit.view','sensitive_access.audit'], updated_at = now()
 where code = 'F28';

select count(*) as total from app.function_catalog where is_active;
