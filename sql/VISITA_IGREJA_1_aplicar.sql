-- =====================================================================
-- VISITA_IGREJA_1 · 2ª, 3ª... visita ao culto de quem já está cadastrado · APLICAR
-- Depende do VISITA_JANELA_1 (usa private.v39_visita_janela_aberta e private.v39_visita_livre). Sem ele, aborta.
-- Problema: no cadastro de visitante, quando a pessoa já existe, o app mostra "É esta pessoa — registrar Nª visita
--   ao culto", mas a ação 'visitaIgreja' não existia na v39 (erro "Acao v39 nao mapeada"). A v39 também não contava
--   as visitas ao culto (visitasIgreja ficava 0: "voltaram" sempre zerado, botão sempre "1ª visita").
-- O que muda:
--   * app.v39_registrar_visita_igreja (nova): registra a visita de pessoa já cadastrada, com as mesmas travas do
--     cadastro novo: acesso ativo, função "visitantes" (worship.attendance.manage) ou fora da trava, culto liberado e
--     dentro da janela (master/pastor/supervisor fora da trava). Uma visita por dia (jaHoje). Volta inativa para
--     "visitando". Pessoa no GC: avisa o(s) líder(es) do GC (notificação visita_igreja). Pessoa anonimizada (LGPD): recusa.
--   * a visita fica como presença do visitante no culto: app.church_event_participants (a mesma tabela do check-in do
--     Kids), participation_role 'visitante', attendance_status 'present'. Uma linha por culto (chave event_id+person_id).
--     Sem culto/evento liberado não há onde registrar (EVENT_NOT_FOUND), nem para quem fica fora da trava;
--   * cadastro NOVO de visitante do culto (v39_save_person, origem "visita igreja") grava a presença no culto informado;
--   * private.v39_visitas_igreja_json (nova) monta visitasIgreja, visitaIgrejaEm e visitasIgrejaDatas (datas distintas
--     dos cultos com presença de visitante + a data de entrada na igreja de quem está "visitando", sem repetir dia);
--     app.v39_person_legacy passa a devolver esses campos (lista de pessoas e retorno do cadastro);
--   * app.v39_record_church_visit (antiga, sem uso no app, sem trava e quebrada: on conflict sem chave e histórico
--     que não aceita pessoa) deixa de poder ser chamada pelo navegador.
-- Erros: VISITOR_REGISTRATION_CLOSED, EVENT_NOT_FOUND, PERSON_NOT_FOUND, PERSON_ANONYMIZED, PERMISSION_DENIED, ACCESS_DENIED.
-- Rodar ANTES: VISITA_IGREJA_1_teste_rollback.sql. Desfazer: VISITA_IGREJA_1_reverter.sql.
-- =====================================================================
begin;

create or replace function pg_temp.vig1_aplicar() returns text language plpgsql as $vig1$
declare
  d text; n int; k int; v_out text := '';
  -- app.v39_save_person: presença do visitante novo no culto
  p_anc text[] := array['v_novo := true;'];
  p_new text[] := array[$p$v_novo := true;
    /* VISITA_IGREJA_1 inicio: a 1ª visita fica como presença do visitante no culto (conta as visitas) */
    if lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja' then
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      select e.id, v_id, 'visitante', 'confirmed', 'present', now(), 'cadastro_visitante', v_actor, v_actor
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.id::text = btrim(coalesce(p_person->>'eventoId', ''))
      on conflict (event_id, person_id) do nothing;
    end if;
    /* VISITA_IGREJA_1 fim */$p$];
  -- app.v39_person_legacy: campos das visitas
  l_anc text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id);'];
  l_new text[] := array['v := app.v39_person_legacy_base(p_church_id, p_person_id); if v is not null then v := v || private.v39_visitas_igreja_json(p_church_id, p_person_id); end if;   /* VISITA_IGREJA_1 */'];
begin
  if to_regprocedure('private.v39_visita_janela_aberta(uuid,text)') is null or to_regprocedure('private.v39_visita_livre(uuid)') is null then
    raise exception 'VISITA_IGREJA_1 ABORTADO: aplique antes o VISITA_JANELA_1. Nada foi alterado.';
  end if;

  -- 1) contagem das visitas ao culto
  execute $f$
  create or replace function private.v39_visitas_igreja_json(p_church_id uuid, p_person_id uuid)
  returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    with v as (
      select distinct on ((e.starts_at at time zone 'America/Sao_Paulo')::date)
             (e.starts_at at time zone 'America/Sao_Paulo')::date as d, e.id::text as ev
        from app.church_event_participants p
        join app.church_events e on e.id = p.event_id and e.church_id = p_church_id and e.ministry_id is null
       where p.person_id = p_person_id and p.participation_role = 'visitante' and p.attendance_status = 'present'
         and p.registration_status <> 'cancelled'
       order by (e.starts_at at time zone 'America/Sao_Paulo')::date, e.starts_at
    ), cp as (
      select c.status, c.started_at from app.church_people c
       where c.church_id = p_church_id and c.person_id = p_person_id
       order by (c.ended_at is null) desc, c.started_at desc nulls last limit 1
    ), datas as (
      select v.d, v.ev from v
      union all
      select cp.started_at, null from cp
       where cp.status = 'visiting' and cp.started_at is not null
         and not exists (select 1 from v where v.d = cp.started_at)
    )
    select jsonb_build_object(
             'visitasIgreja', count(*),
             'visitaIgrejaEm', coalesce(min(datas.d)::text, ''),
             'visitasIgrejaDatas', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('d', datas.d, 'ev', datas.ev)) order by datas.d), '[]'::jsonb))
      from datas;
  $q$ $f$;
  revoke all on function private.v39_visitas_igreja_json(uuid, uuid) from public, anon, authenticated;
  comment on function private.v39_visitas_igreja_json(uuid, uuid) is
    'VISITA_IGREJA_1: visitas ao culto da pessoa (dias com presença de visitante no culto; quem está visitando conta a entrada na igreja).';

  -- 2) registrar a visita de quem já está cadastrado
  execute $f$
  create or replace function app.v39_registrar_visita_igreja(p_church_id uuid, p_person_id uuid, p_event_id uuid default null)
  returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare
    v_me uuid := app.current_user_account_id();
    v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
    v_dia date; v_ev uuid; v_gc uuid; v_gcnome text; v_nome text; v_ja boolean; v_n int := 0; v_vis jsonb; l record;
  begin
    if v_me is null or app.current_church_user_access_id(p_church_id) is null then
      perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
    end if;
    if not (private.v39_pode(p_church_id, 'worship.attendance.manage') or private.v39_visita_livre(p_church_id)) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para registrar visita ao culto');
    end if;
    if not exists (select 1 from app.church_people where church_id = p_church_id and person_id = p_person_id) then
      perform app.raise_domain_error('PERSON_NOT_FOUND', 'Pessoa nao encontrada nesta igreja');
    end if;
    select coalesce(nullif(btrim(p.preferred_name), ''), p.full_name) into v_nome
      from app.people p where p.id = p_person_id and p.anonymized_at is null and p.status <> 'merged';
    if not found then perform app.raise_domain_error('PERSON_ANONYMIZED', 'Pessoa anonimizada (LGPD): nao recebe registro'); end if;
    if not private.v39_visita_livre(p_church_id) and not private.v39_visita_janela_aberta(p_church_id, p_event_id::text) then
      perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
        'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
    end if;

    select e.id, (e.starts_at at time zone 'America/Sao_Paulo')::date into v_ev, v_dia
      from app.church_events e
     where e.church_id = p_church_id and e.ministry_id is null and e.status in ('open', 'completed')
       and (e.id = p_event_id or (p_event_id is null and (e.starts_at at time zone 'America/Sao_Paulo')::date = v_hoje))
     order by abs(extract(epoch from (e.starts_at - now()))) limit 1;
    if v_ev is null then
      perform app.raise_domain_error('EVENT_NOT_FOUND', 'Sem culto ou evento liberado para registrar a visita');
    end if;

    v_ja := exists (select 1 from app.church_event_participants p
                      join app.church_events e on e.id = p.event_id and e.church_id = p_church_id and e.ministry_id is null
                     where p.person_id = p_person_id and p.participation_role = 'visitante' and p.attendance_status = 'present'
                       and p.registration_status <> 'cancelled'
                       and (e.id = v_ev or (e.starts_at at time zone 'America/Sao_Paulo')::date = v_dia));
    if not v_ja then
      update app.church_people
         set status = case when status = 'inactive' then 'visiting' else status end,
             started_at = coalesce(started_at, v_dia), updated_at = now(), updated_by = v_me
       where church_id = p_church_id and person_id = p_person_id and ended_at is null;
      if not found then
        insert into app.church_people (church_id, person_id, status, source, started_at, created_by, updated_by)
        values (p_church_id, p_person_id, 'visiting', 'visita_igreja', v_dia, v_me, v_me);
      end if;
      insert into app.church_event_participants (event_id, person_id, participation_role, registration_status, attendance_status,
                                                 checked_in_at, notes, created_by_user_account_id, updated_by_user_account_id)
      values (v_ev, p_person_id, 'visitante', 'confirmed', 'present', now(), 'visita_igreja', v_me, v_me)
      on conflict (event_id, person_id) do update
        set attendance_status = 'present', checked_in_at = coalesce(app.church_event_participants.checked_in_at, now()),
            updated_by_user_account_id = v_me
        where app.church_event_participants.participation_role = 'visitante';
    end if;

    select gm.growth_group_id, g.name into v_gc, v_gcnome
      from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id
     where gm.person_id = p_person_id and gm.role_type = 'participant' and gm.status = 'active' and gm.ended_at is null
       and g.church_id = p_church_id
     order by gm.started_at desc nulls last limit 1;
    if not v_ja and v_gc is not null then
      for l in select distinct gm.person_id from app.growth_group_memberships gm
                where gm.growth_group_id = v_gc and gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null loop
        v_n := v_n + private.v39_notify(p_church_id, l.person_id, 'visita_igreja', 'Visitou a igreja',
                 v_nome || ' esteve no culto em ' || to_char(v_dia, 'DD/MM/YYYY') || '.', 'person', p_person_id,
                 jsonb_build_object('event_id', v_ev, 'visit_date', v_dia, 'gc_id', v_gc));
      end loop;
    end if;

    v_vis := private.v39_visitas_igreja_json(p_church_id, p_person_id);
    return v_vis || jsonb_build_object('ok', true, 'jaHoje', v_ja, 'visitas', (v_vis->>'visitasIgreja')::int,
             'semGC', v_gc is null, 'gc', coalesce(v_gcnome, ''), 'primeira', v_n > 0, 'avisados', v_n,
             'eventoId', v_ev, 'data', v_dia);
  end $q$ $f$;
  revoke all on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) from public, anon;
  grant execute on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) to authenticated;
  comment on function app.v39_registrar_visita_igreja(uuid, uuid, uuid) is
    'VISITA_IGREJA_1: registra a visita ao culto de pessoa já cadastrada (presença de visitante no culto; mesma janela/permissão do cadastro de visitante; avisa o líder do GC).';

  -- 3) a antiga v39_record_church_visit (sem trava, quebrada e sem uso no app) sai do navegador
  revoke execute on function app.v39_record_church_visit(uuid, uuid, date, text) from public, anon, authenticated;

  -- 4) presença no culto ao cadastrar visitante novo
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) > 0 then
    v_out := v_out || 'v39_save_person ja gravava a 1a visita; ';
  else
    for k in 1 .. array_length(p_anc, 1) loop
      n := (length(d) - length(replace(d, p_anc[k], ''))) / length(p_anc[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 ABORTADO: ponto % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_anc[k], p_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_person grava a 1a visita; ';
  end if;

  -- 5) visitas na lista de pessoas
  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  if position('VISITA_IGREJA_1' in d) > 0 then
    v_out := v_out || 'v39_person_legacy ja trazia as visitas';
  else
    for k in 1 .. array_length(l_anc, 1) loop
      n := (length(d) - length(replace(d, l_anc[k], ''))) / length(l_anc[k]);
      if n <> 1 then raise exception 'VISITA_IGREJA_1 ABORTADO: ponto % do v39_person_legacy encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, l_anc[k], l_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_person_legacy traz as visitas';
  end if;
  return v_out;
end $vig1$;

select pg_temp.vig1_aplicar() as resultado;
drop function pg_temp.vig1_aplicar();

commit;

notify pgrst, 'reload schema';
