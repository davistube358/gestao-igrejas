-- PUBLICO_EXTRA_1_reverter. Para se algum envio já tiver pessoas além do público (nada é apagado sozinho).
begin;
do $c$ begin
  if exists (select 1 from app.atend_broadcasts where audience <> 'people' and audience_people is not null)
     or exists (select 1 from app.church_event_messages where audience <> 'people' and audience_people is not null) then
    raise exception 'PUBLICO_EXTRA_1: ha envios com pessoas alem do publico; trate antes de reverter'; end if;
end $c$;
alter table app.atend_broadcasts drop constraint atend_broadcasts_people_check, add constraint atend_broadcasts_people_check check ((audience = 'people') = (audience_people is not null and cardinality(audience_people) between 1 and 500));
alter table app.church_event_messages drop constraint church_event_messages_people_check, add constraint church_event_messages_people_check check ((audience = 'people') = (audience_people is not null and cardinality(audience_people) between 1 and 500));
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 2 loop
      n := (length(d) - length(replace(d, p_pares[i*2-1], ''))) / length(p_pares[i*2-1]);
      if n <> 1 then raise exception 'PUBLICO_EXTRA_1: % trecho % aparece % vez(es), esperado 1', p_fn, i, n; end if;
      d := replace(d, p_pares[i*2-1], p_pares[i*2]);
    end loop;
    execute d;
  end $tr$;
select pg_temp.troca('private.atend_broadcast_people(uuid,text,uuid,uuid[])'::regprocedure, array[
  'and (case p_audience',
  'and case p_audience',
  'else false end or (p_audience <> ''people'' and cp.status not in (''closed'',''transferred'',''inactive'') and p.id = any(p_people)))',
  'else false end']);
select pg_temp.troca('private.atend_broadcast_check_audience(uuid,text,uuid,uuid[])'::regprocedure, array[
  'if p_audience = ''people'' or p_people is not null then',
  'if p_audience = ''people'' then']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  '/* extras */ ',
  'if v_aud <> ''people'' then v_people := null; end if; ']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  '/* extras */ ',
  'if v_aud <> ''people'' then v_people := null; end if; ']);
commit;
