-- PUBLICO_EXTRA_1_aplicar. Rodar SÓ depois do PUBLICO_EXTRA_1_teste_rollback passar e com aprovação do Diogo.
begin;
do $c$ begin
  if position('/* extras */' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) > 0 then raise exception 'PUBLICO_EXTRA_1 ja esta aplicado'; end if;
end $c$;
-- "+ Pessoa": audience_people passa a valer também como pessoas ALÉM do público (grupo, GC, ministério etc.) no comunicado
-- e na mensagem do culto/evento. No público "Pessoas escolhidas" nada muda. Todos os envios já passam b.audience_people.
alter table app.atend_broadcasts drop constraint atend_broadcasts_people_check, add constraint atend_broadcasts_people_check check ((audience <> 'people' or audience_people is not null) and (audience_people is null or cardinality(audience_people) between 1 and 500));
alter table app.church_event_messages drop constraint church_event_messages_people_check, add constraint church_event_messages_people_check check ((audience <> 'people' or audience_people is not null) and (audience_people is null or cardinality(audience_people) between 1 and 500));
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
  'and case p_audience',
  'and (case p_audience',
  'else false end',
  'else false end or (p_audience <> ''people'' and cp.status not in (''closed'',''transferred'',''inactive'') and p.id = any(p_people)))']);
select pg_temp.troca('private.atend_broadcast_check_audience(uuid,text,uuid,uuid[])'::regprocedure, array[
  'if p_audience = ''people'' then',
  'if p_audience = ''people'' or p_people is not null then']);
select pg_temp.troca('app.atend_broadcast_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud <> ''people'' then v_people := null; end if; ',
  '/* extras */ ']);
select pg_temp.troca('app.event_message_save(uuid,jsonb)'::regprocedure, array[
  'if v_aud <> ''people'' then v_people := null; end if; ',
  '/* extras */ ']);
commit;
select position('/* extras */' in pg_get_functiondef('app.event_message_save(uuid,jsonb)'::regprocedure)) > 0 as evento_ok,
       position('/* extras */' in pg_get_functiondef('app.atend_broadcast_save(uuid,jsonb)'::regprocedure)) > 0 as comunicado_ok;
