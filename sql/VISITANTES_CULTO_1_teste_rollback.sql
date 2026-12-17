-- =====================================================================
-- VISITANTES_CULTO_1 · TESTE COM ROLLBACK
-- GERADO por sql/gerar_visitantes_culto1.py a partir do VISITANTES_CULTO_1_aplicar.sql, do _reverter.sql e deste modelo.
-- Usa a Igreja Demonstração 2Gather. NÃO GRAVA NADA: o raise final desfaz tudo.
-- Casos: T1 conta 1º cadastro + volta, ignora cancelado e excluído · T2 master vê a lista
--        T3 tesouraria: lista só se tiver people.view · T4 sem acesso à igreja é recusado
--        T5 evento sem visitante não aparece · T6 duplicado mesclado conta uma vez
--        T8 volta de quem já está num GC não conta (1º cadastro conta) · T7 reverter
-- RODADO em 17/12/2026 pelo conector (projeto de produção): TESTE VISITANTES_CULTO_1 CONCLUIDO (nada foi gravado): T1 T2 T3(pv=true) T4 T5 T6 T8 T7
--   Obs.: na Demo a Tesouraria tem people.view, então o T3 conferiu o caso "com lista"; sem people.view a lista não vai (mesma condição).
-- =====================================================================
do $t$
declare
  v_ch      uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master  uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_tes     uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';
  v_fora    uuid := '2d963392-1274-4ce9-8daa-52a7a15d7802';
  p1 uuid := 'e8a71c7a-a04c-452e-b843-9f847328ad91';
  p2 uuid := '2bd3b3bf-f6a1-4293-8401-e04f154ab376';
  p3 uuid := '1c0a05d9-99ae-48e0-ad7d-1ba9036dd0cb';
  p4 uuid := 'fcb22265-6056-414b-9525-ebd3d8936344';
  p5 uuid := '1e51634b-f453-4f8f-a3b3-e4dd068a9665';   -- participante de GC da Demo
  v_ev uuid; v_ev2 uuid; v_dup uuid; r jsonb; e jsonb; v_res text := ''; v_tes_pv boolean;
begin
  execute $h$ create or replace function pg_temp.q(p_auth uuid, p_sql text) returns jsonb language plpgsql as $x$
  declare r jsonb; begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true);
    set local role authenticated;
    execute p_sql into r;
    reset role; return coalesce(r, 'null'::jsonb);
  exception when others then reset role; return jsonb_build_object('erro', sqlerrm);
  end $x$ $h$;
  execute $h$ create or replace function pg_temp.ok(p_cond boolean, p_msg text) returns void language plpgsql as $x$ begin
    if not coalesce(p_cond, false) then raise exception 'FALHOU: %', p_msg; end if; end $x$ $h$;

  if to_regprocedure('app.v39_event_visitors(uuid)') is not null then raise exception 'VISITANTES_CULTO_1 ja aplicado'; end if;

  -- APLICAR (corpo idêntico ao arquivo)
  execute $APLICAR$-- =====================================================================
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
$APLICAR$;

  -- dados de teste: dois eventos da Demo e 5 registros de visitante
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'TESTE VISITANTES_CULTO_1', 'Culto', now(), now() + interval '2 hours', 'open') returning id into v_ev;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'TESTE VISITANTES_CULTO_1 vazio', 'Culto', now(), now() + interval '2 hours', 'open') returning id into v_ev2;
  insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status, notes, checked_in_at) values
    (v_ev, p1, 'visitante', 'confirmed', 'present', 'cadastro_visitante', now()),
    (v_ev, p2, 'visitante', 'confirmed', 'present', 'visita_igreja', now()),
    (v_ev, p3, 'visitante', 'cancelled', 'present', 'cadastro_visitante', now()),
    (v_ev, p4, 'visitante', 'confirmed', 'present', 'cadastro_visitante', now());
  update app.church_people set status = 'closed', ended_at = current_date where church_id = v_ch and person_id = p4;

  -- T1
  r := pg_temp.q(v_master, format('select app.v39_event_visitors(%L)', v_ch));
  perform pg_temp.ok(r->>'erro' is null, 'T1 master leu: ' || coalesce(r->>'erro', ''));
  select x into e from jsonb_array_elements(r) x where x->>'id' = v_ev::text;
  perform pg_temp.ok((e->>'n')::int = 2, 'T1 n=2, veio ' || coalesce(e->>'n', 'nulo'));
  perform pg_temp.ok((e->>'novos')::int = 1 and (e->>'retornos')::int = 1, 'T1 novos=1 retornos=1: ' || e::text);
  v_res := v_res || 'T1 ';

  -- T2
  perform pg_temp.ok(jsonb_array_length(e->'visitantes') = 2, 'T2 lista com 2 nomes: ' || e::text);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(e->'visitantes') v where (v->>'retorno')::boolean), 'T2 marca retorno');
  v_res := v_res || 'T2 ';

  -- T3
  perform set_config('request.jwt.claims', json_build_object('sub', v_tes, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_tes::text, true);
  v_tes_pv := private.v39_pode(v_ch, 'people.view');
  r := pg_temp.q(v_tes, format('select app.v39_event_visitors(%L)', v_ch));
  perform pg_temp.ok(r->>'erro' is null, 'T3 tesouraria leu: ' || coalesce(r->>'erro', ''));
  select x into e from jsonb_array_elements(r) x where x->>'id' = v_ev::text;
  perform pg_temp.ok((e->>'n')::int = 2, 'T3 tesouraria ve o numero');
  perform pg_temp.ok((e ? 'visitantes') = v_tes_pv, 'T3 lista so com people.view (tem=' || v_tes_pv || ')');
  v_res := v_res || 'T3(pv=' || v_tes_pv || ') ';

  -- T4
  r := pg_temp.q(v_fora, format('select app.v39_event_visitors(%L)', v_ch));
  perform pg_temp.ok(r->>'erro' is not null, 'T4 sem acesso deveria ser recusado: ' || r::text);
  v_res := v_res || 'T4 ';

  -- T5
  r := pg_temp.q(v_master, format('select app.v39_event_visitors(%L)', v_ch));
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev2::text), 'T5 evento vazio fora');
  v_res := v_res || 'T5 ';

  -- T6: p2 vira duplicado mesclado em p1 → p1 conta uma vez
  update app.people set status = 'merged', merged_into_person_id = p1, merged_at = now() where id = p2;
  r := pg_temp.q(v_master, format('select app.v39_event_visitors(%L)', v_ch));
  select x into e from jsonb_array_elements(r) x where x->>'id' = v_ev::text;
  perform pg_temp.ok((e->>'n')::int = 1, 'T6 mesclado conta uma vez: ' || coalesce(e::text, 'nulo'));
  v_res := v_res || 'T6 ';

  -- T8: participante de GC registrado como visita não conta; se fosse 1º cadastro, conta
  insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status, notes, checked_in_at)
  values (v_ev2, p5, 'visitante', 'confirmed', 'present', 'visita_igreja', now());
  r := pg_temp.q(v_master, format('select app.v39_event_visitors(%L)', v_ch));
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev2::text), 'T8 membro de GC fora: ' || r::text);
  update app.church_event_participants set notes = 'cadastro_visitante' where event_id = v_ev2 and person_id = p5;
  r := pg_temp.q(v_master, format('select app.v39_event_visitors(%L)', v_ch));
  select x into e from jsonb_array_elements(r) x where x->>'id' = v_ev2::text;
  perform pg_temp.ok((e->>'n')::int = 1 and (e->'visitantes'->0->>'gc')::boolean, 'T8 1o cadastro conta e marca GC: ' || coalesce(e::text, 'nulo'));
  v_res := v_res || 'T8 ';

  -- T7 reverter
  execute $REVERTER$-- VISITANTES_CULTO_1 · REVERTER
-- Remove só a função de leitura criada no aplicar. Nenhum dado é apagado.
-- Depois de reverter, o app volta a mostrar 0 em "Visitantes cadastrados" (comportamento anterior).
drop function if exists app.v39_event_visitors(uuid);
$REVERTER$;
  perform pg_temp.ok(to_regprocedure('app.v39_event_visitors(uuid)') is null, 'T7 reverter');
  v_res := v_res || 'T7';

  raise exception 'TESTE VISITANTES_CULTO_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
