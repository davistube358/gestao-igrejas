-- =====================================================================
-- ACESSO_MOD_1 · REVERTER (só se precisar desfazer o ACESSO_MOD_1)
--   Volta as 4 funções do GC como estavam; tabelas e histórico ficam; RPCs novas deixam de ser chamáveis.
-- =====================================================================
begin;
do $r$
begin
    if to_regclass('private.acesso_mod1_backup') is null then
      raise exception 'ACESSO_MOD_1 REVERTER ABORTADO: ACESSO_MOD_1 nao esta aplicado';
    end if;
    execute (select def from private.acesso_mod1_backup where fn = 'private.v39_gc_pode');
    execute (select def from private.acesso_mod1_backup where fn = 'private.v39_gc_libera_acessos');
    execute (select def from private.acesso_mod1_backup where fn = 'app.v39_gc_member_access_get');
    execute (select def from private.acesso_mod1_backup where fn = 'app.v39_gc_member_access_set');
    -- as tabelas e o histórico ficam (nada é apagado); as RPCs novas deixam de ser chamáveis
    revoke all on function app.v39_access_modules_get(uuid) from public, anon, authenticated;
    revoke all on function app.v39_level_module_set(uuid, text, text, boolean, text) from public, anon, authenticated;
    alter table private.acesso_mod1_backup rename to acesso_mod1_backup_revertido;
end
$r$;
commit;
