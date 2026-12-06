import sys
base = sys.argv[1]
def corpo(arq, tag):
    s = open(base + '/' + arq, encoding='utf-8').read()
    i = s.index('create or replace function pg_temp.')
    f = s.index('end ' + tag + ';') + len('end ' + tag + ';')
    return s[i:f]
JA = corpo('VISITA_JANELA_1_aplicar.sql', '$vj1$')
JR = corpo('VISITA_JANELA_1_reverter.sql', '$vj1r$')
IA = corpo('VISITA_IGREJA_1_aplicar.sql', '$vig1$')
IR = corpo('VISITA_IGREJA_1_reverter.sql', '$vig1r$')

cab = """-- =====================================================================
-- VISITA_IGREJA_1 · TESTE COM ROLLBACK
-- GERADO a partir dos _aplicar e _reverter do VISITA_JANELA_1 e do VISITA_IGREJA_1 (corpos idênticos).
-- Não editar à mão: rodar sql/gerar_visita_igreja1.py.
-- ULTIMA EXECUCAO (05/12/2026, Supabase): CONCLUIDO G1-G10 + G8b (G4: 1 líder avisado); depois, nada ficou no banco.
-- Usa a Igreja Demonstração 2Gather (discípulo, supervisor e master reais da demo). NAO GRAVA NADA: o raise final desfaz tudo.
-- Aplica o VISITA_JANELA_1 e depois o VISITA_IGREJA_1 (a ordem de produção).
-- Casos:
--   G1  discípulo, sem culto liberado: registrar visita de pessoa já cadastrada é recusado (VISITOR_REGISTRATION_CLOSED)
--   G2  culto liberado agora: visitante antigo (entrou há 10 dias, sem presença em culto) passa a 2 visitas; sem GC, ninguém avisado
--   G3  de novo no mesmo culto: jaHoje, continua 2
--   G4  pessoa num GC: o líder do GC recebe a notificação visita_igreja (se a demo tiver GC com líder com conta)
--   G5  a lista de pessoas (v39_person_legacy) traz visitasIgreja 2 e as 2 datas
--   G6  cadastro NOVO de visitante no culto: presença de visitante no culto (church_event_participants) e visitasIgreja 1
--   G7  pessoa de fora da igreja: PERSON_NOT_FOUND
--   G8  supervisor, sem culto aberto, com o culto de ontem: registra com a data de ontem (fora da trava)
--   G8b supervisor sem culto de hoje e sem informar culto: EVENT_NOT_FOUND (não há onde registrar)
--   G9  o navegador não chama mais a app.v39_record_church_visit (sem trava)
--   G10 REVERTER do VISITA_IGREJA_1: corpos voltam ao md5 de depois do VISITA_JANELA_1, funções somem, permissão antiga volta;
--       REVERTER do VISITA_JANELA_1: v39_save_person volta ao md5 original
-- =====================================================================
"""

corpo_teste = r"""
  v_txt := pg_temp.vj1_aplicar();
  select md5(prosrc) into v_md5_p_vj1 from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  v_txt := v_txt || ' / ' || pg_temp.vig1_aplicar();
  v_res := 'APLICAR: ' || v_txt || ' | ';

  update app.church_events set status = 'planned'
   where church_id = v_ch and ministry_id is null and status in ('open', 'completed')
     and now() between starts_at - interval '24 hours' and coalesce(ends_at, starts_at) + interval '24 hours';
  if private.v39_visita_janela_aberta(v_ch) then raise exception 'FALHOU PREPARO: ainda ha culto com janela aberta na demo'; end if;

  -- visitante antigo, sem GC: cadastrado pelo master (sem origem de culto) e com a entrada na igreja há 10 dias
  perform pg_temp.vj1_como(v_master);
  set local role authenticated;
  r := app.v39_save_person(v_ch, jsonb_build_object('nome', 'Teste VIG1 antigo ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'sexo', 'F', 'bairro', 'Centro'));
  reset role;
  v_x := (r->>'id')::uuid;
  update app.church_people set started_at = current_date - 10 where church_id = v_ch and person_id = v_x;
  if (private.v39_visitas_igreja_json(v_ch, v_x)->>'visitasIgreja')::int <> 1 then raise exception 'FALHOU PREPARO: visitante antigo deveria contar 1'; end if;

  -- G1
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vig1_visita(v_ch, v_x, null);
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU G1: %', coalesce(v_err, 'registrou sem culto'); end if;
  v_res := v_res || 'G1 ok; ';

  -- G2
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'Culto teste VIG1', 'Culto', now() - interval '30 minutes', now() + interval '60 minutes', 'open') returning id into v_ev;
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, v_ev); reset role;
  if (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 2 or not (j->>'semGC')::boolean or (j->>'avisados')::int <> 0 or j->>'eventoId' <> v_ev::text then
    raise exception 'FALHOU G2: %', j; end if;
  v_res := v_res || 'G2 ok; ';

  -- G3
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, null); reset role;
  if not (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 2 then raise exception 'FALHOU G3: %', j; end if;
  v_res := v_res || 'G3 ok; ';

  -- G4
  select gm.person_id, gm.growth_group_id into v_g, v_gc
    from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.church_id = v_ch
    join app.people p on p.id = gm.person_id and p.anonymized_at is null
   where gm.role_type = 'participant' and gm.status = 'active' and gm.ended_at is null
     and exists (select 1 from app.growth_group_memberships l join app.user_accounts ua on ua.person_id = l.person_id and ua.status = 'active'
                   join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_ch and c.status = 'active'
                  where l.growth_group_id = gm.growth_group_id and l.role_type = 'leader' and l.status = 'active' and l.ended_at is null)
   limit 1;
  if v_g is not null then
    set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_g, v_ev); reset role;
    if (j->>'semGC')::boolean or (j->>'avisados')::int < 1 or not (j->>'primeira')::boolean then raise exception 'FALHOU G4: %', j; end if;
    if not exists (select 1 from app.notifications where church_id = v_ch and notification_type = 'visita_igreja' and source_id = v_g) then
      raise exception 'FALHOU G4: notificacao nao gravada'; end if;
    v_res := v_res || 'G4 ok (' || (j->>'avisados') || ' avisado(s)); ';
  else
    v_res := v_res || 'G4 pulado (demo sem GC com lider com conta); ';
  end if;

  -- G5
  j := app.v39_person_legacy(v_ch, v_x);
  if (j->>'visitasIgreja')::int <> 2 or jsonb_array_length(j->'visitasIgrejaDatas') <> 2 or j->>'visitaIgrejaEm' <> (current_date - 10)::text then
    raise exception 'FALHOU G5: % / % / %', j->>'visitasIgreja', j->'visitasIgrejaDatas', j->>'visitaIgrejaEm'; end if;
  v_res := v_res || 'G5 ok; ';

  -- G6
  set local role authenticated;
  j := app.v39_save_person(v_ch, jsonb_build_object('nome', 'Teste VIG1 novo ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev));
  reset role;
  if (j->>'visitasIgreja')::int <> 1 or not exists (select 1 from app.church_event_participants where person_id = (j->>'id')::uuid and event_id = v_ev
        and participation_role = 'visitante' and attendance_status = 'present' and notes = 'cadastro_visitante') then raise exception 'FALHOU G6: %', j; end if;
  v_res := v_res || 'G6 ok; ';

  -- G7
  v_err := pg_temp.vig1_visita(v_ch, gen_random_uuid(), v_ev);
  if v_err is distinct from 'PERSON_NOT_FOUND' then raise exception 'FALHOU G7: %', coalesce(v_err, 'registrou'); end if;
  v_res := v_res || 'G7 ok; ';

  -- G8 supervisor, culto de hoje fechado, culto de ontem
  update app.church_events set status = 'planned' where id = v_ev;
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, completed_at)
  values (v_ch, 'Culto ontem VIG1', 'Culto', now() - interval '1 day', now() - interval '1 day' + interval '90 minutes', 'completed', now() - interval '1 day' + interval '90 minutes') returning id into v_ev2;
  perform pg_temp.vj1_como(v_sup);
  set local role authenticated; j := app.v39_registrar_visita_igreja(v_ch, v_x, v_ev2); reset role;
  if (j->>'jaHoje')::boolean or (j->>'visitas')::int <> 3 or (j->>'data')::date <> ((now() - interval '1 day') at time zone 'America/Sao_Paulo')::date then
    raise exception 'FALHOU G8: %', j; end if;
  v_res := v_res || 'G8 ok; ';
  v_err := pg_temp.vig1_visita(v_ch, v_x, null);
  if v_err is distinct from 'EVENT_NOT_FOUND' then raise exception 'FALHOU G8b: %', coalesce(v_err, 'registrou sem culto'); end if;
  v_res := v_res || 'G8b ok; ';

  -- G9
  if has_function_privilege('authenticated', 'app.v39_record_church_visit(uuid,uuid,date,text)', 'execute') then raise exception 'FALHOU G9: authenticated ainda executa'; end if;
  v_res := v_res || 'G9 ok; ';

  -- G10
  v_txt := pg_temp.vig1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p_vj1 then raise exception 'FALHOU G10: v39_save_person diferente do VISITA_JANELA_1'; end if;
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure) is distinct from v_md5_l then raise exception 'FALHOU G10: v39_person_legacy diferente'; end if;
  if to_regprocedure('app.v39_registrar_visita_igreja(uuid,uuid,uuid)') is not null or to_regprocedure('private.v39_visitas_igreja_json(uuid,uuid)') is not null then raise exception 'FALHOU G10: funcao ficou'; end if;
  if not has_function_privilege('authenticated', 'app.v39_record_church_visit(uuid,uuid,date,text)', 'execute') then raise exception 'FALHOU G10: permissao antiga nao voltou'; end if;
  v_txt := v_txt || ' / ' || pg_temp.vj1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p then raise exception 'FALHOU G10: v39_save_person diferente do original'; end if;
  v_res := v_res || 'G10 ok (REVERTER: ' || v_txt || ')';
"""

out = cab + """do $t$
declare
  v_ch     uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_disc   uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';   -- auth do discípulo da demo
  v_sup    uuid := '93d0a138-871e-46d2-ba10-aca286851114';   -- auth do supervisor da demo
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do master
  v_md5_p text; v_md5_l text; v_md5_p_vj1 text; v_ev uuid; v_ev2 uuid; v_x uuid; v_g uuid; v_gc uuid;
  r jsonb; j jsonb; v_res text := ''; v_err text; v_txt text;
begin
  select md5(prosrc) into v_md5_p from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  select md5(prosrc) into v_md5_l from pg_proc where oid = 'app.v39_person_legacy(uuid,uuid)'::regprocedure;

  -- ajudantes do teste
  execute $h$ create or replace function pg_temp.vj1_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.vig1_visita(p_ch uuid, p_pessoa uuid, p_ev uuid) returns text language plpgsql as $x$ begin
    set local role authenticated; perform app.v39_registrar_visita_igreja(p_ch, p_pessoa, p_ev); reset role; return null;
  exception when others then reset role; return sqlerrm; end $x$ $h$;

  -- APLICAR e REVERTER das duas etapas (corpos idênticos aos arquivos)
  execute $defJA$""" + JA + """$defJA$;
  execute $defJR$""" + JR + """$defJR$;
  execute $defIA$""" + IA + """$defIA$;
  execute $defIR$""" + IR + """$defIR$;
""" + corpo_teste + """
  raise exception 'TESTE VISITA_IGREJA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
"""
open(base + '/VISITA_IGREJA_1_teste_rollback.sql', 'w', encoding='utf-8', newline='\n').write(out)
print(len(out))
