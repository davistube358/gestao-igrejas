-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_TEAM_1 · APLICAR (Diogo, 09/12/2026)
-- Ninguém entra como participante de um GC se já está em OUTRO GC ativo da igreja (como participante ou líder).
--
-- A tela Editar GC (GC-DISC-2) já esconde quem está em outro GC. Agora o banco também recusa, para valer em
-- qualquer caminho que use app.v39_set_gc_team (a gravação da liderança/discípulos do GC).
--
-- Só muda a inclusão de participante NOVO em app.v39_set_gc_team: antes de incluir, confere se a pessoa tem vínculo
-- ativo (participante ou líder) em outro GC ativo da mesma igreja. Se tiver, nada da chamada é gravado e o erro
-- GC_PERSON_IN_OTHER_GC sai com o nome da pessoa e do outro GC (detail). Quem já está no GC continua; retirar e trocar
-- o líder seguem iguais. As permissões continuam na app.set_growth_group_membership (sem mudança).
-- Troca de texto conferida (se o trecho não for achado uma vez, nada é alterado). Nada é apagado.
-- Rodar depois do GC_TEAM_1_teste_rollback.sql ter passado.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
-- GCTEAM1-BODY-START
do $p$
declare d text; n int;
  v_old text := 'perform app.set_growth_group_membership(p_gc_id, v_p, ''participant'', ''active'', ''Discipulo incluido no GC pelo app'');';
  v_new text := '/* GC_TEAM_1: participante novo nao pode estar em outro GC ativo da igreja */
      select og.name, op.full_name into v_outro_gc, v_nome
        from app.growth_group_memberships o
        join app.growth_groups og on og.id = o.growth_group_id and og.church_id = p_church_id and og.status = ''active''
        join app.people op on op.id = o.person_id
       where o.person_id = v_p and o.growth_group_id <> p_gc_id and o.role_type in (''participant'', ''leader'')
         and o.ended_at is null and o.status = ''active''
       order by (o.role_type = ''leader'') desc limit 1;
      if v_outro_gc is not null then
        perform app.raise_domain_error(''GC_PERSON_IN_OTHER_GC'', ''Pessoa ja esta em outro GC'', jsonb_build_object(''nome'', v_nome, ''gc'', v_outro_gc));
      end if;
      ';
begin
  d := pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure);
  if position('GC_TEAM_1' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_TEAM_1: inclusão de participante não encontrada em v39_set_gc_team (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_new || v_old);
  -- variáveis novas no declare
  n := (length(d) - length(replace(d, 'v_m record; v_u uuid; v_p uuid;', ''))) / length('v_m record; v_u uuid; v_p uuid;');
  if n <> 1 then raise exception 'GC_TEAM_1: declare de v39_set_gc_team diferente do esperado (achou %). Nada foi alterado.', n; end if;
  d := replace(d, 'v_m record; v_u uuid; v_p uuid;', 'v_m record; v_u uuid; v_p uuid; v_outro_gc text; v_nome text;');
  execute d;
end $p$;
notify pgrst, 'reload schema';
-- GCTEAM1-BODY-END
commit;
