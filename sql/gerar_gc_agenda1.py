"""Gera sql/GC_AGENDA_1_teste_rollback.sql e sql/GC_AGENDA_1_aplicar.sql a partir de sql/GC_AGENDA_1_corpo.sql.tpl."""
import pathlib

aqui = pathlib.Path(__file__).parent
corpo = (aqui / "GC_AGENDA_1_corpo.sql.tpl").read_text(encoding="utf-8")

TESTE = r"""
do $t$
declare
  v_ch  constant uuid := 'dec0de00-0000-4000-8000-000000000001';   -- Igreja Demonstração 2Gather (dados fictícios)
  r jsonb; v_err text; v_msg text := '';
begin
  -- 1. master (Diogo) na igreja demo: vê os 3 GCs com dia e horário
  perform set_config('request.jwt.claims', json_build_object('sub', '9c04ce1b-6107-469d-b9d5-16a67858ba1d', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '9c04ce1b-6107-469d-b9d5-16a67858ba1d', true);
  execute 'set local role authenticated';
  r := app.v39_gc_agendas(v_ch);
  if jsonb_array_length(r) <> 3 then raise exception 'FALHOU master: esperava 3 agendas, veio %', r; end if;
  if not exists (select 1 from jsonb_array_elements(r) e join app.growth_groups g on g.id = (e->>'gcId')::uuid
                  where g.name = 'GC Família Centro' and (e->>'diaSemana')::int = 3 and e->>'horario' = '20:00' and e->>'frequencia' = 'weekly') then
    raise exception 'FALHOU master: GC Família Centro sem quarta 20:00 semanal: %', r; end if;
  v_msg := v_msg || 'master ve 3; ';

  -- 2. líder fictício (demo.marcos): vê a agenda do próprio GC
  perform set_config('request.jwt.claims', json_build_object('sub', '7874f74a-4f32-4068-bce0-885c2020ee20', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '7874f74a-4f32-4068-bce0-885c2020ee20', true);
  r := app.v39_gc_agendas(v_ch);
  if not exists (select 1 from jsonb_array_elements(r) e join app.growth_groups g on g.id = (e->>'gcId')::uuid
                  where g.name = 'GC Homens Jardim' and (e->>'diaSemana')::int = 4) then
    raise exception 'FALHOU lider: sem a agenda do GC Homens Jardim: %', r; end if;
  v_msg := v_msg || 'lider ve ' || jsonb_array_length(r) || '; ';

  -- 3. usuário de outra igreja (sem acesso à demo): bloqueado
  perform set_config('request.jwt.claims', json_build_object('sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', true);
  begin
    r := app.v39_gc_agendas(v_ch);
    raise exception 'FALHOU outra igreja: devia bloquear e devolveu %', r;
  exception when others then
    v_err := sqlerrm;
    if v_err like 'FALHOU%' then raise; end if;
    if v_err not ilike '%permiss%' then raise exception 'FALHOU outra igreja: erro inesperado %', v_err; end if;
  end;
  v_msg := v_msg || 'outra igreja bloqueada; ';

  -- 4. a tabela continua fechada para leitura direta
  begin
    perform 1 from app.growth_group_schedules limit 1;
    raise exception 'FALHOU leitura direta: a tabela ficou aberta';
  exception when insufficient_privilege then v_msg := v_msg || 'tabela segue fechada; ';
  end;

  -- 5. sem igreja: bloqueado
  begin
    r := app.v39_gc_agendas(null);
    raise exception 'FALHOU nulo: devia bloquear';
  exception when others then
    if sqlerrm like 'FALHOU%' then raise; end if;
    v_msg := v_msg || 'igreja nula bloqueada';
  end;

  execute 'reset role';
  raise exception 'TESTE GC_AGENDA_1 CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;
"""

(aqui / "GC_AGENDA_1_teste_rollback.sql").write_text(
    "-- GC_AGENDA_1 TESTE (rollback): cria a função, testa com usuários simulados e desfaz tudo no fim\n"
    "-- com a mensagem 'TESTE GC_AGENDA_1 CONCLUIDO (nada foi gravado)'. Rodar o arquivo inteiro de uma vez.\n"
    + corpo.replace("/*@FIM@*/", TESTE), encoding="utf-8")
(aqui / "GC_AGENDA_1_aplicar.sql").write_text(
    "-- GC_AGENDA_1 APLICAR: rodar só com aprovação do Diogo.\n" + corpo.replace("/*@FIM@*/\n", ""), encoding="utf-8")
(aqui / "GC_AGENDA_1_reverter.sql").write_text(
    "-- GC_AGENDA_1 REVERTER: remove só a função de leitura (nenhum dado é tocado). O app volta a mostrar \"dia não definido\".\n"
    "drop function if exists app.v39_gc_agendas(uuid);\n", encoding="utf-8")
print("ok")
