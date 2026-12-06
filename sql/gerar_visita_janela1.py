import sys, re
base = sys.argv[1]
ap = open(base + '/VISITA_JANELA_1_aplicar.sql', encoding='utf-8').read()
rv = open(base + '/VISITA_JANELA_1_reverter.sql', encoding='utf-8').read()
def corpo(s, tag):
    i = s.index('create or replace function pg_temp.')
    f = s.index('end ' + tag + ';') + len('end ' + tag + ';')
    return s[i:f]
A = corpo(ap, '$vj1$')
R = corpo(rv, '$vj1r$')
assert '$defA$' not in A and '$defR$' not in R

testes = r"""
  -- cenário: nenhum culto/evento liberado com a janela aberta agora na demo (só dentro deste teste;
  -- os encerrados há mais de 24 h ficam travados pela TRAVA24 e não interferem)
  update app.church_events set status = 'planned'
   where church_id = v_ch and ministry_id is null and status in ('open', 'completed')
     and now() between starts_at - interval '24 hours' and coalesce(ends_at, starts_at) + interval '24 hours';
  if private.v39_visita_janela_aberta(v_ch) then raise exception 'FALHOU PREPARO: ainda ha culto com janela aberta na demo'; end if;

  -- T1 discípulo sem culto
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T1 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro'));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T1: %', coalesce(v_err, 'gravou sem culto'); end if;
  v_res := v_res || 'T1 ok; ';

  -- T2 culto liberado agora (começou há 30 min)
  insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status)
  values (v_ch, 'Culto teste VJ1', 'Culto', now() - interval '30 minutes', now() + interval '60 minutes', 'open') returning id into v_ev;
  set local role authenticated;
  r := app.v39_save_person(v_ch, jsonb_build_object('nome', 'Teste VJ1 T2 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', v_ev));
  reset role;
  v_res := v_res || 'T2 ok; ';

  -- T3 janela fechou há 2 h: sem eventoId recusa, com eventoId aceita
  update app.church_events set starts_at = now() - interval '6 hours', ends_at = now() - interval '4 hours' where id = v_ev;
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T3a ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro'));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T3a: %', coalesce(v_err, 'gravou'); end if;
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T3b ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro', 'eventoId', v_ev));
  if v_err is not null then raise exception 'FALHOU T3b: %', v_err; end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 janela fechou há 7 h, com eventoId
  update app.church_events set starts_at = now() - interval '11 hours', ends_at = now() - interval '9 hours' where id = v_ev;
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T4 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro', 'eventoId', v_ev));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T4: %', coalesce(v_err, 'gravou'); end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 no horário, mas não liberado
  update app.church_events set starts_at = now() - interval '30 minutes', ends_at = now() + interval '60 minutes', status = 'planned' where id = v_ev;
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T5 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro', 'eventoId', v_ev));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T5: %', coalesce(v_err, 'gravou'); end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 evento de ministério liberado no horário não abre o cadastro
  select id into v_min from app.ministries where church_id = v_ch limit 1;
  if v_min is not null then
    insert into app.church_events (church_id, name, event_type, starts_at, ends_at, status, ministry_id)
    values (v_ch, 'Kids teste VJ1', 'Kids', now() - interval '30 minutes', now() + interval '60 minutes', 'open', v_min);
    v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T6 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'F', 'bairro', 'Centro'));
    if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T6: %', coalesce(v_err, 'gravou'); end if;
    v_res := v_res || 'T6 ok; ';
  else
    v_res := v_res || 'T6 pulado (demo sem ministerio); ';
  end if;

  -- T7 Membro sem GC; T8 visitante do GC
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T7 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja', 'sexo', 'M', 'bairro', 'Centro'));
  if v_err is not null then raise exception 'FALHOU T7: %', v_err; end if;
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T8 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita GC', 'sexo', 'M', 'bairro', 'Centro'));
  if v_err is not null then raise exception 'FALHOU T8: %', v_err; end if;
  v_res := v_res || 'T7 ok; T8 ok; ';

  -- T10 edição do cadastro criado no T2 não é barrada pela trava
  v_err := pg_temp.vj1_pessoa(v_ch, r || jsonb_build_object('origem', 'visita igreja', 'obs', 'editado VJ1'));
  if v_err = 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T10: edicao barrada pela trava'; end if;
  v_res := v_res || 'T10 ok' || coalesce(' (outra regra: ' || v_err || ')', '') || '; ';

  -- T9 supervisor sem culto
  perform pg_temp.vj1_como(v_sup);
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T9 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro'));
  if v_err is not null then raise exception 'FALHOU T9: %', v_err; end if;
  v_res := v_res || 'T9 ok; ';

  -- T12 Abre/Fecha gravados pelo v39_save_church_event (master)
  perform pg_temp.vj1_como(v_master);
  set local role authenticated;
  select * into e from app.v39_save_church_event(v_ch, null, jsonb_build_object('name', 'Culto janela VJ1', 'event_type', 'Culto',
         'starts_at', now() + interval '150 minutes', 'ends_at', now() + interval '240 minutes', 'status', 'open', 'description', null,
         'visitor_reg_before_min', 180, 'visitor_reg_after_min', 30));
  reset role;
  if e.visitor_reg_before_min is distinct from 180 or e.visitor_reg_after_min is distinct from 30 or e.description is not null then
    raise exception 'FALHOU T12a: gravou % / % / %', e.visitor_reg_before_min, e.visitor_reg_after_min, e.description; end if;
  set local role authenticated;   -- edição sem as chaves (ex.: só o título): mantém os minutos
  select * into e from app.v39_save_church_event(v_ch, e.id, jsonb_build_object('name', 'Culto janela VJ1 b', 'event_type', 'Culto',
         'starts_at', e.starts_at, 'ends_at', e.ends_at, 'status', 'open'));
  reset role;
  if e.visitor_reg_before_min is distinct from 180 or e.visitor_reg_after_min is distinct from 30 then raise exception 'FALHOU T12b: perdeu os minutos'; end if;
  begin
    set local role authenticated;
    perform app.v39_save_church_event(v_ch, e.id, jsonb_build_object('name', 'x', 'event_type', 'Culto', 'starts_at', e.starts_at, 'status', 'open', 'visitor_reg_before_min', 2000));
    reset role; raise exception 'FALHOU T12c: aceitou 2000 min';
  exception when others then reset role; if sqlerrm like 'FALHOU%' then raise; end if;
    if sqlerrm <> 'EVENT_WINDOW_INVALID' then raise exception 'FALHOU T12c: %', sqlerrm; end if;
  end;
  v_res := v_res || 'T12 ok; ';

  -- T13 a janela usa os minutos gravados: culto daqui a 2h30 com Abre 180 já aceita; com Abre vazio (60) recusa
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T13a ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', e.id));
  if v_err is not null then raise exception 'FALHOU T13a: %', v_err; end if;
  perform pg_temp.vj1_como(v_master);
  set local role authenticated;   -- chave presente e vazia: volta ao padrão
  select * into e from app.v39_save_church_event(v_ch, e.id, jsonb_build_object('name', 'Culto janela VJ1 c', 'event_type', 'Culto',
         'starts_at', e.starts_at, 'ends_at', e.ends_at, 'status', 'open', 'visitor_reg_before_min', null, 'visitor_reg_after_min', null));
  reset role;
  if e.visitor_reg_before_min is not null then raise exception 'FALHOU T13b: nao limpou'; end if;
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T13c ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro', 'eventoId', e.id));
  if v_err is distinct from 'VISITOR_REGISTRATION_CLOSED' then raise exception 'FALHOU T13c: %', coalesce(v_err, 'gravou antes de abrir'); end if;
  v_res := v_res || 'T13 ok; ';

  -- T15 regra única de quem fica fora da trava, consultada pelo app: discípulo não, supervisor sim
  perform pg_temp.vj1_como(v_disc);
  set local role authenticated; v_b1 := app.v39_visita_livre(v_ch); reset role;
  perform pg_temp.vj1_como(v_sup);
  set local role authenticated; v_b2 := app.v39_visita_livre(v_ch); reset role;
  if v_b1 or not v_b2 then raise exception 'FALHOU T15: discipulo % / supervisor %', v_b1, v_b2; end if;
  v_res := v_res || 'T15 ok; ';

  -- T14 REVERTER: os dois corpos voltam ao md5 de antes e o discípulo volta a cadastrar sem culto (comportamento antigo)
  reset role;
  v_txt := pg_temp.vj1_reverter();
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure) is distinct from v_md5_p then raise exception 'FALHOU T14: v39_save_person diferente'; end if;
  if (select md5(prosrc) from pg_proc where oid = 'app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure) is distinct from v_md5_e then raise exception 'FALHOU T14: v39_save_church_event diferente'; end if;
  if to_regprocedure('private.v39_visita_janela_aberta(uuid,text)') is not null or to_regprocedure('app.v39_visita_livre(uuid)') is not null
     or to_regprocedure('private.v39_visita_livre(uuid)') is not null then raise exception 'FALHOU T14: funcao ficou'; end if;
  update app.church_events set status = 'planned' where church_id = v_ch and name like 'Culto janela VJ1%';
  perform pg_temp.vj1_como(v_disc);
  v_err := pg_temp.vj1_pessoa(v_ch, jsonb_build_object('nome', 'Teste VJ1 T14 ' || gen_random_uuid(), 'tipo', 'Visitante', 'status', 'Em visita', 'origem', 'visita igreja', 'sexo', 'M', 'bairro', 'Centro'));
  if v_err is not null then raise exception 'FALHOU T14: %', v_err; end if;
  v_res := v_res || 'T14 ok (REVERTER ok: ' || v_txt || ')';
"""

cab = """-- =====================================================================
-- VISITA_JANELA_1 · TESTE COM ROLLBACK
-- GERADO a partir do _aplicar e do _reverter (corpos idênticos). Não editar à mão: rodar o gerador.
-- ULTIMA EXECUCAO (05/12/2026, Supabase): T1-T14 CONCLUIDO; trava + livre (T15: discípulo f, supervisor t, master t) conferidos de novo
--   junto com o teste do VISITA_IGREJA_1, que aplica e reverte este mesmo corpo; depois, nada ficou no banco.
-- Usa a Igreja Demonstração 2Gather (discípulo, supervisor e master reais da demo). NAO GRAVA NADA: o raise final desfaz tudo.
-- Casos:
--   T1  discípulo, sem culto liberado: visitante do culto recusado (VISITOR_REGISTRATION_CLOSED)
--   T2  culto liberado agora (começou há 30 min): discípulo cadastra
--   T3  culto cuja janela fechou há 2 h: sem eventoId recusado; com eventoId (envio sem sinal) aceito
--   T4  culto cuja janela fechou há 7 h, com eventoId: recusado
--   T5  culto no horário mas NÃO liberado (planned): recusado
--   T6  evento de ministério (Kids) liberado no horário: não abre o cadastro
--   T7  Membro sem GC ("membro igreja") sem culto: cadastra;  T8 visitante do GC ("visita GC") sem culto: cadastra
--   T9  supervisor sem culto: cadastra (fora da trava, como na v38)
--   T10 edição de cadastro existente sem culto: não é barrada pela trava
--   T12 Abre/Fecha: gravados (180/30), mantidos numa edição sem as chaves, 2000 min recusado (EVENT_WINDOW_INVALID),
--       e a descrição do evento não recebe os minutos
--   T13 a janela usa os minutos gravados: culto daqui a 2h30 com Abre 180 aceita; Abre vazio (padrão 60) recusa
--   T15 app.v39_visita_livre (regra única que o app consulta): discípulo false, supervisor true
--   T14 REVERTER: os dois corpos voltam ao md5 de antes, as funções novas somem e o cadastro volta a ser livre
-- =====================================================================
"""

out = cab + """do $t$
declare
  v_ch     uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_disc   uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';   -- auth do discípulo da demo
  v_sup    uuid := '93d0a138-871e-46d2-ba10-aca286851114';   -- auth do supervisor da demo
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do master
  v_md5_p text; v_md5_e text; v_ev uuid; v_min uuid; r jsonb; e record; v_res text := ''; v_err text; v_txt text; v_b1 boolean; v_b2 boolean;
begin
  select md5(prosrc) into v_md5_p from pg_proc where oid = 'app.v39_save_person(uuid,jsonb)'::regprocedure;
  select md5(prosrc) into v_md5_e from pg_proc where oid = 'app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure;

  -- ajudantes do teste
  execute $h$ create or replace function pg_temp.vj1_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.vj1_pessoa(p_ch uuid, p jsonb) returns text language plpgsql as $x$ begin
    set local role authenticated; perform app.v39_save_person(p_ch, p); reset role; return null;
  exception when others then reset role; return sqlerrm; end $x$ $h$;

  -- APLICAR e REVERTER (corpos idênticos aos arquivos)
  execute $defA$""" + A + """$defA$;
  execute $defR$""" + R + """$defR$;
  v_txt := pg_temp.vj1_aplicar();
  v_res := 'APLICAR: ' || v_txt || ' | ';
""" + testes + """
  raise exception 'TESTE VISITA_JANELA_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
"""
open(base + '/VISITA_JANELA_1_teste_rollback.sql', 'w', encoding='utf-8', newline='\n').write(out)
print(len(out))
