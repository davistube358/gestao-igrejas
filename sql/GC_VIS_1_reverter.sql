-- =====================================================================
-- GC_VIS_1 · REVERTER
-- Volta v39_save_person, v39_person_legacy, v39_registrar_visita_igreja, v39_cad_vis_origem e v39_gc_route_candidates
-- ao que eram antes do GC_VIS_1 e remove private.v39_gc_vis_json. As colunas novas e os dados FICAM (nada é apagado).
-- =====================================================================
create or replace function pg_temp.gv1_volta(p_fn regprocedure, p_anc text[], p_new text[]) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position('GC_VIS_1' in d) = 0 then return p_fn::text || ': já estava sem GC_VIS_1'; end if;
  for i in 1 .. array_length(p_anc, 1) loop
    n := (length(d) - length(replace(d, p_anc[i], ''))) / length(p_anc[i]);
    if n <> 1 then raise exception 'GC_VIS_1 reverter: trecho % de % encontrado % vez(es)', i, p_fn, n; end if;
    d := replace(d, p_anc[i], p_new[i]);
  end loop;
  execute d;
  return p_fn::text || ': revertido';
end $tr$;

create or replace function pg_temp.gv1_reverter() returns text language plpgsql as $gv1$
declare v_out text := '';
begin
  v_out := v_out || pg_temp.gv1_volta('app.v39_save_person(uuid,jsonb)'::regprocedure,
    array[$n1$/* CAD_VIS_1 */ gc_only = case when p_person ? 'soGC' and (v_novo or v_pode or exists (select 1 from app.growth_group_memberships gv_m where gv_m.person_id = v_id and gv_m.role_type = 'participant' and gv_m.status = 'active' and gv_m.ended_at is null and private.v39_gc_pode(gv_m.growth_group_id, 'gcs.manage_memberships'))) then lower(coalesce(p_person->>'soGC', '')) in ('true', 'sim', '1') else gc_only end, journey_notes = case when p_person ? 'jornadaObs' and (v_novo or v_pode or exists (select 1 from app.growth_group_memberships gv_m where gv_m.person_id = v_id and gv_m.role_type = 'participant' and gv_m.status = 'active' and gv_m.ended_at is null and private.v39_gc_pode(gv_m.growth_group_id, 'gcs.manage_memberships'))) then left(nullif(btrim(p_person->>'jornadaObs'), ''), 500) else journey_notes end, /* GC_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$n1$],
    array[$o1$/* CAD_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$o1$]) || '; ';
  v_out := v_out || pg_temp.gv1_volta('app.v39_person_legacy(uuid,uuid)'::regprocedure,
    array[$n2$/* CAD_VIS_1 fim */ v := v || private.v39_gc_vis_json(p_church_id, p_person_id); /* GC_VIS_1 */$n2$],
    array[$o2$/* CAD_VIS_1 fim */$o2$]) || '; ';
  v_out := v_out || pg_temp.gv1_volta('app.v39_registrar_visita_igreja(uuid,uuid,uuid)'::regprocedure,
    array[$n3$v_vis jsonb; l record; v_so boolean := false; /* GC_VIS_1 */$n3$,
          $n4$if not v_ja then /* GC_VIS_1: quem ia só no GC veio ao culto */
      select coalesce(bool_or(c.gc_only), false) into v_so from app.church_people c
       where c.church_id = p_church_id and c.person_id = p_person_id and c.ended_at is null;
      if v_so then
        update app.church_people set gc_only = false, updated_at = now(), updated_by = v_me
         where church_id = p_church_id and person_id = p_person_id and ended_at is null and gc_only;
      end if;
    end if;
    if not v_ja and v_gc is not null then$n4$,
          $n5$case when v_so then 'Primeira visita à igreja' else 'Visitou a igreja' end,$n5$,
          $n6$case when v_so then ' (ia só no GC) veio ao culto pela 1ª vez em ' else ' esteve no culto em ' end$n6$,
          $n7$'eventoId', v_ev, 'data', v_dia, 'soGC', v_so); /* GC_VIS_1 */$n7$],
    array[$o3$v_vis jsonb; l record;$o3$,
          $o4$if not v_ja and v_gc is not null then$o4$,
          $o5$'Visitou a igreja',$o5$,
          $o6$' esteve no culto em '$o6$,
          $o7$'eventoId', v_ev, 'data', v_dia);$o7$]) || '; ';

  execute $f$
  create or replace function private.v39_cad_vis_origem(p_church_id uuid, p_person_id uuid, p jsonb)
   returns void language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_ev date; v_prim date;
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
    update app.church_people
       set registration_origin = coalesce(registration_origin, left(nullif(btrim(coalesce(p->>'origem', '')), ''), 40)),
           started_at = coalesce(v_ev, v_prim, started_at)
     where church_id = p_church_id and person_id = p_person_id and ended_at is null;
  end $q$;
  $f$;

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
  $q$;
  $f$;

  drop function if exists private.v39_gc_vis_json(uuid, uuid);
  return v_out || 'cad_vis_origem, route_candidates revertidos; gc_vis_json removida (colunas mantidas)';
end $gv1$;

select pg_temp.gv1_reverter() as resultado;
