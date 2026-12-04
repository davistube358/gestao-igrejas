-- GC_AGENDA_1 APLICAR: rodar só com aprovação do Diogo.
-- GC_AGENDA_1: o app passa a LER o dia e o horário do GC (app.growth_group_schedules).
-- A gravação já existia (app.set_growth_group_schedule); faltava a leitura: a tabela tem RLS sem política de SELECT
-- e sem grant para authenticated, por isso o cartão do GC mostrava "dia não definido".
-- Leitura só por RPC: conta ativa + acesso ativo à igreja (app.v39_has_church_access) e, por GC, o mesmo critério de ver o GC
-- (private.can_view_growth_group ou private.v39_gc_pode(..., 'gcs.view')). Não altera tabela nem dado.
create or replace function app.v39_gc_agendas(p_church_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
begin
  if p_church_id is null or not app.v39_has_church_access(p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'gcId', x.growth_group_id, 'id', x.id, 'diaSemana', x.weekday,
             'horario', to_char(x.start_time, 'HH24:MI'), 'fim', coalesce(to_char(x.end_time, 'HH24:MI'), ''),
             'frequencia', x.frequency_type, 'desde', x.valid_from) order by x.growth_group_id)
      from (select distinct on (s.growth_group_id) s.*
              from app.growth_group_schedules s
              join app.growth_groups g on g.id = s.growth_group_id
             where g.church_id = p_church_id
               and s.is_active
               and s.valid_from <= current_date
               and (s.valid_until is null or s.valid_until >= current_date)
               and (private.can_view_growth_group(g.id) or private.v39_gc_pode(g.id, 'gcs.view'))
             order by s.growth_group_id, s.valid_from desc, s.created_at desc) x), '[]'::jsonb);
end $f$;

revoke all on function app.v39_gc_agendas(uuid) from public, anon;
grant execute on function app.v39_gc_agendas(uuid) to authenticated;
comment on function app.v39_gc_agendas(uuid) is 'GC_AGENDA_1: dia/horario vigente de cada GC que o usuario pode ver na igreja.';
