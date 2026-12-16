-- =====================================================================
-- VISITA_SEMVISITA_1 · APLICAR
-- Pedido do Diogo (16/12/2026), depois dos cadastros do culto de 13/12:
--   1) Visitante da igreja que NÃO aceitou visita não é direcionado a um GC (nem, por consequência, ao Lar de Vida).
--      - private.v39_gc_route_candidates ignora church_people com status 'visiting' e accepts_home_visit = false.
--      - app.v39_gc_route_pending encerra (status 'cancelled', com motivo) o encaminhamento pendente de quem está
--        nessa situação (supervisor/pastor; a fila do líder, CAD_UNICO_2, fica como está).
--      - Se a pessoa passar a aceitar visita (ficha editada para "Sim"), volta a ser candidata como antes.
--      - O registro dessa visita continua no cadastro e na presença do culto; o front mostra a lista
--        "Visitou, sem visita" (VISITA-SEMVISITA-1) para acompanhamento.
--   2) Checagem de duplicado no cadastro (app.v39_checar_pessoa_cadastro): quando o cadastro novo vem SEM telefone e
--      SEM data de nascimento, procura o mesmo nome completo (2 palavras ou mais, normalizado) na igreja.
--      Antes não procurava nada nesse caso (foi assim que a mesma pessoa entrou 2 vezes em 13/12).
-- DEPENDÊNCIA DATA: app.person_gc_routing.status ganha o valor 'cancelled' (constraint refeita). Nada é apagado.
-- Rodar ANTES o VISITA_SEMVISITA_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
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
  -- 0) novo status do encaminhamento
  alter table app.person_gc_routing drop constraint if exists person_gc_routing_status_check;
  alter table app.person_gc_routing add constraint person_gc_routing_status_check
    check (status = any (array['pending', 'released', 'redirected', 'returned', 'rerouted', 'cancelled']));

  -- 1) candidatos: sem visita não vai ao GC
  v_out := v_out || pg_temp.vsv_troca('private.v39_gc_route_candidates(uuid)'::regprocedure,
    array['/* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */'],
    array['/* VISITA_SEMVISITA_1: visitante da igreja que não aceitou visita não vai a GC nem ao Lar de Vida */' || chr(10) ||
          '       and not (cp.status = ''visiting'' and cp.accepts_home_visit is false)' || chr(10) ||
          '       /* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */']) || chr(10);

  -- 2) fila: encerra o pendente de quem não aceitou visita
  v_out := v_out || pg_temp.vsv_troca('app.v39_gc_route_pending(uuid)'::regprocedure,
    array['for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x'],
    array['/* VISITA_SEMVISITA_1: visitante que não aceitou visita sai da fila (supervisor/pastor), com motivo */' || chr(10) ||
          '  update app.person_gc_routing r set status = ''cancelled'', decided_at = now(), decided_by = v_actor,' || chr(10) ||
          '         decision_note = ''Visitante não aceitou visita: não vai a GC (VISITA_SEMVISITA_1)''' || chr(10) ||
          '   where r.church_id = p_church_id and r.status = ''pending'' and r.queue in (''supervisor'', ''pastor'')' || chr(10) ||
          '     and exists (select 1 from app.church_people cp where cp.church_id = r.church_id and cp.person_id = r.person_id' || chr(10) ||
          '                  and cp.ended_at is null and cp.status = ''visiting'' and cp.accepts_home_visit is false);' || chr(10) ||
          '  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x']) || chr(10);

  -- 3) duplicado só pelo nome completo quando não há telefone nem nascimento
  v_out := v_out || pg_temp.vsv_troca('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure,
    array['if v_nome = '''' or (v_fone = '''' and v_nasc is null) then',
          'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc))',
          '''mesmoFone'', c.fone is not null, ''forte'', true)'],
    array['if v_nome = '''' or (v_fone = '''' and v_nasc is null and coalesce(array_length(v_tok, 1), 0) < 2) then   /* VISITA_SEMVISITA_1 */',
          'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc)' || chr(10) ||
          '            or (v_fone = '''' and v_nasc is null and private.v32_norm_name(p.full_name) = v_nome))   /* VISITA_SEMVISITA_1: sem telefone e sem nascimento, nome completo igual */',
          '''mesmoFone'', c.fone is not null, ''forte'', (v_fone <> '''' or v_nasc is not null))   /* VISITA_SEMVISITA_1: só pelo nome não bloqueia */']) || chr(10);

  -- 4) encerra agora os pendentes que já estão nessa situação (todas as igrejas)
  update app.person_gc_routing r set status = 'cancelled', decided_at = now(),
         decision_note = 'Visitante não aceitou visita: não vai a GC (VISITA_SEMVISITA_1, aplicação)'
   where r.status = 'pending' and r.queue in ('supervisor', 'pastor')
     and exists (select 1 from app.church_people cp where cp.church_id = r.church_id and cp.person_id = r.person_id
                  and cp.ended_at is null and cp.status = 'visiting' and cp.accepts_home_visit is false);
  get diagnostics v_n = row_count;
  v_out := v_out || 'pendentes encerrados agora: ' || v_n;
  return v_out;
end $vsv$;

select pg_temp.vsv_aplicar() as resultado;
notify pgrst, 'reload schema';
