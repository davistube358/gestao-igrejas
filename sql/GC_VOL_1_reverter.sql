-- GC_VOL_1 — REVERTER
-- Voluntario com o GC liberado pelo master (ACESSO_MOD_1) passa a ver o GC no app:
--   app.v39_my_gc_liberados(church) diz quais GCs a pessoa pode ver;
--   app.v39_list_people devolve, para quem esta so no nivel Voluntario, apenas as pessoas desses GCs (sem dados do Instituto).
-- Perfis que ja listavam pessoas (master, pastor, supervisor, lider, discipulo): sem mudanca.
do $r$
begin
    if to_regclass('private.gc_vol1_backup') is null then
      raise exception 'GC_VOL_1 REVERTER ABORTADO: GC_VOL_1 nao esta aplicado';
    end if;
    execute (select def from private.gc_vol1_backup where fn = 'app.v39_list_people');
    revoke all on function app.v39_my_gc_liberados(uuid) from public, anon, authenticated;
    alter table private.gc_vol1_backup rename to gc_vol1_backup_revertido;
end $r$;
