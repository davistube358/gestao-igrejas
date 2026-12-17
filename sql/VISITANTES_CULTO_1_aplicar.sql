-- =====================================================================
-- VISITANTES_CULTO_1 · APLICAR
-- O número "Visitantes cadastrados" do culto/evento passa a vir do banco:
-- conta os visitantes registrados naquele culto (app.church_event_participants, papel 'visitante').
-- Antes o app esperava o campo visitor_count, que não existe no banco, e mostrava sempre 0.
--
-- Regras da contagem:
--  * conta cada pessoa uma vez por culto (cadastro duplicado mesclado conta como a pessoa que ficou);
--  * entra o 1º cadastro (cadastro_visitante) e a volta de visitante já cadastrado (visita_igreja);
--  * a volta de quem já participava de um GC no dia do culto NÃO conta (regra já escrita em Relatórios);
--  * não conta inscrição cancelada nem cadastro excluído (church_people da igreja só com status 'closed');
--  * só eventos da igreja (ministry_id nulo), da igreja pedida.
-- Permissões: qualquer conta com acesso ativo à igreja vê os NÚMEROS (Início, Relatórios, Ficha).
--             A LISTA de nomes só vai para quem tem people.view.
-- Somente leitura: nada é gravado, nenhuma tabela muda.
-- APLICADO em 17/12/2026 pelo conector, com aprovação do Diogo; conferido: Culto Quarta 16/12 (Viver) = 2, Evangelismo 12/12 = 11.
-- =====================================================================
create or replace function app.v39_event_visitors(p_church_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, app, private
as $f$
declare v_lista boolean;
begin
  if not app.v39_has_church_access(p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  v_lista := private.v39_pode(p_church_id, 'people.view');

  return coalesce((
    with b as (
      select p.event_id, coalesce(pe.merged_into_person_id, pe.id) as pid,
             bool_or(coalesce(p.notes, '') <> 'visita_igreja') as novo,
             min((e.starts_at at time zone 'America/Sao_Paulo')::date) as dia
        from app.church_event_participants p
        join app.church_events e on e.id = p.event_id and e.church_id = p_church_id and e.ministry_id is null
        join app.people pe on pe.id = p.person_id
       where p.participation_role = 'visitante'
         and p.registration_status <> 'cancelled'
         and p.attendance_status = 'present'
         and exists (select 1 from app.church_people cp
                      where cp.church_id = p_church_id
                        and cp.person_id = coalesce(pe.merged_into_person_id, pe.id)
                        and cp.status <> 'closed')
       group by 1, 2
    ), v as (
      /* volta de quem já participava de um GC no dia do culto não é visitante (regra de Relatórios) */
      select b.* from b
       where b.novo
          or not exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
                          where gm.person_id = b.pid and g.church_id = p_church_id and gm.role_type = 'participant'
                            and (gm.started_at is null or gm.started_at <= b.dia)
                            and (gm.ended_at is null or gm.ended_at >= b.dia))
    ), d as (
      select v.event_id, v.pid, v.novo,
             case when x.anonymized_at is not null then 'Anonimizado'
                  else coalesce(nullif(btrim(x.preferred_name), ''), x.full_name) end as nome,
             (select a.district from app.person_addresses a
               where a.person_id = v.pid and (a.valid_until is null or a.valid_until >= current_date)
               order by a.is_primary desc nulls last, a.updated_at desc nulls last limit 1) as bairro,
             (select bool_or(cp.accepts_home_visit) from app.church_people cp
               where cp.church_id = p_church_id and cp.person_id = v.pid and cp.status <> 'closed') as aceita,
             exists (select 1 from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
                      where gm.person_id = v.pid and g.church_id = p_church_id and gm.role_type = 'participant'
                        and gm.status = 'active' and gm.ended_at is null) as no_gc
        from v join app.people x on x.id = v.pid
    )
    select jsonb_agg(jsonb_build_object(
             'id', t.event_id, 'n', t.n, 'novos', t.novos, 'retornos', t.n - t.novos)
             || case when v_lista then jsonb_build_object('visitantes', t.lista) else '{}'::jsonb end)
      from (select d.event_id, count(*)::int as n, count(*) filter (where d.novo)::int as novos,
                   jsonb_agg(jsonb_build_object(
                     'nome', d.nome, 'bairro', coalesce(d.bairro, ''),
                     'aceitaVisita', case when d.aceita then 'Sim' else 'Não' end,
                     'gc', d.no_gc, 'retorno', not d.novo) order by d.nome) as lista
              from d group by d.event_id) t
  ), '[]'::jsonb);
end
$f$;

revoke all on function app.v39_event_visitors(uuid) from public, anon;
grant execute on function app.v39_event_visitors(uuid) to authenticated;

comment on function app.v39_event_visitors(uuid) is
  'VISITANTES_CULTO_1: visitantes registrados por culto/evento da igreja (contagem para todos com acesso; nomes só com people.view).';
