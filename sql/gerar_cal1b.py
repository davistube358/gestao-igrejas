# Gera sql/CAL_1B_teste_rollback.sql a partir do _aplicar, do _reverter e dos casos (corpos idênticos aos arquivos).
import io, os
H = os.path.dirname(os.path.abspath(__file__))
rd = lambda n: io.open(os.path.join(H, n), encoding='utf-8').read()
apl, rev, casos = rd('CAL_1B_aplicar.sql'), rd('CAL_1B_reverter.sql'), rd('CAL_1B_casos.sql.tpl')
def corpo(s, tag):  # só o bloco do ... ; (sem os comentários do topo)
    i = s.index('do $' + tag + '$'); j = s.rindex('$' + tag + '$;') + len(tag) + 3
    return s[i:j]
for t in ('APLICAR', 'REVERTER'):
    assert '$' + t + '$' not in apl + rev
out = '''-- =====================================================================
-- CAL_1B · TESTE COM ROLLBACK
-- GERADO por sql/gerar_cal1b.py a partir do CAL_1B_aplicar.sql, do CAL_1B_reverter.sql e do CAL_1B_casos.sql.tpl. Não editar à mão.
-- Usa a Igreja Demonstração 2Gather (usuários reais da demo). NÃO GRAVA NADA: o raise final desfaz tudo.
-- Última execução: 07/12/2026 pelo conector, T0 a T13 ok (terminou em TESTE CAL_1B CONCLUIDO).
-- Usuários: master; pastor (demo.ricardo); líder da Música (demo.rafael, nível discípulo); líder do Kids (demo.daniela);
--           discípula (demo.camila); líder de GC (demo.marcos).
-- Casos: T0 permissões padrão · T1 Locais · T2 culto com local · T3 choque e encostar · T4 eventos do mesmo culto não se chocam
--        T5 igreja toda = pendente; choque com o culto · T6 título escondido de quem não vê · T7 quem vê no calendário
--        T8 aprovar, recusar com motivo, voltar para pendente · T9 sala do Kids reserva o local · T10 inativar local
--        T11 sem término = até o fim do dia · T12 mover e cancelar o culto · T13 reverter (corpos voltam ao md5 original)
-- =====================================================================
do $t$
declare
  v_ch      uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master  uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_pastor  uuid := '2ec3e943-d1b3-4c36-8da9-fdfd8a3507e9';
  v_rafael  uuid := '1c3ac94c-0c8d-4aa7-94cc-646702fab7b9';
  v_daniela uuid := '25d6a1a8-5859-46eb-9ed9-ed772dd28b3e';
  v_camila  uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';
  v_marcos  uuid := '7874f74a-4f32-4068-bce0-885c2020ee20';
  v_min_mus  uuid := '8fdaf904-da80-42a4-851c-4f0d6407e182';
  v_min_kids uuid := '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  v_d date := (now() at time zone 'America/Sao_Paulo')::date + 10;
  v_templo uuid; v_sala2 uuid; v_salak uuid; v_cant uuid; v_culto uuid; v_mus uuid; v_kidsev uuid; v_conf uuid;
  v_ens uuid; v_int uuid; v_plan uuid; v_kroom uuid; v_pais uuid;
  r jsonb; v_res text := ''; v_md5 text; v_md5b text;
begin
  select string_agg(md5(prosrc), ',' order by oid) into v_md5 from pg_proc
   where oid in ('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure, 'app.v39_min_event_save(uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);

  execute $h$ create or replace function pg_temp.q(p_auth uuid, p_sql text, p_papel boolean default true) returns jsonb language plpgsql as $x$
  declare r jsonb; v_det text; begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true);
    if p_papel then set local role authenticated; end if;
    execute p_sql into r;
    reset role; return coalesce(r, 'null'::jsonb);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; reset role;
    return jsonb_build_object('erro', sqlerrm || coalesce(' ' || nullif(v_det, ''), ''));
  end $x$ $h$;
  execute $h$ create or replace function pg_temp.ok(p_cond boolean, p_msg text) returns void language plpgsql as $x$ begin
    if not coalesce(p_cond, false) then raise exception 'FALHOU: %', p_msg; end if; end $x$ $h$;

  -- APLICAR (corpo idêntico ao arquivo)
  execute $APLICAR$''' + corpo(apl, 'cal1b') + '''$APLICAR$;

''' + casos + '''
  -- T13 REVERTER: limpa os dados do teste e reverte; os corpos voltam ao md5 de antes
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  -- sala do Kids e eventos não se apagam (regras do banco): só desliga local, quem vê e aprovação; o raise final desfaz tudo
  update app.kids_rooms set location_id = null where location_id is not null;
  update app.church_events set location_id = null, visibility = 'ministry' where location_id is not null or visibility <> 'ministry' or approval_status is not null;
  perform pg_temp.ok(not exists (select 1 from app.church_events where approval_status is not null), 'T13 aprovação desligada');
  delete from app.church_locations where church_id = v_ch;
  execute $REVERTER$''' + corpo(rev, 'cal1bR') + '''$REVERTER$;
  select string_agg(md5(prosrc), ',' order by oid) into v_md5b from pg_proc
   where oid in ('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure, 'app.v39_min_event_save(uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  perform pg_temp.ok(v_md5b = v_md5, 'T13 corpos voltaram ao original');
  perform pg_temp.ok(to_regclass('app.church_locations') is null and not exists (select 1 from app.permissions where code like 'worship.events.approve%'), 'T13 tabela e permissões saíram');
  perform pg_temp.ok(not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'church_events' and column_name in ('location_id', 'visibility')), 'T13 colunas saíram');
  v_res := v_res || 'T13';

  raise exception 'TESTE CAL_1B CONCLUIDO (nada foi gravado): % · md5 do script enviado %', v_res, md5(current_query());
end $t$;
'''
io.open(os.path.join(H, 'CAL_1B_teste_rollback.sql'), 'w', encoding='utf-8', newline='\n').write(out)
print('ok', len(out))
