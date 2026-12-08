-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_LISTA_1 · REVERTER
-- Tira a chave gcLiderId da ficha da pessoa (v39_person_legacy_base). O front sem gcLiderId volta a mostrar o
-- líder do GC na aba "Sem GC", como antes. Nada é apagado.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
do $p$
declare d text; i int; j int; v_ini text := E'\n    ''gcLiderId'', coalesce('; v_fim text := 'limit 1), ''''),';
begin
  d := pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure);
  i := position(v_ini in d);
  if i = 0 then raise notice 'v39_person_legacy_base já estava sem o GC_LISTA_1'; return; end if;
  j := position(v_fim in substr(d, i));
  execute substr(d, 1, i - 1) || substr(d, i + j - 1 + length(v_fim));
end $p$;
notify pgrst, 'reload schema';
commit;
