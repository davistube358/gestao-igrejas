-- WA_GRUPOS_2 (reverter): só funciona se ainda não houver comunicado nem envio para grupo (nada é apagado).
begin;
do $r$
declare d record;
begin
  if exists (select 1 from app.atend_broadcasts where audience = 'wa_group') or exists (select 1 from app.atend_wa_group_sends) then
    raise exception 'WA_GRUPOS_2: ja ha comunicados para grupos; nao reverter';
  end if;
  for d in select def from private.wa_grupos2_backup loop execute d.def; end loop;
end $r$;
drop function app.edge_atend_claim_group_outbound(integer), app.edge_atend_mark_group_outbound(uuid,boolean,text,text),
  private.atend_wa_group_arr(uuid,jsonb,text,text[]), private.atend_wa_group_used(uuid),
  private.atend_broadcast_enqueue_wa(app.atend_broadcasts,app.atend_channels,integer), private.atend_wa_group_pending(uuid),
  private.atend_wa_group_set(uuid,text), private.atend_wa_group_counts(app.atend_broadcasts);
drop table app.atend_wa_group_sends;
alter table app.atend_broadcasts drop constraint atend_broadcasts_wa_group_chk;
alter table app.atend_broadcasts drop column wa_group_ids;
alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check
  check (audience in ('all','members','visitors','gc','ministry','people','group'));
drop table private.wa_grupos2_backup;
commit;
