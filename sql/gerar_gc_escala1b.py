"""Gera sql/GC_ESCALA_1B_teste_rollback.sql, _aplicar.sql e _reverter.sql a partir de sql/GC_ESCALA_1B_corpo.sql.tpl."""
import pathlib

aqui = pathlib.Path(__file__).parent
corpo = (aqui / "GC_ESCALA_1B_corpo.sql.tpl").read_text(encoding="utf-8")

TESTE = r"""
do $t$
declare
  v_gc  constant uuid := 'd54fc841-f01a-4fe5-a712-a62e55b8c3df';   -- GC Jovens Centro (Igreja Demonstração 2Gather, fictícia)
  c_cam constant uuid := '996922c5-73d5-41ed-a76e-70792ec03898';   -- conta demo.camila (fictícia)
  c_raf constant uuid := '3606ef39-14e5-47a6-8059-f6c73dbda230';   -- conta demo.rafael (fictícia)
  c_luc constant uuid := '053010ff-a9ad-4969-8867-730601ed155d';   -- conta demo.lucas (fictícia, líder)
  p_cam constant uuid := '9f1b3073-96a4-4f11-9fae-ed185237f189';   -- pessoa Camila
  v_mt uuid; v_fora uuid; r jsonb; e jsonb; v_msg text := ''; n int;
begin
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'growth_group_meetings' and column_name = 'preacher_name') then
    raise exception 'FALHOU: preacher_name ainda existe'; end if;
  if exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'app' and p.proname = 'v39_gc_escala_salvar' and p.pronargs = 3) then
    raise exception 'FALHOU: versão de 3 parâmetros ainda existe'; end if;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, theme)
  select church_id, id, current_date + 60, '20:00', 'planned', 'TESTE GC_ESCALA_1B' from app.growth_groups where id = v_gc
  returning id into v_mt;
  -- conta ativa SEM acesso à igreja demo
  select ua.id into v_fora from app.user_accounts ua where ua.status = 'active' and ua.person_id is not null
     and not exists (select 1 from app.church_user_access c where c.user_account_id = ua.id and c.church_id = 'dec0de00-0000-4000-8000-000000000001') limit 1;

  -- 1. líder (demo.lucas) grava com IDs de CONTA, como o app faz; a leitura devolve as contas
  perform set_config('request.jwt.claims', json_build_object('sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', true);
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_cam, 'pregador', c_luc, 'oracao', c_raf, 'dizimos', ''));
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> c_cam::text or e->'escala'->>'pregador' <> c_luc::text or e->'escala'->>'oracao' <> c_raf::text
     or e->'escala' ? 'dizimos' then raise exception 'FALHOU gravar/ler com conta: %', e; end if;
  v_msg := v_msg || 'conta grava e volta; ';

  -- 2. troca e retirada: quem saiu fica cancelado com motivo
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_raf, 'pregador', c_luc));
  execute 'reset role';
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt and status = 'cancelled' and cancellation_reason is not null;
  if n <> 2 then raise exception 'FALHOU historico: esperava 2 canceladas, achou %', n; end if;
  if not exists (select 1 from app.growth_group_meeting_assignments where meeting_id = v_mt and person_id = p_cam and status = 'cancelled') then
    raise exception 'FALHOU: grava a PESSOA da conta'; end if;
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_cam, 'pregador', c_luc));
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> c_cam::text or e->'escala' ? 'oracao' then raise exception 'FALHOU reativar: %', e; end if;
  v_msg := v_msg || 'troca cancela e reativa; ';

  -- 3. recusas: função inválida, ID de pessoa (não é conta), conta sem acesso à igreja
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('faxina', c_cam)); raise exception 'FALHOU funcao invalida aceita';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam)); raise exception 'FALHOU id de pessoa aceito';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if v_fora is not null then
    begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', v_fora)); raise exception 'FALHOU conta sem acesso aceita';
    exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  end if;
  v_msg := v_msg || 'recusas ok; ';

  -- 4. líder de outro GC e usuário de outra igreja: bloqueados
  perform set_config('request.jwt.claims', json_build_object('sub', '7874f74a-4f32-4068-bce0-885c2020ee20', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '7874f74a-4f32-4068-bce0-885c2020ee20', true);
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_raf)); raise exception 'FALHOU lider de outro GC gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', true);
  begin r := app.v39_gc_escalas(v_gc); raise exception 'FALHOU outra igreja leu';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin r := app.v39_gc_escala_salvar(v_mt, '{}'::jsonb); raise exception 'FALHOU outra igreja gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outro GC e outra igreja bloqueados; ';

  begin perform 1 from app.growth_group_meeting_assignments limit 1; v_msg := v_msg || 'AVISO tabela aberta';
  exception when insufficient_privilege then v_msg := v_msg || 'tabela segue fechada'; end;

  execute 'reset role';
  raise exception 'TESTE GC_ESCALA_1B CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;
"""

(aqui / "GC_ESCALA_1B_teste_rollback.sql").write_text(
    "-- GC_ESCALA_1B TESTE (rollback): aplica o acerto, testa com usuários simulados e desfaz tudo no fim\n"
    "-- com a mensagem 'TESTE GC_ESCALA_1B CONCLUIDO (nada foi gravado)'. Rodar o arquivo inteiro de uma vez.\n"
    + corpo.replace("/*@FIM@*/", TESTE), encoding="utf-8")
(aqui / "GC_ESCALA_1B_aplicar.sql").write_text(
    "-- GC_ESCALA_1B APLICAR: rodar só com aprovação do Diogo.\n" + corpo.replace("/*@FIM@*/\n", ""), encoding="utf-8")
(aqui / "GC_ESCALA_1B_reverter.sql").write_text(
    "-- GC_ESCALA_1B REVERTER: remove só as funções de escala (as linhas de escala gravadas FICAM; nada é apagado).\n"
    "drop function if exists app.v39_gc_escala_salvar(uuid, jsonb);\n"
    "drop function if exists app.v39_gc_escalas(uuid);\n", encoding="utf-8")
print("ok")
