# Gera sql/CULTO_FIN_1_teste_rollback.sql a partir do _aplicar, do _reverter e dos casos (corpos idênticos aos arquivos).
import io, os
H = os.path.dirname(os.path.abspath(__file__))
rd = lambda n: io.open(os.path.join(H, n), encoding='utf-8').read()
apl, rev, casos = rd('CULTO_FIN_1_aplicar.sql'), rd('CULTO_FIN_1_reverter.sql'), rd('CULTO_FIN_1_casos.sql.tpl')
def corpo(s, tag):
    i = s.index('do $' + tag + '$'); j = s.rindex('$' + tag + '$;') + len(tag) + 3
    return s[i:j]
for t in ('APLICAR', 'REVERTER'):
    assert '$' + t + '$' not in apl + rev
out = '''-- =====================================================================
-- CULTO_FIN_1 · TESTE COM ROLLBACK
-- GERADO por sql/gerar_culto_fin1.py a partir do CULTO_FIN_1_aplicar.sql, do CULTO_FIN_1_reverter.sql e do CULTO_FIN_1_casos.sql.tpl.
-- Usa a Igreja Demonstração 2Gather. NÃO GRAVA NADA: o raise final desfaz tudo (inclusive Secretaria/Tesouraria dadas a duas discípulas).
-- Casos: T0 permissões e menu · T1 secretaria lança · T2 tesouraria só valores · T3 pastor só presença · T4 líder/supervisor recusados
--        T5 leitura sem valores para quem não vê · T6 campo ausente fica · T7 auditoria · T8 agenda do ministério · T9 reverter
-- RODADO em 08/12/2026 22:12 pelo conector (projeto de produção): TESTE CULTO_FIN_1 CONCLUIDO (nada foi gravado): T0 T1 T2 T3 T4 T5 T6 T7 T8 T9
-- =====================================================================
do $t$
declare
  v_ch      uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master  uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_pastor  uuid := '2ec3e943-d1b3-4c36-8da9-fdfd8a3507e9';
  v_sec     uuid := 'c4b0a4e5-4450-4f15-a1e7-6175a83491e8';
  v_tes     uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';
  v_lider   uuid := 'edc3ab82-90c4-448e-a980-ea379c35a976';
  v_super   uuid := '93d0a138-871e-46d2-ba10-aca286851114';
  v_daniela uuid := '25d6a1a8-5859-46eb-9ed9-ed772dd28b3e';
  v_min_kids uuid := '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  v_ev      uuid;
  v_kev uuid; r jsonb; v_res text := ''; v_md5 text; v_md5b text; v_ndef int; v_ndefb int;
begin
  select string_agg(md5(replace(prosrc, chr(13), '')), ',' order by oid) into v_md5 from pg_proc
   where oid in ('app.v39_list_event_summaries(uuid)'::regprocedure, 'app.v39_save_event_summary(uuid,text,uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  select count(*) into v_ndef from app.level_permission_defaults;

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
  execute $APLICAR$''' + corpo(apl, 'cfin1') + '''$APLICAR$;

''' + casos + '''
  -- T9 REVERTER: os corpos voltam ao original e a permissão nova sai
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  execute $REVERTER$''' + corpo(rev, 'cfin1R') + '''$REVERTER$;
  select string_agg(md5(replace(prosrc, chr(13), '')), ',' order by oid) into v_md5b from pg_proc
   where oid in ('app.v39_list_event_summaries(uuid)'::regprocedure, 'app.v39_save_event_summary(uuid,text,uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  select count(*) into v_ndefb from app.level_permission_defaults;
  perform pg_temp.ok(v_md5b = v_md5, 'T9 corpos voltaram ao original');
  perform pg_temp.ok(v_ndefb = v_ndef, 'T9 padroes de nivel voltaram');
  perform pg_temp.ok(not exists (select 1 from app.permissions where code = 'worship.financial.view') and not exists (select 1 from app.access_module_functions where menu_key in ('cultoValores', 'cultoValoresVer')), 'T9 permissao e chaves sairam');
  perform pg_temp.ok((select name from app.permissions where code = 'worship.financial.report') = 'Registrar financeiro operacional do culto', 'T9 nome devolvido');
  v_res := v_res || 'T9';

  raise exception 'TESTE CULTO_FIN_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
'''
io.open(os.path.join(H, 'CULTO_FIN_1_teste_rollback.sql'), 'w', encoding='utf-8', newline='\n').write(out)
print('ok', len(out))
