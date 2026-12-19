-- WA_GRUPOS_1_reverter: remove as tabelas e RPCs de grupos de WhatsApp. Recusa se houver grupo liberado ou histórico. Conferido no T6 do teste.
begin;
-- ===== WA_GRUPOS_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_wa_groups) or exists (select 1 from app.atend_wa_group_history) then
    raise exception 'WA_GRUPOS_1 reverter: há grupos liberados ou histórico gravado; o reverter não apaga dados';
  end if;
end $g$;
drop function app.atend_wa_groups_list(uuid, boolean);
drop function app.atend_wa_group_release(uuid, jsonb);
drop function app.atend_wa_group_inactivate(uuid, uuid, text);
drop function app.atend_wa_group_reactivate(uuid, uuid, text);
drop function private.atend_wa_group_json(app.atend_wa_groups);
drop table app.atend_wa_group_history;
drop table app.atend_wa_groups;
commit;
