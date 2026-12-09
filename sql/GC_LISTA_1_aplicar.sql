-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_LISTA_1 · APLICAR (Diogo, 08/12/2026)
-- Líder de GC não é "pessoa sem GC".
--
-- A ficha da pessoa (app.v39_person_legacy_base, usada por v39_list_people) só trazia gcId do vínculo de
-- PARTICIPANTE. Quem lidera um GC tem vínculo de LÍDER e por isso caía na aba "Sem GC" de Pessoas
-- (14 líderes na Viver em 08/12/2026).
--
-- Agora a ficha traz também gcLiderId: o GC ATIVO da igreja que a pessoa lidera (o mais recente, se forem vários).
-- gcId continua igual (só participante): chamada, Lar de Vida e listas do GC não mudam.
-- Só acrescenta uma chave no JSON (troca de texto conferida; se não achar o trecho, nada é alterado).
-- Nada é apagado. Rodar depois do GC_LISTA_1_teste_rollback.sql ter passado.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
-- GCLISTA1-BODY-START
do $p$
declare d text; v_old text := 'order by m.updated_at desc limit 1), ''''),'; n int;
begin
  d := pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure);
  if position('gcLiderId' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_LISTA_1: trecho do gcId não encontrado em v39_person_legacy_base (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_old || E'\n    ''gcLiderId'', coalesce((select ml.growth_group_id::text from app.growth_group_memberships ml   /* GC_LISTA_1 */\n'
    || E'                       join app.growth_groups gl on gl.id = ml.growth_group_id and gl.church_id = p_church_id and gl.status = ''active''\n'
    || E'                      where ml.person_id = p.id and ml.role_type = ''leader'' and ml.ended_at is null and ml.status = ''active''\n'
    || E'                      order by ml.started_at desc nulls last, ml.updated_at desc limit 1), ''''),');
  execute d;
end $p$;
notify pgrst, 'reload schema';
-- GCLISTA1-BODY-END
commit;
