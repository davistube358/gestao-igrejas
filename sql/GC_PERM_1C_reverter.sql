-- =====================================================================
-- GC_PERM_1C · REVERTER (só se precisar desfazer o GC_PERM_1C)
--   Volta as 3 funções e os textos como estavam antes do GC_PERM_1C.
-- =====================================================================
begin;
do $r$
begin
    if to_regclass('private.gc_perm1c_backup') is null then
      raise exception 'GC_PERM_1C REVERTER ABORTADO: GC_PERM_1C nao esta aplicado';
    end if;
    execute (select def from private.gc_perm1c_backup where fn = 'private.v39_gc_pode');
    execute (select def from private.gc_perm1c_backup where fn = 'app.v39_gc_member_access_get');
    execute (select def from private.gc_perm1c_backup where fn = 'app.v39_gc_member_access_set');
    update app.permissions p set name = (b.def::jsonb)->>'name', description = (b.def::jsonb)->>'description'
      from private.gc_perm1c_backup b where b.fn = 'perm:' || p.code;
    revoke all on function private.v39_gc_libera_acessos(uuid) from public, anon, authenticated;   -- fica sem uso (nada é apagado)
    alter table private.gc_perm1c_backup rename to gc_perm1c_backup_revertido;
end
$r$;
commit;
