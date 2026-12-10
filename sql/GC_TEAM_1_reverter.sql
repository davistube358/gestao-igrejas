-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_TEAM_1 · REVERTER
-- Tira de app.v39_set_gc_team a conferência "já está em outro GC" (volta ao texto de antes). Nada é apagado.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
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
  if position('GC_TEAM_1' in d) = 0 then raise notice 'v39_set_gc_team já estava sem o GC_TEAM_1'; return; end if;
  d := replace(d, v_new || v_old, v_old);
  d := replace(d, 'v_m record; v_u uuid; v_p uuid; v_outro_gc text; v_nome text;', 'v_m record; v_u uuid; v_p uuid;');
  if position('GC_TEAM_1' in d) > 0 then raise exception 'GC_TEAM_1 reverter: texto diferente do esperado. Nada foi alterado.'; end if;
  execute d;
end $p$;
notify pgrst, 'reload schema';
commit;
