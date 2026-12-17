-- GRUPOS_1_reverter: volta as funções e restrições como eram e retira os grupos. Conferido no T7 do teste.
-- Recusa se houver grupo gravado ou envio com público Grupo.
begin;
-- ===== GRUPOS_1 (reverter) =====
do $g$ begin
  if exists (select 1 from app.atend_broadcasts where audience = 'group') or exists (select 1 from app.church_event_messages where audience = 'group') then
    raise exception 'GRUPOS_1 reverter: há comunicado ou mensagem de evento com público Grupo; troque o público antes de reverter';
  end if;
  if exists (select 1 from app.msg_groups) then
    raise exception 'GRUPOS_1 reverter: há grupos de envio gravados; o reverter não apaga dados';
  end if;
end $g$;

create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 3 loop
      n := (length(d) - length(replace(d, p_pares[i*3-2], ''))) / length(p_pares[i*3-2]);
      if n <> p_pares[i*3]::integer then
        raise exception 'GRUPOS_1 reverter: % trecho % aparece % vez(es), esperado %', p_fn, i, n, p_pares[i*3]; end if;
      d := replace(d, p_pares[i*3-2], p_pares[i*3-1]);
    end loop;
    execute d;
  end $tr$;

select pg_temp.troca('private.atend_broadcast_check_audience(uuid,text,uuid,uuid[])'::regprocedure, array[
  'not in (''all'',''members'',''visitors'',''gc'',''ministry'',''people'',''group'') then', 'not in (''all'',''members'',''visitors'',''gc'',''ministry'',''people'') then', '1',
  '    if p_audience = ''group'' and not exists (select 1 from app.msg_groups where id = p_ref and church_id = p_church_id and status = ''active'') then
      perform app.raise_domain_error(''AUDIENCE_INVALID'', ''Grupo nao encontrado''); end if;
', '', '1']);
select pg_temp.troca('private.atend_broadcast_people(uuid,text,uuid,uuid[])'::regprocedure, array[
  '             when ''group'' then p.id in (select private.msg_group_people(p_church_id, p_ref))
', '', '1']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud not in (''gc'',''ministry'',''group'') then v_ref := null;', 'if v_aud not in (''gc'',''ministry'') then v_ref := null;', '1']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud not in (''gc'',''ministry'',''group'') then v_ref := null;', 'if v_aud not in (''gc'',''ministry'') then v_ref := null;', '1']);
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  ' when ''group'' then (select ''Grupo: '' || name from app.msg_groups where id = b.audience_ref) end,', ' end,', '1']);
select pg_temp.troca('private.evmsg_json(app.church_event_messages)'::regprocedure, array[
  ' when ''group'' then (select ''Grupo: '' || name from app.msg_groups where id = m.audience_ref) end,', ' end,', '1']);

alter table app.atend_broadcasts drop constraint atend_broadcasts_audience_check, drop constraint atend_broadcasts_check;
alter table app.atend_broadcasts add constraint atend_broadcasts_audience_check check (audience in ('all','members','visitors','gc','ministry','people')),
  add constraint atend_broadcasts_check check ((audience in ('gc','ministry')) = (audience_ref is not null));
alter table app.church_event_messages drop constraint church_event_messages_audience_check, drop constraint church_event_messages_check;
alter table app.church_event_messages add constraint church_event_messages_audience_check check (audience in ('all','members','visitors','gc','ministry','people')),
  add constraint church_event_messages_check check ((audience in ('gc','ministry')) = (audience_ref is not null));

drop function app.msg_groups_list(uuid, boolean);
drop function app.msg_group_preview(uuid, jsonb);
drop function app.msg_group_save(uuid, jsonb);
drop function app.msg_group_inactivate(uuid, uuid, text);
drop function private.msg_group_json(app.msg_groups);
drop function private.msg_group_spec(uuid, jsonb);
drop function private.msg_group_people(uuid, uuid);
drop function private.msg_group_spec_people(uuid, text, text[], boolean, uuid[]);
drop function private.msg_niveis(uuid);
drop table app.msg_group_history;
drop table app.msg_groups;

commit;
