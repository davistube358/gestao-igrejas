-- =====================================================================
-- CAD_VIS_1 · APLICAR
-- Cadastro de visitantes e membros sem GC (análise de 09/12/2026, itens 1 e 2):
--   1) Cadastro feito SEM SINAL no culto e enviado depois: o banco só tolerava até 6 h após a janela; depois disso
--      recusava (VISITOR_REGISTRATION_CLOSED) e o app apagava o cadastro. Agora aceita até 72 h após a janela
--      quando o cadastro traz o culto/evento (eventoId) e a hora em que foi feito no aparelho (cadastradoEm)
--      cai DENTRO da janela daquele culto/evento. Sem essas duas informações vale a regra de antes.
--   2) "Convidado por", data da 1ª visita/participação e origem do cadastro não iam ao banco (ficavam só no
--      aparelho de quem cadastrou). Agora:
--        - app.church_people.invited_by_text  (texto livre de "Convidado por", até 200 caracteres)
--        - app.church_people.registration_origin ('visita igreja', 'membro igreja', ...; até 40 caracteres)
--        - started_at do vínculo = data do culto/evento do cadastro (ou a data informada, até 365 dias para trás),
--          em vez da data em que o aparelho conseguiu enviar
--        - app.v39_person_legacy devolve conv, prim e origem
-- DEPENDÊNCIA DATA: 2 colunas novas em app.church_people (nada é apagado; o REVERTER mantém as colunas e os dados).
-- Rodar ANTES o CAD_VIS_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- =====================================================================
create or replace function pg_temp.cv1_aplicar() returns text language plpgsql as $cv1$
declare
  d text; n int; v_out text := '';
  p_anc text[] := array[
    $a1$and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then$a1$,
    'v_novo := true;',
    $a3$source = coalesce(nullif(p_person->>'canal',''), source),$a3$];
  p_new text[] := array[
    $b1$and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) and not private.v39_visita_janela_offline(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), ''), p_person->>'cadastradoEm') /* CAD_VIS_1 */ then$b1$,
    'v_novo := true; perform private.v39_cad_vis_origem(p_church_id, v_id, p_person); /* CAD_VIS_1 */',
    $b3$invited_by_text = case when p_person ? 'conv' and (v_novo or v_pode or invited_by_text is null) then left(nullif(btrim(p_person->>'conv'), ''), 200) else invited_by_text end, /* CAD_VIS_1 */ source = coalesce(nullif(p_person->>'canal',''), source),$b3$];
  l_anc text[] := array[
    $l1$declare v jsonb; v_acc boolean := false;$l1$,
    $l2$if v is null then return v; end if;$l2$];
  l_new text[] := array[
    $m1$declare v jsonb; v_acc boolean := false; v_cp record; /* CAD_VIS_1 */$m1$,
    $m2$if v is null then return v; end if; /* CAD_VIS_1 inicio: "Convidado por", 1a visita/participacao e origem do cadastro */ select c.invited_by_text, c.registration_origin, c.started_at into v_cp from app.church_people c where c.church_id = p_church_id and c.person_id = p_person_id order by (c.ended_at is null) desc, c.started_at desc nulls last limit 1; v := v || jsonb_build_object('conv', case when coalesce(v->>'anonimizadoEm', '') <> '' then '' else coalesce(v_cp.invited_by_text, '') end, 'prim', coalesce(nullif(v->>'visitaIgrejaEm', ''), v_cp.started_at::text, '')) || case when v_cp.registration_origin is not null then jsonb_build_object('origem', v_cp.registration_origin) else '{}'::jsonb end; /* CAD_VIS_1 fim */$m2$];
begin
  -- 1) colunas
  alter table app.church_people
    add column if not exists invited_by_text text,
    add column if not exists registration_origin text;
  if not exists (select 1 from pg_constraint where conname = 'church_people_cad_vis_1_chk' and conrelid = 'app.church_people'::regclass) then
    alter table app.church_people add constraint church_people_cad_vis_1_chk
      check ((invited_by_text is null or char_length(invited_by_text) <= 200)
         and (registration_origin is null or char_length(registration_origin) <= 40));
  end if;
  comment on column app.church_people.invited_by_text is 'CAD_VIS_1: "Convidado por" digitado no cadastro (texto livre).';
  comment on column app.church_people.registration_origin is 'CAD_VIS_1: origem do cadastro no app (visita igreja, membro igreja, ...).';

  -- 2) envio sem sinal: hora do aparelho dentro da janela do culto/evento informado, até 72 h após a janela
  execute $f$
  create or replace function private.v39_visita_janela_offline(p_church_id uuid, p_evento_id text, p_cadastrado_em text)
  returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_ts timestamptz;
  begin
    if p_evento_id is null or nullif(btrim(coalesce(p_cadastrado_em, '')), '') is null then return false; end if;
    begin v_ts := p_cadastrado_em::timestamptz; exception when others then return false; end;
    if v_ts > now() + interval '10 minutes' then return false; end if;      -- hora no futuro: relógio errado ou forjado
    return exists (
      with ev as (
        select e.id::text as id,
               e.starts_at - make_interval(mins => coalesce(e.visitor_reg_before_min, 60)) as abre,
               coalesce(e.ends_at, e.starts_at + interval '120 minutes') + make_interval(mins => coalesce(e.visitor_reg_after_min, 120)) as fecha
          from app.church_events e
         where e.church_id = p_church_id and e.ministry_id is null and e.status in ('open', 'completed') and e.id::text = p_evento_id
        union all
        select w.id::text,
               coalesce(w.attendance_opens_at,
                        ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') - interval '60 minutes'),
               coalesce(w.attendance_closes_at,
                        case when w.ends_at is not null
                             then ((w.service_date + w.ends_at) at time zone 'America/Sao_Paulo')
                             else ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') + interval '120 minutes' end
                        + interval '120 minutes')
          from app.worship_services w
         where w.church_id = p_church_id and w.status in ('open', 'completed') and w.id::text = p_evento_id
      )
      select 1 from ev where v_ts between ev.abre and ev.fecha and now() <= ev.fecha + interval '72 hours');
  end $q$ $f$;
  revoke all on function private.v39_visita_janela_offline(uuid, text, text) from public, anon, authenticated;

  -- 3) origem e data de início do vínculo no cadastro novo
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
  end $q$ $f$;
  revoke all on function private.v39_cad_vis_origem(uuid, uuid, jsonb) from public, anon, authenticated;

  -- 4) app.v39_save_person: três trechos, cada âncora precisa existir uma única vez
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('CAD_VIS_1' in d) > 0 then raise exception 'CAD_VIS_1 ja aplicado em app.v39_save_person'; end if;
  for i in 1 .. array_length(p_anc, 1) loop
    n := (length(d) - length(replace(d, p_anc[i], ''))) / length(p_anc[i]);
    if n <> 1 then raise exception 'CAD_VIS_1: ancora % de app.v39_save_person encontrada % vez(es)', i, n; end if;
    d := replace(d, p_anc[i], p_new[i]);
  end loop;
  execute d;
  v_out := v_out || 'save_person ok; ';

  -- 5) app.v39_person_legacy devolve conv, prim e origem (mesmo método: âncoras únicas)
  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  if position('CAD_VIS_1' in d) > 0 then raise exception 'CAD_VIS_1 ja aplicado em app.v39_person_legacy'; end if;
  for i in 1 .. array_length(l_anc, 1) loop
    n := (length(d) - length(replace(d, l_anc[i], ''))) / length(l_anc[i]);
    if n <> 1 then raise exception 'CAD_VIS_1: ancora % de app.v39_person_legacy encontrada % vez(es)', i, n; end if;
    d := replace(d, l_anc[i], l_new[i]);
  end loop;
  execute d;
  v_out := v_out || 'person_legacy ok; ';

  -- 6) cadastros antigos de visitante do culto: origem pela presença gravada no cadastro (VISITA_IGREJA_1)
  update app.church_people cp set registration_origin = 'visita igreja'
   where cp.registration_origin is null and cp.ended_at is null
     and exists (select 1 from app.church_event_participants p join app.church_events e on e.id = p.event_id and e.church_id = cp.church_id
                  where p.person_id = cp.person_id and p.participation_role = 'visitante' and p.notes = 'cadastro_visitante');
  get diagnostics n = row_count;
  v_out := v_out || 'origem preenchida em ' || n || ' cadastro(s) antigo(s); ';
  return v_out;
end $cv1$;

select pg_temp.cv1_aplicar() as resultado;
