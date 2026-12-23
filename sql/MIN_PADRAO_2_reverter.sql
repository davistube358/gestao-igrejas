-- MIN_PADRAO_2 · REVERTER (volta aos dois pontos separados)
begin;
do $p$
declare v text := pg_get_functiondef('private.atend_dispatch_candidates'::regproc); i int; j int;
  v_volta text := $a$if a.action_code = 'visitante_boas_vindas' then$a$;
begin
  i := position($a$if a.action_code = 'min_escala' then   -- MIN_PADRAO_2$a$ in v);
  j := position($a$elsif a.action_code = 'visitante_boas_vindas' then$a$ in v);
  if i = 0 or j < i then raise exception 'MIN_PADRAO_2 nao esta aplicado.'; end if;
  execute overlay(v placing v_volta from i for j - i + length('elsif a.action_code = ''visitante_boas_vindas'' then'));
end $p$;
update app.atend_automation_catalog set name = 'Ministérios: escala', source_module = 'kids',
       description = 'Aviso a quem foi escalado, com confirmação por 1 ou 2.', manual_where = 'Ministérios › Escala' where code = 'min_escala';
update app.atend_automation_catalog set listed = true where code = 'kids_escala';
-- antes da união só a Viver Church Matão tinha o do Kids ligado, e nenhuma o dos ministérios
update app.atend_automations set enabled = true, mode = 'automatic', updated_at = now() where action_code = 'kids_escala' and church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
update app.atend_automations set enabled = false, mode = 'manual', updated_at = now() where action_code = 'min_escala' and church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
commit;
