-- GC_AGENDA_2 TESTE (rollback): grava, confere e desfaz com 'TESTE GC_AGENDA_2 CONCLUIDO (nada foi gravado)'.
-- GC_AGENDA_2: dia e horário dos GCs que vieram da migração sem agenda (decisão do Diogo em 04/12/2026: quinta-feira, 20h, semanal).
-- Só GCs da Viver Church Matão SEM NENHUMA agenda em app.growth_group_schedules (não mexe em agenda existente). Vigência a partir de hoje.
-- Efeito no app: cartão e painel mostram "Quinta, 20:00 · Semanal"; o próximo encontro passa a ser calculado na quinta;
-- o "Novo encontro" já vem com 20:00 (editável). A finalização automática (v39_gc_ciclo) só usa a agenda quando o
-- encontro não tem horário; os encontros existentes de Matão têm horário, então nada muda para eles.
do $ag$
declare
  v_dua constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';   -- conta do Diogo (autor da decisão)
  n int; v_ids jsonb;
begin
  with novos as (
    insert into app.growth_group_schedules (growth_group_id, weekday, start_time, frequency_type, valid_from, is_active, created_by, updated_by)
    select g.id, 4, time '20:00', 'weekly', current_date, true, v_dua, v_dua
      from app.growth_groups g
     where g.church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426'   -- Viver Church Matão (GCs migrados)
       and not exists (select 1 from app.growth_group_schedules s where s.growth_group_id = g.id)
    returning growth_group_id)
  select count(*), coalesce(jsonb_agg(growth_group_id), '[]'::jsonb) into n, v_ids from novos;

  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  select g.church_id, v_dua, 'growth_group_schedule_defaulted', 'app', 'growth_group_schedules', g.id::text, 'administrative', 'standard', 'success', 'migration',
         jsonb_build_object('script', 'GC_AGENDA_2', 'regra', 'GC sem agenda na migracao: quinta 20:00 semanal (decisao do Diogo 04/12/2026)')
    from app.growth_groups g where g.id in (select (x #>> '{}')::uuid from jsonb_array_elements(v_ids) x);

  -- conferência
  if exists (select 1 from app.growth_groups g where g.church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426' and not exists (select 1 from app.growth_group_schedules s where s.growth_group_id = g.id)) then
    raise exception 'FALHOU: ainda há GC sem agenda'; end if;
  if exists (select growth_group_id from app.growth_group_schedules where is_active and valid_until is null group by 1 having count(*) > 1) then
    raise exception 'FALHOU: GC com mais de uma agenda aberta'; end if;
  if n <> 5 then raise exception 'FALHOU: esperava 5 GCs (Viver Church Matão), achou %', n; end if;
  if exists (select 1 from jsonb_array_elements(v_ids) x join app.growth_groups g on g.id = (x #>> '{}')::uuid where g.church_id <> '51ee3c29-8b22-4492-a2ee-b3d7969f5426') then
    raise exception 'FALHOU: mexeu em GC de outra igreja'; end if;
  raise exception 'TESTE GC_AGENDA_2 CONCLUIDO (nada foi gravado): % GCs ganhariam quinta 20:00 semanal', n;
end $ag$;
