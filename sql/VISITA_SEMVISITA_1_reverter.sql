-- =====================================================================
-- VISITA_SEMVISITA_1 · REVERTER
-- Volta as 3 funções ao texto anterior (troca inversa das âncoras).
-- Mantém o status 'cancelled' na constraint e os encaminhamentos encerrados (nada é apagado; são histórico).
-- =====================================================================
create or replace function pg_temp.vsv_desfaz(p_fn regprocedure, p_new text[], p_old text[]) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position('VISITA_SEMVISITA_1' in d) = 0 then return p_fn::text || ': já estava sem VISITA_SEMVISITA_1'; end if;
  for i in 1 .. array_length(p_new, 1) loop
    n := (length(d) - length(replace(d, p_new[i], ''))) / length(p_new[i]);
    if n <> 1 then raise exception 'VISITA_SEMVISITA_1 reverter: trecho % de % encontrado % vez(es)', i, p_fn, n; end if;
    d := replace(d, p_new[i], p_old[i]);
  end loop;
  execute d;
  return p_fn::text || ': revertido';
end $tr$;

select pg_temp.vsv_desfaz('private.v39_gc_route_candidates(uuid)'::regprocedure,
  array['/* VISITA_SEMVISITA_1: visitante da igreja que não aceitou visita não vai a GC nem ao Lar de Vida */' || chr(10) ||
        '       and not (cp.status = ''visiting'' and cp.accepts_home_visit is false)' || chr(10) ||
        '       /* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */'],
  array['/* GC_VIS_1: cadastrado no GC fica com o GC enquanto não sair dele */'])
union all
select pg_temp.vsv_desfaz('app.v39_gc_route_pending(uuid)'::regprocedure,
  array['/* VISITA_SEMVISITA_1: visitante que não aceitou visita sai da fila (supervisor/pastor), com motivo */' || chr(10) ||
        '  update app.person_gc_routing r set status = ''cancelled'', decided_at = now(), decided_by = v_actor,' || chr(10) ||
        '         decision_note = ''Visitante não aceitou visita: não vai a GC (VISITA_SEMVISITA_1)''' || chr(10) ||
        '   where r.church_id = p_church_id and r.status = ''pending'' and r.queue in (''supervisor'', ''pastor'')' || chr(10) ||
        '     and exists (select 1 from app.church_people cp where cp.church_id = r.church_id and cp.person_id = r.person_id' || chr(10) ||
        '                  and cp.ended_at is null and cp.status = ''visiting'' and cp.accepts_home_visit is false);' || chr(10) ||
        '  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x'],
  array['for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x'])
union all
select pg_temp.vsv_desfaz('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure,
  array['if v_nome = '''' or (v_fone = '''' and v_nasc is null and coalesce(array_length(v_tok, 1), 0) < 2) then   /* VISITA_SEMVISITA_1 */',
        'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc)' || chr(10) ||
        '            or (v_fone = '''' and v_nasc is null and private.v32_norm_name(p.full_name) = v_nome))   /* VISITA_SEMVISITA_1: sem telefone e sem nascimento, nome completo igual */',
        '''mesmoFone'', c.fone is not null, ''forte'', (v_fone <> '''' or v_nasc is not null))   /* VISITA_SEMVISITA_1: só pelo nome não bloqueia */'],
  array['if v_nome = '''' or (v_fone = '''' and v_nasc is null) then',
        'and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc))',
        '''mesmoFone'', c.fone is not null, ''forte'', true)']);

notify pgrst, 'reload schema';
