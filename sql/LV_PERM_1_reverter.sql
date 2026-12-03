-- LV_PERM_1_reverter (03/12/2026): desfaz a LV_PERM_1.
-- Volta private.v39_list_life_home__d5raw para a cópia guardada em private.lvperm1_backup e tira a regra private.v39_lv_pode_ver.
-- Atenção: depois de reverter, todos com acesso à igreja voltam a receber todas as casas do Lar de Vida.

begin;

do $r$
declare v_def text;
begin
  if to_regclass('private.lvperm1_backup') is null then raise exception 'LV_PERM_1 não está aplicado'; end if;
  select def into v_def from private.lvperm1_backup where fname = 'private.v39_list_life_home__d5raw(uuid)';
  if v_def is null then raise exception 'LV_PERM_1_reverter: cópia não encontrada'; end if;
  execute v_def;                                                -- a leitura volta como era (antes de tirar a regra que ela usa)
  drop function private.v39_lv_pode_ver(uuid, uuid);
  drop table private.lvperm1_backup;
end $r$;

commit;

-- VERIFICACAO (tudo deve dar true)
select to_regprocedure('private.v39_lv_pode_ver(uuid,uuid)') is null as regra_removida,
       pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure) not like '%v39_lv_pode_ver%' as leitura_como_antes,
       to_regclass('private.lvperm1_backup') is null as copia_removida;
