-- =====================================================================
-- CAD_VIS_1 · TESTE COM ROLLBACK
-- GERADO por sql/gerar_cad_vis1.py a partir do _aplicar e do _reverter (corpos idênticos). Não editar à mão.
-- Usa a Igreja Demonstração 2Gather (discípulo e master reais da demo). NAO GRAVA NADA: o raise final desfaz tudo.
-- Casos:
--   T1  culto de ontem, enviado agora pelo discípulo: sem cadastradoEm, hora fora da janela, hora inválida ou no futuro → recusado;
--       hora dentro da janela → gravado, com conv, origem, prim = data do culto e 1 visita (não 2)
--   T2  culto de 5 dias atrás (passou das 72 h): recusado
--   T3  Membro sem GC: origem 'membro igreja', prim = data informada; data de mais de 365 dias vira hoje
--   T4  "Convidado por": master troca e limpa; discípulo sem poder editar não sobrescreve
--   T5  visitante dentro da janela (regra de antes) continua gravando
--   T6  REVERTER: corpos voltam ao md5 de antes e as funções novas somem
-- =====================================================================
do $t$
declare
  v_ch     uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_disc   uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';   -- auth do discípulo da demo
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do master
  v_md5_p text; v_md5_l text; v_ev uuid; v_ev2 uuid; v_id uuid; r jsonb; v_res text := ''; v_err text; v_txt text;
begin
  select md5(prosrc) into v_md5_p from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  select md5(prosrc) into v_md5_l from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure;

  -- ajudantes do teste
  execute $h$ create or replace function pg_temp.cv1_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', case when p_auth is null then '' else json_build_object('sub', p_auth, 'role', 'authenticated')::text end, true);
    perform set_config('request.jwt.claim.sub', coalesce(p_auth::text, ''), true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.cv1_pessoa(p_ch uuid, p jsonb) returns text language plpgsql as $x$ begin
    set local role authenticated; perform app.v39_save_person(p_ch, p); reset role; return null;
  exception when others then reset role; return sqlerrm; end $x$ $h$;
  execute $h$ create or replace function pg_temp.cv1_salvar(p_ch uuid, p jsonb) returns jsonb language plpgsql as $x$ declare r jsonb; begin
    set local role authenticated; r := app.v39_save_person(p_ch, p); reset role; return r; end $x$ $h$;

  -- APLICAR e REVERTER (corpos idênticos aos arquivos)
  execute $defA$create or replace function pg_temp.cv1_aplicar() returns text language plpgsql as $cv1$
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
end $cv1$;$defA$;
  execute $defR$create or replace function pg_temp.cv1_reverter() returns text language plpgsql as $cv1r$
declare
  d text; n int;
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
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  for i in 1 .. array_length(p_new, 1) loop
    n := (length(d) - length(replace(d, p_new[i], ''))) / length(p_new[i]);
    if n <> 1 then raise exception 'CAD_VIS_1 reverter: trecho % de app.v39_save_person encontrado % vez(es)', i, n; end if;
    d := replace(d, p_new[i], p_anc[i]);
  end loop;
  execute d;

  d := pg_get_functiondef('app.v39_person_legacy(uuid,uuid)'::regprocedure);
  for i in 1 .. array_length(l_new, 1) loop
    n := (length(d) - length(replace(d, l_new[i], ''))) / length(l_new[i]);
    if n <> 1 then raise exception 'CAD_VIS_1 reverter: trecho % de app.v39_person_legacy encontrado % vez(es)', i, n; end if;
    d := replace(d, l_new[i], l_anc[i]);
  end loop;
  execute d;

  drop function if exists private.v39_visita_janela_offline(uuid, text, text);
  drop function if exists private.v39_cad_vis_origem(uuid, uuid, jsonb);
  return 'CAD_VIS_1 revertido (colunas mantidas)';
end $cv1r$;$defR$;
  v_res := v_res || 'aplicar: ' || pg_temp.cv1_aplicar();

  -- preparo: nenhum culto/evento com a janela aberta agora na demo (só dentro deste teste)
  update app.church_events set status = 'planned'
   where church_id = v_ch and ministry_id is null and status in ('open', 'completed')
     and now() between starts_at - interval '24 hours' and coalesce(ends_at, starts_at) + interval '24 hours';
  if private.v39_visita_janela_aberta(v_ch) then raise exception 'FALHOU PREPARO: ainda ha culto com janela aberta na demo'; end if;

  -- T1 culto de ontem (terminou há 30 h, janela fechou há 28 h), enviado agora pelo discípulo
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'Culto teste CV1', 'Culto', now() - interval '32 hours', now() - interval '30 hours', 'open') returning id into v_ev;
  perform pg_temp.cv1_como(v_disc);
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T1a ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T1a (sem cadastradoEm deveria recusar): %', coalesce(v_err, 'gravou'); end if;
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T1b ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev, 'cadastradoEm', to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS"Z"')));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T1b (hora fora da janela): %', coalesce(v_err, 'gravou'); end if;
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T1c ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev, 'cadastradoEm', 'xx'));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T1c (hora inválida): %', coalesce(v_err, 'gravou'); end if;
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T1d ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev, 'cadastradoEm', (now() + interval '1 hour')::text));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T1d (hora no futuro): %', coalesce(v_err, 'gravou'); end if;
  r := pg_temp.cv1_salvar(v_ch, jsonb_build_object('nome', 'Teste CV1 T1e ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev, 'conv', 'Irmã Teste',
             'cadastradoEm', (now() - interval '31 hours 50 minutes')::text, 'prim', current_date::text));
  v_txt := ((now() - interval '32 hours') at time zone 'America/Sao_Paulo')::date::text;
  if r->>'conv' is distinct from 'Irmã Teste' or r->>'origem' is distinct from 'visita igreja' or r->>'prim' is distinct from v_txt
     or (r->>'visitasIgreja')::int is distinct from 1 then
    raise exception 'FALHOU T1e (sem sinal, hora dentro da janela): conv=% origem=% prim=% (esperado %) visitas=%', r->>'conv', r->>'origem', r->>'prim', v_txt, r->>'visitasIgreja';
  end if;
  v_res := v_res || 'T1 ok (sem sinal: aceita só com culto + hora dentro da janela; conv/origem/prim/1 visita); ';

  -- T2 culto de 5 dias atrás (passou das 72 h): recusa mesmo com a hora dentro da janela
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'Culto teste CV1 antigo', 'Culto', now() - interval '5 days', now() - interval '5 days' + interval '2 hours', 'open') returning id into v_ev2;
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T2 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro', 'eventoId', v_ev2, 'cadastradoEm', (now() - interval '5 days' + interval '10 minutes')::text));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T2: %', coalesce(v_err, 'gravou'); end if;
  v_res := v_res || 'T2 ok (depois de 72 h recusa); ';

  -- T3 Membro sem GC: origem e data informada (até 365 dias); data antiga demais vira hoje
  r := pg_temp.cv1_salvar(v_ch, jsonb_build_object('nome', 'Teste CV1 T3a ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo',
             'origem', 'membro igreja', 'sexo', 'F', 'bairro', 'Centro', 'prim', (current_date - 10)::text));
  if r->>'origem' is distinct from 'membro igreja' or r->>'prim' is distinct from (current_date - 10)::text or r->>'conv' is distinct from '' then
    raise exception 'FALHOU T3a: origem=% prim=% conv=%', r->>'origem', r->>'prim', r->>'conv';
  end if;
  r := pg_temp.cv1_salvar(v_ch, jsonb_build_object('nome', 'Teste CV1 T3b ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo',
             'origem', 'membro igreja', 'sexo', 'F', 'bairro', 'Centro', 'prim', (current_date - 400)::text));
  if r->>'prim' is distinct from current_date::text then raise exception 'FALHOU T3b: prim=%', r->>'prim'; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 edição do "Convidado por": master troca e limpa; discípulo (sem poder editar) não sobrescreve
  perform pg_temp.cv1_como(v_master);
  r := pg_temp.cv1_salvar(v_ch, jsonb_build_object('nome', 'Teste CV1 T4 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo',
             'origem', 'membro igreja', 'sexo', 'M', 'bairro', 'Centro', 'conv', 'Pessoa A'));
  v_id := (r->>'id')::uuid;
  r := pg_temp.cv1_salvar(v_ch, (r - 'conv') || jsonb_build_object('conv', ''));
  if r->>'conv' is distinct from '' then raise exception 'FALHOU T4a (master limpa): %', r->>'conv'; end if;
  r := pg_temp.cv1_salvar(v_ch, (r - 'conv') || jsonb_build_object('conv', 'Pessoa A'));
  if r->>'conv' is distinct from 'Pessoa A' then raise exception 'FALHOU T4b (master troca): %', r->>'conv'; end if;
  perform pg_temp.cv1_como(v_disc);
  v_err := pg_temp.cv1_pessoa(v_ch, (r - 'conv') || jsonb_build_object('conv', 'Pessoa B'));
  select invited_by_text into v_txt from app.church_people where church_id = v_ch and person_id = v_id and ended_at is null;
  if v_txt is distinct from 'Pessoa A' then raise exception 'FALHOU T4c (discipulo sobrescreveu): % (erro %)', v_txt, v_err; end if;
  v_res := v_res || 'T4 ok (discípulo: ' || coalesce(v_err, 'sem erro') || '); ';

  -- T5 visitante do culto dentro da janela (regra de antes) continua igual
  update app.church_events set starts_at = now() - interval '30 minutes', ends_at = now() + interval '60 minutes' where id = v_ev;
  v_err := pg_temp.cv1_pessoa(v_ch, jsonb_build_object('nome', 'Teste CV1 T5 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita',
             'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev));
  if v_err is not null then raise exception 'FALHOU T5: %', v_err; end if;
  v_res := v_res || 'T5 ok; ';
  perform pg_temp.cv1_como(null);

  -- T6 REVERTER: corpos voltam ao md5 de antes e as funções novas somem
  perform pg_temp.cv1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p then raise exception 'FALHOU T6: save_person diferente'; end if;
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure) is distinct from v_md5_l then raise exception 'FALHOU T6: person_legacy diferente'; end if;
  if to_regprocedure('private.v39_visita_janela_offline(uuid,text,text)') is not null or to_regprocedure('private.v39_cad_vis_origem(uuid,uuid,jsonb)') is not null then
    raise exception 'FALHOU T6: funcoes novas ficaram';
  end if;
  v_res := v_res || 'T6 ok (reverter); ';

  raise exception 'TESTE CAD_VIS_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
