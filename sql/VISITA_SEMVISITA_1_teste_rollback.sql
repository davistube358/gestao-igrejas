-- =====================================================================
-- VISITA_SEMVISITA_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- Roda o mesmo conteúdo do _aplicar e confere, na igreja Demo, com pessoas de teste:
--   T1 visitante sem visita não é candidato ao GC; com visita é
--   T2 v39_gc_route_pending encerra o pendente de quem não aceitou visita (cancelled, com motivo) e abre o de quem aceitou
--   T3 se passar a aceitar visita, volta a ser candidato
--   T4 duplicado pelo nome completo quando não há telefone nem nascimento; nome de 1 palavra não procura;
--      com telefone continua a regra antiga (nome + telefone)
--   T5 nenhum pendente de "sem visita" sobra na fila (supervisor/pastor)
-- =====================================================================
create or replace function pg_temp.vsv_troca(p_fn regprocedure, p_anc text[], p_new text[]) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position('VISITA_SEMVISITA_1' in d) > 0 then return p_fn::text || ': já tinha VISITA_SEMVISITA_1'; end if;
  for i in 1 .. array_length(p_anc, 1) loop
    n := (length(d) - length(replace(d, p_anc[i], ''))) / length(p_anc[i]);
    if n <> 1 then raise exception 'VISITA_SEMVISITA_1: âncora % de % encontrada % vez(es)', i, p_fn, n; end if;
    d := replace(d, p_anc[i], p_new[i]);
  end loop;
  execute d;
  return p_fn::text || ': ok';
end $tr$;

create or replace function pg_temp.vsv_aplicar() returns text language plpgsql as $vsv$
declare v_out text := ''; v_n int;
begin
  alter table app.person_gc_routing drop constraint if exists person_gc_routing_status_check;
  alter table app.person_gc_routing add constraint person_gc_routing_status_check
    check (status = any (array['pending', 'released', 'redirected', 'returned', 'rerouted', 'cancelled']));

  v_out := v_out || pg_temp.vsv_troca('private.v39_gc_route_candidates(uuid)'::regprocedure,
    array['/* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */'],
    array['/* VISITA_SEMVISITA_1: visitante da igreja que não aceitou visita não vai a GC nem ao Lar de Vida */' || chr(10) ||
          '       and not (cp.status = ''visiting'' and cp.accepts_home_visit is false)' || chr(10) ||
          '       /* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */']) || chr(10);

  v_out := v_out || pg_temp.vsv_troca('app.v39_gc_route_pending(uuid)'::regprocedure,
    array['for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x'],
    array['/* VISITA_SEMVISITA_1: visitante que não aceitou visita sai da fila (supervisor/pastor), com motivo */' || chr(10) ||
          '  update app.person_gc_routing r set status = ''cancelled'', decided_at = now(), decided_by = v_actor,' || chr(10) ||
          '         decision_note = ''Visitante não aceitou visita: não vai a GC (VISITA_SEMVISITA_1)''' || chr(10) ||
          '   where r.church_id = p_church_id and r.status = ''pending'' and r.queue in (''supervisor'', ''pastor'')' || chr(10) ||
          '     and exists (select 1 from app.church_people cp where cp.church_id = r.church_id and cp.person_id = r.person_id' || chr(10) ||
          '                  and cp.ended_at is null and cp.status = ''visiting'' and cp.accepts_home_visit is false);' || chr(10) ||
          '  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x']) || chr(10);

  v_out := v_out || pg_temp.vsv_troca('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure,
    array['if v_nome = '''' or (v_fone = '''' and v_nasc is null) then',
          'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc))',
          '''mesmoFone'', c.fone is not null, ''forte'', true)'],
    array['if v_nome = '''' or (v_fone = '''' and v_nasc is null and coalesce(array_length(v_tok, 1), 0) < 2) then   /* VISITA_SEMVISITA_1 */',
          'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc)' || chr(10) ||
          '            or (v_fone = '''' and v_nasc is null and private.v32_norm_name(p.full_name) = v_nome))   /* VISITA_SEMVISITA_1: sem telefone e sem nascimento, nome completo igual */',
          '''mesmoFone'', c.fone is not null, ''forte'', (v_fone <> '''' or v_nasc is not null))   /* VISITA_SEMVISITA_1: só pelo nome não bloqueia */']) || chr(10);

  update app.person_gc_routing r set status = 'cancelled', decided_at = now(),
         decision_note = 'Visitante não aceitou visita: não vai a GC (VISITA_SEMVISITA_1, aplicação)'
   where r.status = 'pending' and r.queue in ('supervisor', 'pastor')
     and exists (select 1 from app.church_people cp where cp.church_id = r.church_id and cp.person_id = r.person_id
                  and cp.ended_at is null and cp.status = 'visiting' and cp.accepts_home_visit is false);
  get diagnostics v_n = row_count;
  v_out := v_out || 'pendentes encerrados agora: ' || v_n;
  return v_out;
end $vsv$;

do $t$
declare
  c_church constant uuid := 'dec0de00-0000-4000-8000-000000000001';   -- igreja Demo
  c_diogo  constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do Diogo (master)
  v_a uuid; v_b uuid; v_res text; v_j jsonb; v_n int; v_log text := '';
begin
  v_res := pg_temp.vsv_aplicar();
  v_log := v_log || ' aplicar[' || replace(v_res, chr(10), ' | ') || ']';

  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);
  if app.current_user_account_id() is null then raise exception 'TESTE: usuário simulado não encontrado'; end if;

  insert into app.people (full_name, sex, status) values ('Teste Semvisita Alfa', 'Feminino', 'active') returning id into v_a;
  insert into app.people (full_name, sex, status) values ('Teste Comvisita Beta', 'Feminino', 'active') returning id into v_b;
  insert into app.church_people (church_id, person_id, status, started_at, accepts_home_visit, registration_origin, journey_stage)
  values (c_church, v_a, 'visiting', current_date, false, 'visita igreja', '1. Visitou'),
         (c_church, v_b, 'visiting', current_date, true,  'visita igreja', '1. Visitou');

  -- T1
  if exists (select 1 from private.v39_gc_route_candidates(c_church) x where x.person_id = v_a) then raise exception 'T1 FALHOU: sem visita ainda é candidato'; end if;
  if not exists (select 1 from private.v39_gc_route_candidates(c_church) x where x.person_id = v_b) then raise exception 'T1 FALHOU: com visita deixou de ser candidato'; end if;
  v_log := v_log || ' T1 ok';

  -- T2 (pendente antigo do "sem visita", como se tivesse sido aberto antes da regra)
  insert into app.person_gc_routing (church_id, person_id, queue, reason, created_by)
  values (c_church, v_a, 'supervisor', 'teste: aberto antes da regra', app.current_user_account_id());
  perform app.v39_gc_route_pending(c_church);
  if exists (select 1 from app.person_gc_routing where person_id = v_a and status = 'pending') then raise exception 'T2 FALHOU: pendente do sem visita continua'; end if;
  if not exists (select 1 from app.person_gc_routing where person_id = v_a and status = 'cancelled' and decision_note like '%VISITA_SEMVISITA_1%') then
    raise exception 'T2 FALHOU: pendente não foi encerrado com motivo'; end if;
  if not exists (select 1 from app.person_gc_routing where person_id = v_b and status = 'pending') then raise exception 'T2 FALHOU: quem aceitou visita não entrou na fila'; end if;
  v_log := v_log || ' T2 ok';

  -- T3
  update app.church_people set accepts_home_visit = true where church_id = c_church and person_id = v_a;
  if not exists (select 1 from private.v39_gc_route_candidates(c_church) x where x.person_id = v_a) then raise exception 'T3 FALHOU: passou a aceitar e não voltou a ser candidato'; end if;
  update app.church_people set accepts_home_visit = false where church_id = c_church and person_id = v_a;
  v_log := v_log || ' T3 ok';

  -- T4
  v_j := app.v39_checar_pessoa_cadastro(c_church, '  teste SEMVISITA alfa ', '', '');
  if jsonb_array_length(v_j->'itens') <> 1 or (v_j->'itens'->0->>'id')::uuid <> v_a then raise exception 'T4 FALHOU: nome completo sem telefone/nasc não achou (%)', v_j; end if;
  if (v_j->'itens'->0->>'forte')::boolean then raise exception 'T4 FALHOU: só pelo nome não pode bloquear (forte) (%)', v_j; end if;
  v_j := app.v39_checar_pessoa_cadastro(c_church, 'Alfa', '', '');
  if jsonb_array_length(v_j->'itens') <> 0 then raise exception 'T4 FALHOU: nome de 1 palavra procurou (%)', v_j; end if;
  v_j := app.v39_checar_pessoa_cadastro(c_church, 'Teste Semvisita Alfa', '16999990001', '');
  if jsonb_array_length(v_j->'itens') <> 0 then raise exception 'T4 FALHOU: com telefone diferente achou (regra antiga mudou) (%)', v_j; end if;
  v_j := app.v39_checar_pessoa_cadastro(c_church, 'Teste Outranome Alfa', '', '');
  if jsonb_array_length(v_j->'itens') <> 0 then raise exception 'T4 FALHOU: nome diferente achou (%)', v_j; end if;
  v_log := v_log || ' T4 ok';

  -- T5
  select count(*) into v_n from app.person_gc_routing r join app.church_people cp on cp.church_id = r.church_id and cp.person_id = r.person_id and cp.ended_at is null
   where r.status = 'pending' and r.queue in ('supervisor', 'pastor') and cp.status = 'visiting' and cp.accepts_home_visit is false;
  if v_n <> 0 then raise exception 'T5 FALHOU: % pendente(s) de sem visita', v_n; end if;
  v_log := v_log || ' T5 ok';

  raise exception 'TESTE VISITA_SEMVISITA_1 CONCLUIDO (nada foi gravado):%', v_log;
end $t$;
