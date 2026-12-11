-- =====================================================================
-- GC_VIS_1 · APLICAR
-- Cadastro de visitantes e membros (pedido do Diogo, 10/12/2026):
--   1) Visitante (ou membro) cadastrado NO GC fica no GC e NÃO vai para a fila do supervisor.
--      O cadastro guarda que foi feito no GC e em qual GC (para controle e análise):
--        - app.church_people.registration_origin = 'visita GC' / 'membro GC' (já existia, CAD_VIS_1)
--        - app.church_people.registration_growth_group_id (NOVA) = GC onde foi cadastrado (não muda depois)
--      A fila do supervisor (private.v39_gc_route_candidates) ignora quem foi cadastrado num GC,
--      enquanto não tiver saído desse GC (se saiu, volta a ser encaminhado como hoje).
--   2) Jornada no cadastro de membro (igreja ou GC):
--        - app.church_people.gc_only (NOVA, padrão false) = vai só no GC, ainda não começou a jornada na igreja
--        - app.church_people.journey_notes (NOVA, até 500) = informações sobre a jornada na igreja
--      v39_save_person grava 'soGC' e 'jornadaObs'; quem cadastrou, secretaria/pastor/master e a liderança
--      do GC da pessoa podem alterar depois; v39_person_legacy devolve soGC, jornadaObs, gcOrigemId, gcOrigemNome.
--   3) Quando quem vai só no GC é registrado no culto (v39_registrar_visita_igreja), a visita fica no cadastro
--      (como já ficava), gc_only passa a false e o aviso ao líder do GC vira "Primeira visita à igreja".
--      O aviso ao líder (notifications, sino do app) já existia para todo participante de GC.
-- DEPENDÊNCIA DATA: 3 colunas novas em app.church_people (nada é apagado; o REVERTER mantém colunas e dados).
-- Rodar ANTES o GC_VIS_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- =====================================================================
create or replace function pg_temp.gv1_troca(p_fn regprocedure, p_anc text[], p_new text[]) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position('GC_VIS_1' in d) > 0 then return p_fn::text || ': já tinha GC_VIS_1'; end if;
  for i in 1 .. array_length(p_anc, 1) loop
    n := (length(d) - length(replace(d, p_anc[i], ''))) / length(p_anc[i]);
    if n <> 1 then raise exception 'GC_VIS_1: âncora % de % encontrada % vez(es)', i, p_fn, n; end if;
    d := replace(d, p_anc[i], p_new[i]);
  end loop;
  execute d;
  return p_fn::text || ': ok';
end $tr$;

create or replace function pg_temp.gv1_aplicar() returns text language plpgsql as $gv1$
declare v_out text := '';
begin
  -- 1) colunas
  alter table app.church_people
    add column if not exists registration_growth_group_id uuid references app.growth_groups(id),
    add column if not exists gc_only boolean not null default false,
    add column if not exists journey_notes text;
  if not exists (select 1 from pg_constraint where conname = 'church_people_gc_vis_1_chk' and conrelid = 'app.church_people'::regclass) then
    alter table app.church_people add constraint church_people_gc_vis_1_chk
      check (journey_notes is null or char_length(journey_notes) <= 500);
  end if;
  create index if not exists church_people_reg_gc_idx on app.church_people (registration_growth_group_id) where registration_growth_group_id is not null;
  comment on column app.church_people.registration_growth_group_id is 'GC_VIS_1: GC onde o cadastro foi feito (visita GC / membro GC). Não muda depois.';
  comment on column app.church_people.gc_only is 'GC_VIS_1: vai só no GC e ainda não começou a jornada na igreja. Vira false na 1a visita registrada no culto.';
  comment on column app.church_people.journey_notes is 'GC_VIS_1: informações sobre a jornada na igreja (texto livre, até 500).';

  -- 2) origem do cadastro: guarda o GC quando o cadastro foi feito no GC
  execute $f$
  create or replace function private.v39_cad_vis_origem(p_church_id uuid, p_person_id uuid, p jsonb)
   returns void language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_ev date; v_prim date; v_orig text := left(nullif(btrim(coalesce(p->>'origem', '')), ''), 40); v_gc uuid;
  begin
    select x.d into v_ev from (
      select (e.starts_at at time zone 'America/Sao_Paulo')::date as d from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.id::text = btrim(coalesce(p->>'eventoId', ''))
      union all
      select w.service_date from app.worship_services w
       where w.church_id = p_church_id and w.id::text = btrim(coalesce(p->>'eventoId', ''))) x
     limit 1;
    begin v_prim := nullif(btrim(coalesce(p->>'prim', '')), '')::date; exception when others then v_prim := null; end;
    if v_prim is not null and (v_prim > current_date or v_prim < current_date - 365) then v_prim := null; end if;
    /* GC_VIS_1: cadastro feito no GC guarda o GC (só GC desta igreja) */
    if lower(coalesce(v_orig, '')) in ('visita gc', 'membro gc') then
      select g.id into v_gc from app.growth_groups g
       where g.church_id = p_church_id and g.id::text = btrim(coalesce(p->>'gcId', ''));
    end if;
    update app.church_people
       set registration_origin = coalesce(registration_origin, v_orig),
           registration_growth_group_id = coalesce(registration_growth_group_id, v_gc),
           started_at = coalesce(v_ev, v_prim, started_at)
     where church_id = p_church_id and person_id = p_person_id and ended_at is null;
  end $q$;
  $f$;
  v_out := v_out || 'cad_vis_origem ok; ';

  -- 3) fila do supervisor: quem foi cadastrado num GC (e não saiu dele) não é encaminhado
  execute $f$
  create or replace function private.v39_gc_route_candidates(p_church_id uuid)
   returns table(person_id uuid) language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    select cp.person_id from app.church_people cp join app.people p on p.id = cp.person_id
     where cp.church_id = p_church_id and cp.status in ('active', 'visiting')
       and coalesce(cp.source, '') not in ('kids', 'instituto')
       and p.merged_into_person_id is null and p.anonymized_at is null and p.deactivated_at is null
       and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id)
       and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                        where m.person_id = cp.person_id and m.status = 'active' and g.church_id = p_church_id)
       /* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */
       and not (cp.registration_growth_group_id is not null
                and not exists (select 1 from app.growth_group_memberships m2
                                 where m2.person_id = cp.person_id and m2.growth_group_id = cp.registration_growth_group_id
                                   and m2.role_type = 'participant' and m2.ended_at is not null))
  $q$;
  $f$;
  v_out := v_out || 'route_candidates ok; ';

  -- 4) dados novos para a ficha
  execute $f$
  create or replace function private.v39_gc_vis_json(p_church_id uuid, p_person_id uuid)
   returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    select coalesce((
      select jsonb_build_object(
               'soGC', c.gc_only,
               'jornadaObs', case when pp.anonymized_at is not null then '' else coalesce(c.journey_notes, '') end,
               'gcOrigemId', coalesce(c.registration_growth_group_id::text, ''),
               'gcOrigemNome', coalesce(g.name, ''))
        from app.church_people c
        join app.people pp on pp.id = c.person_id
        left join app.growth_groups g on g.id = c.registration_growth_group_id
       where c.church_id = p_church_id and c.person_id = p_person_id
       order by (c.ended_at is null) desc, c.started_at desc nulls last limit 1), '{}'::jsonb)
  $q$;
  $f$;
  v_out := v_out || 'gc_vis_json ok; ';

  -- 5) v39_save_person: grava soGC e jornadaObs
  v_out := v_out || pg_temp.gv1_troca('app.v39_save_person(uuid,jsonb)'::regprocedure,
    array[$a1$/* CAD_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$a1$],
    array[$b1$/* CAD_VIS_1 */ gc_only = case when p_person ? 'soGC' and (v_novo or v_pode or exists (select 1 from app.growth_group_memberships gv_m where gv_m.person_id = v_id and gv_m.role_type = 'participant' and gv_m.status = 'active' and gv_m.ended_at is null and private.v39_gc_pode(gv_m.growth_group_id, 'gcs.manage_memberships'))) then lower(coalesce(p_person->>'soGC', '')) in ('true', 'sim', '1') else gc_only end, journey_notes = case when p_person ? 'jornadaObs' and (v_novo or v_pode or exists (select 1 from app.growth_group_memberships gv_m where gv_m.person_id = v_id and gv_m.role_type = 'participant' and gv_m.status = 'active' and gv_m.ended_at is null and private.v39_gc_pode(gv_m.growth_group_id, 'gcs.manage_memberships'))) then left(nullif(btrim(p_person->>'jornadaObs'), ''), 500) else journey_notes end, /* GC_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$b1$]) || '; ';

  -- 6) v39_person_legacy: devolve soGC, jornadaObs, gcOrigemId, gcOrigemNome
  v_out := v_out || pg_temp.gv1_troca('app.v39_person_legacy(uuid,uuid)'::regprocedure,
    array[$a2$/* CAD_VIS_1 fim */$a2$],
    array[$b2$/* CAD_VIS_1 fim */ v := v || private.v39_gc_vis_json(p_church_id, p_person_id); /* GC_VIS_1 */$b2$]) || '; ';

  -- 7) v39_registrar_visita_igreja: 1a visita de quem vai só no GC
  v_out := v_out || pg_temp.gv1_troca('app.v39_registrar_visita_igreja(uuid,uuid,uuid)'::regprocedure,
    array[$a3$v_vis jsonb; l record;$a3$,
          $a4$if not v_ja and v_gc is not null then$a4$,
          $a5$'Visitou a igreja',$a5$,
          $a6$' esteve no culto em '$a6$,
          $a7$'eventoId', v_ev, 'data', v_dia);$a7$],
    array[$b3$v_vis jsonb; l record; v_so boolean := false; /* GC_VIS_1 */$b3$,
          $b4$if not v_ja then /* GC_VIS_1: quem ia só no GC veio ao culto */
      select coalesce(bool_or(c.gc_only), false) into v_so from app.church_people c
       where c.church_id = p_church_id and c.person_id = p_person_id and c.ended_at is null;
      if v_so then
        update app.church_people set gc_only = false, updated_at = now(), updated_by = v_me
         where church_id = p_church_id and person_id = p_person_id and ended_at is null and gc_only;
      end if;
    end if;
    if not v_ja and v_gc is not null then$b4$,
          $b5$case when v_so then 'Primeira visita à igreja' else 'Visitou a igreja' end,$b5$,
          $b6$case when v_so then ' (ia só no GC) veio ao culto pela 1ª vez em ' else ' esteve no culto em ' end$b6$,
          $b7$'eventoId', v_ev, 'data', v_dia, 'soGC', v_so); /* GC_VIS_1 */$b7$]) || '; ';

  return v_out;
end $gv1$;

select pg_temp.gv1_aplicar() as resultado;
