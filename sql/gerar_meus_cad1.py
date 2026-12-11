# -*- coding: utf-8 -*-
"""MEUS_CAD_1: gera o MEUS_CAD_1_teste_rollback.sql com os MESMOS corpos do _aplicar e do _reverter.
Uso: python sql/gerar_meus_cad1.py   (rodar da raiz do repositório ou de sql/)"""
import os, re

AQUI = os.path.dirname(os.path.abspath(__file__))


def corpo(nome, marca):
    s = open(os.path.join(AQUI, nome), encoding='utf-8').read()
    a = s.index('--@@' + marca + '_INICIO') + len('--@@' + marca + '_INICIO')
    b = s.index('--@@' + marca + '_FIM')
    return s[a:b].strip('\n')


def comandos(txt):
    """Divide em comandos: cada função termina em '$function$;'; o resto é uma linha por comando."""
    out, buf = [], []
    dentro = False
    for ln in txt.split('\n'):
        if not dentro and not ln.strip():
            continue
        if not dentro and ln.lower().startswith('create or replace function'):
            dentro = True
        if dentro:
            buf.append(ln)
            if ln.rstrip().endswith('$function$;'):
                out.append('\n'.join(buf).rstrip()[:-1]); buf = []; dentro = False
        else:
            out.append(ln.rstrip().rstrip(';'))
    assert not buf, 'função sem fim'
    for c in out:
        assert '$X$' not in c
    return out


def bloco(cmds):
    return '\n'.join('  execute $X$' + c + '\n$X$;' for c in cmds)


APLICAR = bloco(comandos(corpo('MEUS_CAD_1_aplicar.sql', 'CORPO_APLICAR')))
REVERTER = bloco(comandos(corpo('MEUS_CAD_1_reverter.sql', 'CORPO_REVERTER')))

TESTE = r'''-- =====================================================================
-- MEUS_CAD_1 · TESTE COM ROLLBACK
-- GERADO por sql/gerar_meus_cad1.py a partir do _aplicar e do _reverter (corpos idênticos). Não editar à mão.
-- NAO GRAVA NADA: o raise final desfaz tudo. Usa a conta de teste teste.voluntario2 (Viver Church Matão),
-- as 3 pessoas TESTE LVRASC criadas por ela e o master da Igreja Demonstração 2Gather.
-- Casos:
--   T0  antes: voluntário sem GC é recusado; corpo atual da função é o esperado (md5)
--   T1  voluntário sem GC vê os 3 cadastros dele e só eles
--   T2  pessoa restringida (anonimizada) some
--   T3  cadastro com mais de 30 dias: sem GC continua; com GC ativo some; de novo recente com GC volta
--   T4  outra igreja e chamada sem login: recusa
--   T5  master: lista idêntica à de antes (ramo sem mudança)
--   T6  checagem de duplicado: nome+telefone, nome+nascimento, primeiro+último nome, só nome, telefone errado,
--       campos devolvidos (sem CPF/endereço/nascimento/telefone inteiro), outra igreja e sem login
--   T7  REVERTER: corpo volta ao md5 de antes e a função nova some
-- =====================================================================
do $t$
declare
  v_ch     uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';   -- Viver Church Matão
  v_vol    uuid := 'a34d6269-c741-4dfc-bbe3-a1281daa5bd8';   -- auth de teste.voluntario2 (Voluntário, sem GC ativo)
  v_acc    uuid := '11af25d3-5bf7-4f09-8859-217d950b39b8';   -- conta de teste.voluntario2
  v_demo   uuid := 'dec0de00-0000-4000-8000-000000000001';   -- Igreja Demonstração 2Gather
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do master da demo
  v_md5_antes text := '4ba044ee581b7b67e6cab8209c6db34c';    -- md5 do corpo atual (sem \r)
  v_um uuid; v_vis uuid; v_dois uuid; v_gc uuid; r jsonb; v_base text; v_res text := ''; v_t text;
begin
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_list_people(uuid)'::regprocedure) <> v_md5_antes then
    raise exception 'MEUS_CAD_1: app.v39_list_people mudou desde a análise; refazer o teste antes de aplicar';
  end if;
  select id into v_um   from app.people where full_name = 'TESTE LVRASC Membro Um';
  select id into v_vis  from app.people where full_name = 'TESTE LVRASC Visitante Um';
  select id into v_dois from app.people where full_name = 'TESTE LVRASC Membro Dois';
  select id into v_gc from app.growth_groups where church_id = v_ch and status = 'active' order by created_at limit 1;
  if v_um is null or v_vis is null or v_dois is null or v_gc is null then raise exception 'MEUS_CAD_1: dados de teste ausentes'; end if;

  -- ajudantes do teste
  execute $h$ create or replace function pg_temp.mc_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', case when p_auth is null then '' else json_build_object('sub', p_auth, 'role', 'authenticated')::text end, true);
    perform set_config('request.jwt.claim.sub', coalesce(p_auth::text, ''), true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.mc_lista(p_ch uuid) returns jsonb language plpgsql as $x$ declare r jsonb; begin
    set local role authenticated; r := app.v39_list_people(p_ch); reset role; return jsonb_build_object('l', r);
  exception when others then reset role; return jsonb_build_object('erro', sqlerrm); end $x$ $h$;
  execute $h$ create or replace function pg_temp.mc_chk(p_ch uuid, n text, f text, d text) returns jsonb language plpgsql as $x$ declare r jsonb; begin
    set local role authenticated; execute 'select app.v39_checar_pessoa_cadastro($1, $2, $3, $4)' into r using p_ch, n, f, d; reset role; return r;
  exception when others then reset role; return jsonb_build_object('erro', sqlerrm); end $x$ $h$;
  execute $h$ create or replace function pg_temp.mc_ids(r jsonb) returns text language sql as $x$
    select coalesce(string_agg(x->>'id', ',' order by x->>'id'), '') from jsonb_array_elements(coalesce(r->'l', '[]'::jsonb)) x $x$ $h$;

  -- T0 antes
  perform pg_temp.mc_como(v_vol); r := pg_temp.mc_lista(v_ch);
  if r ? 'l' then raise exception 'T0: antes, o voluntário sem GC deveria ser recusado: %', left(r::text, 300); end if;
  perform pg_temp.mc_como(v_master); r := pg_temp.mc_lista(v_demo);
  if not r ? 'l' then raise exception 'T0: master da demo recusado: %', r; end if;
  v_base := md5(r->>'l'); v_res := v_res || 'T0 ok; ';

  -- APLICAR (corpo idêntico ao MEUS_CAD_1_aplicar.sql)
@@APLICAR@@

  -- T1
  perform pg_temp.mc_como(v_vol); r := pg_temp.mc_lista(v_ch);
  if not r ? 'l' then raise exception 'T1: voluntário recusado: %', r; end if;
  if pg_temp.mc_ids(r) <> (select string_agg(x::text, ',' order by x::text) from unnest(array[v_um, v_vis, v_dois]) x) then
    raise exception 'T1: esperado só os 3 cadastros dele, veio %', pg_temp.mc_ids(r); end if;
  if exists (select 1 from jsonb_array_elements(r->'l') x where x->>'criadoPor' <> v_acc::text) then raise exception 'T1: veio cadastro de outra conta'; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2 restringida
  begin   -- a trava LGPD não deixa voltar a pessoa para 'active': desfaz este trecho com um sub-bloco
    update app.people set status = 'restricted' where id = v_dois;
    r := pg_temp.mc_lista(v_ch);
    v_t := case when jsonb_array_length(r->'l') = 2 and pg_temp.mc_ids(r) not like '%' || v_dois || '%' then 'ok' else coalesce(pg_temp.mc_ids(r), r::text) end;
    raise exception 'MC_DESFAZ';
  exception when raise_exception then if sqlerrm <> 'MC_DESFAZ' then raise; end if;
  end;
  if v_t <> 'ok' then raise exception 'T2: restringida deveria sumir: %', v_t; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3 prazo de 30 dias x GC
  update app.church_people set created_at = now() - interval '40 days' where church_id = v_ch and person_id = v_um;
  r := pg_temp.mc_lista(v_ch);
  if jsonb_array_length(r->'l') <> 3 then raise exception 'T3a: antigo SEM GC deveria continuar: %', pg_temp.mc_ids(r); end if;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gc, v_um, 'participant', 'active', current_date);
  r := pg_temp.mc_lista(v_ch);
  if jsonb_array_length(r->'l') <> 2 or pg_temp.mc_ids(r) like '%' || v_um || '%' then raise exception 'T3b: antigo COM GC deveria sumir: %', pg_temp.mc_ids(r); end if;
  update app.church_people set created_at = now() - interval '2 days' where church_id = v_ch and person_id = v_um;
  r := pg_temp.mc_lista(v_ch);
  if jsonb_array_length(r->'l') <> 3 then raise exception 'T3c: recente COM GC deveria aparecer: %', pg_temp.mc_ids(r); end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 outra igreja / sem login
  r := pg_temp.mc_lista(v_demo);
  if r ? 'l' then raise exception 'T4a: outra igreja deveria recusar: %', left(r::text, 300); end if;
  perform pg_temp.mc_como(null); r := pg_temp.mc_lista(v_ch);
  if r ? 'l' then raise exception 'T4b: sem login deveria recusar'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 master igual
  perform pg_temp.mc_como(v_master); r := pg_temp.mc_lista(v_demo);
  if md5(r->>'l') <> v_base then raise exception 'T5: lista do master mudou'; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 checagem de duplicado
  perform pg_temp.mc_como(v_vol);
  r := pg_temp.mc_chk(v_ch, 'TESTE LVRASC Visitante Um', '(16) 99000-0002', null);
  if r ? 'erro' or jsonb_array_length(r->'itens') <> 1 or r->'itens'->0->>'id' <> v_vis::text
     or not (r->'itens'->0->>'mesmoFone')::boolean or r->'itens'->0->>'fone4' <> '0002' then raise exception 'T6a: nome+telefone: %', r; end if;
  if (select count(*) from jsonb_object_keys(r->'itens'->0) k where k in ('cpf', 'endereco', 'numero', 'cep', 'nasc', 'fone', 'email', 'obs')) > 0 then
    raise exception 'T6b: devolveu dado demais: %', r; end if;
  r := pg_temp.mc_chk(v_ch, 'teste lvrasc visitante um', '', '2012-03-04');
  if jsonb_array_length(r->'itens') <> 1 or (r->'itens'->0->>'mesmoFone')::boolean or r->'itens'->0->>'fone4' <> '' then raise exception 'T6c: nome+nascimento: %', r; end if;
  r := pg_temp.mc_chk(v_ch, 'Teste Um', '16990000002', null);
  if jsonb_array_length(r->'itens') <> 1 or r->'itens'->0->>'id' <> v_vis::text then raise exception 'T6d: primeiro+último nome: %', r; end if;
  r := pg_temp.mc_chk(v_ch, 'TESTE LVRASC Visitante Um', null, null);
  if jsonb_array_length(r->'itens') <> 0 then raise exception 'T6e: só nome não deveria devolver nada: %', r; end if;
  r := pg_temp.mc_chk(v_ch, 'TESTE LVRASC Visitante Um', '16990009999', null);
  if jsonb_array_length(r->'itens') <> 0 then raise exception 'T6f: telefone errado não deveria devolver nada: %', r; end if;
  r := pg_temp.mc_chk(v_demo, 'TESTE LVRASC Visitante Um', '16990000002', null);
  if not r ? 'erro' then raise exception 'T6g: outra igreja deveria recusar: %', r; end if;
  perform pg_temp.mc_como(null); r := pg_temp.mc_chk(v_ch, 'TESTE LVRASC Visitante Um', '16990000002', null);
  if not r ? 'erro' then raise exception 'T6h: sem login deveria recusar'; end if;
  v_res := v_res || 'T6 ok; ';

  -- T7 REVERTER (corpo idêntico ao MEUS_CAD_1_reverter.sql)
@@REVERTER@@
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_list_people(uuid)'::regprocedure) <> v_md5_antes then
    raise exception 'T7: reverter não voltou o corpo original'; end if;
  if to_regprocedure('app.v39_checar_pessoa_cadastro(uuid,text,text,text)') is not null then raise exception 'T7: função nova não saiu'; end if;
  v_res := v_res || 'T7 ok';

  raise exception 'TESTE MEUS_CAD_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
'''

TESTE = TESTE.replace('@@APLICAR@@', APLICAR).replace('@@REVERTER@@', REVERTER)
open(os.path.join(AQUI, 'MEUS_CAD_1_teste_rollback.sql'), 'w', encoding='utf-8', newline='\n').write(TESTE)
print('ok', len(TESTE))
