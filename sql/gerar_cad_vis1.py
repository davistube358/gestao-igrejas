# Gera sql/CAD_VIS_1_teste_rollback.sql a partir do _aplicar e do _reverter (corpos idênticos).
# Uso: python -I sql/gerar_cad_vis1.py sql
import sys
base = sys.argv[1]
ap = open(base + '/CAD_VIS_1_aplicar.sql', encoding='utf-8').read()
rv = open(base + '/CAD_VIS_1_reverter.sql', encoding='utf-8').read()
def corpo(s, tag):
    i = s.index('create or replace function pg_temp.')
    f = s.index('end ' + tag + ';') + len('end ' + tag + ';')
    return s[i:f]
A = corpo(ap, '$cv1$')
R = corpo(rv, '$cv1r$')
assert '$defA$' not in A and '$defR$' not in R

testes = r"""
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
"""

out = """-- =====================================================================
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
  execute $defA$""" + A + """$defA$;
  execute $defR$""" + R + """$defR$;
  v_res := v_res || 'aplicar: ' || pg_temp.cv1_aplicar();
""" + testes + """
  raise exception 'TESTE CAD_VIS_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
"""
open(base + '/CAD_VIS_1_teste_rollback.sql', 'w', encoding='utf-8', newline='\n').write(out)
print('ok', len(out))
