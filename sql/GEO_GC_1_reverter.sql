-- =====================================================================
-- GEO_GC_1 · REVERTER (volta as funções como eram; dados e colunas novas ficam guardados)
-- =====================================================================
begin;
do $r$
declare r record;
begin
  if to_regclass('private.geogc1_backup') is null then
    raise exception 'GEO_GC_1 REVERTER ABORTADO: GEO_GC_1 nao esta aplicado';
  end if;
  for r in select fn, def from private.geogc1_backup loop
    execute r.def;
  end loop;
  drop trigger if exists trg_v39_geo_endereco_mudou on app.person_addresses;
  drop trigger if exists trg_v39_geo_endereco_mudou on app.growth_groups;
  drop function if exists app.v39_geo_pendentes(uuid);
  drop function if exists app.v39_geo_salvar(uuid, jsonb);
  drop function if exists app.v39_gc_routing_recalcular(uuid);
  drop function if exists private.v39_geo_gps_visita(uuid, uuid, numeric, numeric, integer, integer, integer, text);
  drop function if exists private.v39_gc_routing_recalc(uuid, uuid, uuid);
  drop function if exists private.v39_gc_route_opcoes(uuid, uuid);
  drop function if exists private.v39_gc_route_perfil(uuid, uuid);
  drop function if exists private.v39_geo_endereco_mudou();
  drop function if exists private.v39_geo_tentar(numeric, text, timestamptz);
  drop function if exists private.v39_geo_chave(text, text, text, text, text);
  drop function if exists private.v39_geo_km_txt(integer);
  drop function if exists private.v39_geo_fonte_txt(text);
  -- private.v39_geo_rank fica: nao ha outra dependencia, mas e inofensiva; removida para voltar como era
  drop function if exists private.v39_geo_rank(text);
  -- dados mantidos (nada e apagado): app.person_address_gps_points, colunas geocoded_at/geocoding_source e as coordenadas gravadas
  alter table private.geogc1_backup rename to geogc1_backup_revertido;
end
$r$;
commit;
