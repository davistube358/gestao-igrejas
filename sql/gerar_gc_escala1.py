"""Gera sql/GC_ESCALA_1_teste_rollback.sql, _aplicar.sql e _reverter.sql a partir de sql/GC_ESCALA_1_corpo.sql.tpl."""
import pathlib

aqui = pathlib.Path(__file__).parent
corpo = (aqui / "GC_ESCALA_1_corpo.sql.tpl").read_text(encoding="utf-8")

TESTE = r"""
do $t$
declare
  v_gc  constant uuid := 'd54fc841-f01a-4fe5-a712-a62e55b8c3df';   -- GC Jovens Centro (Igreja Demonstração 2Gather, fictícia)
  p_cam constant uuid := '9f1b3073-96a4-4f11-9fae-ed185237f189';   -- Camila Rocha (fictícia)
  p_raf constant uuid := '2f215b34-2804-4913-918d-55d2f3b43a07';   -- Rafael Santos (fictício)
  p_luc constant uuid := '799a48c2-cfe1-434c-8899-c31148781495';   -- Lucas Martins (fictício, líder)
  v_mt uuid; v_outra uuid; r jsonb; e jsonb; v_err text; v_msg text := ''; n int;
begin
  -- encontro de teste (some no rollback)
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, theme)
  select church_id, id, current_date + 60, '20:00', 'planned', 'TESTE GC_ESCALA_1' from app.growth_groups where id = v_gc
  returning id into v_mt;
  select cp.person_id into v_outra from app.church_people cp
   where cp.church_id <> (select church_id from app.growth_groups where id = v_gc) limit 1;

  -- 1. líder fictício (demo.lucas) grava escala e pregador
  perform set_config('request.jwt.claims', json_build_object('sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', true);
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam, 'pregador', p_luc, 'oracao', p_raf, 'dizimos', ''), 'Lucas Martins');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->>'pregador' <> 'Lucas Martins' or e->'escala'->>'louvor' <> p_cam::text or e->'escala'->>'pregador' <> p_luc::text
     or e->'escala'->>'oracao' <> p_raf::text or e->'escala' ? 'dizimos' then raise exception 'FALHOU gravar/ler: %', e; end if;
  v_msg := v_msg || 'lider grava e le; ';

  -- 2. troca o louvor e tira a oração: quem saiu fica CANCELADO com motivo (nada apagado)
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_raf, 'pregador', p_luc), 'Pr. Convidado');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> p_raf::text or e->'escala' ? 'oracao' or e->>'pregador' <> 'Pr. Convidado' then raise exception 'FALHOU troca: %', e; end if;
  execute 'reset role';
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt and status = 'cancelled' and cancellation_reason is not null;
  if n <> 2 then raise exception 'FALHOU historico: esperava 2 canceladas, achou %', n; end if;
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt;
  if n <> 4 then raise exception 'FALHOU historico: esperava 4 linhas no total, achou %', n; end if;
  execute 'set local role authenticated';
  v_msg := v_msg || 'troca cancela com motivo; ';

  -- 3. Camila volta ao louvor: reativa a linha cancelada (sem duplicar)
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam, 'pregador', p_luc), 'Lucas Martins');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> p_cam::text then raise exception 'FALHOU reativar: %', e; end if;
  v_msg := v_msg || 'reativa; ';

  -- 4. função inválida e pessoa de outra igreja: bloqueadas
  begin
    r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('faxina', p_cam), null);
    raise exception 'FALHOU funcao invalida aceita';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if v_outra is not null then
    begin
      r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', v_outra), null);
      raise exception 'FALHOU pessoa de outra igreja aceita';
    exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  end if;
  v_msg := v_msg || 'validacoes ok; ';

  -- 5. líder de OUTRO GC (demo.marcos): não grava a escala deste GC
  perform set_config('request.jwt.claims', json_build_object('sub', '7874f74a-4f32-4068-bce0-885c2020ee20', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '7874f74a-4f32-4068-bce0-885c2020ee20', true);
  begin
    r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_raf), null);
    raise exception 'FALHOU lider de outro GC gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outro GC bloqueado; ';

  -- 6. usuário de outra igreja: não lê nem grava
  perform set_config('request.jwt.claims', json_build_object('sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', true);
  begin
    r := app.v39_gc_escalas(v_gc);
    raise exception 'FALHOU outra igreja leu';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin
    r := app.v39_gc_escala_salvar(v_mt, '{}'::jsonb, null);
    raise exception 'FALHOU outra igreja gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outra igreja bloqueada; ';

  -- 7. a tabela continua fechada para acesso direto
  begin
    perform 1 from app.growth_group_meeting_assignments limit 1;
    v_msg := v_msg || 'AVISO: leitura direta liberada por RLS/grant existente; ';
  exception when insufficient_privilege then v_msg := v_msg || 'tabela segue fechada';
  end;

  execute 'reset role';
  raise exception 'TESTE GC_ESCALA_1 CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;
"""

(aqui / "GC_ESCALA_1_teste_rollback.sql").write_text(
    "-- GC_ESCALA_1 TESTE (rollback): cria coluna e funções, testa com usuários simulados e desfaz tudo no fim\n"
    "-- com a mensagem 'TESTE GC_ESCALA_1 CONCLUIDO (nada foi gravado)'. Rodar o arquivo inteiro de uma vez.\n"
    + corpo.replace("/*@FIM@*/", TESTE), encoding="utf-8")
(aqui / "GC_ESCALA_1_aplicar.sql").write_text(
    "-- GC_ESCALA_1 APLICAR: rodar só com aprovação do Diogo.\n" + corpo.replace("/*@FIM@*/\n", ""), encoding="utf-8")
(aqui / "GC_ESCALA_1_reverter.sql").write_text(
    "-- GC_ESCALA_1 REVERTER: remove só as funções. A coluna preacher_name e as linhas de escala gravadas FICAM (nada é apagado).\n"
    "drop function if exists app.v39_gc_escala_salvar(uuid, jsonb, text);\n"
    "drop function if exists app.v39_gc_escalas(uuid);\n"
    "drop function if exists private.v39_gc_funcao_tipo(text);\n", encoding="utf-8")
print("ok")
