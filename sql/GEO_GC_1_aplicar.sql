-- =====================================================================
-- GEO_GC_1 · APLICAR (rode só depois do GEO_GC_1_teste_rollback passar)
--   GC sugerido pela menor distância entre a casa e o GC, depois de filtrar por sexo e idade (jovens primeiro, como antes).
--   - Coordenada da casa e do GC: endereço no OpenStreetMap (o navegador busca; v39_geo_pendentes / v39_geo_salvar),
--     posição manual do GC, ou GPS das visitas do Lar de Vida (confirma o endereço ou 2 visitas em dias diferentes, 100 m).
--   - Sem coordenada: bairro, cidade e nome (regra antiga). Endereço alterado: a coordenada antiga sai.
--   - Encaminhamento pendente recalculado (histórico: o antigo fica como "rerouted"); devolvido pelo supervisor não muda.
--   Funções trocadas guardadas em private.geogc1_backup (GEO_GC_1_reverter volta como era).
--   Ordem de publicação: este SQL → front GEO-GC-1.
-- =====================================================================
begin;
do $a$
declare v_def text; v_a text; v_b text;
begin
  if to_regclass('private.geogc1_backup') is not null then
    raise exception 'GEO_GC_1 ABORTADO: ja aplicado (private.geogc1_backup existe)';
  end if;
  if to_regprocedure('private.v39_gc_route_pick(uuid, uuid)') is null or to_regprocedure('app.v39_lv_registrar_visita(uuid, uuid, jsonb)') is null
     or to_regprocedure('private.v39_lv_distancia_m(numeric, numeric, numeric, numeric)') is null then
    raise exception 'GEO_GC_1 ABORTADO: aplique ENCAMINHA_GC_1 e LV_VISITA_1/2 antes';
  end if;

  create table private.geogc1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.geogc1_backup from public, anon, authenticated;
  insert into private.geogc1_backup (fn, def) values
    ('private.v39_gc_route_pick(uuid, uuid)', pg_get_functiondef('private.v39_gc_route_pick(uuid, uuid)'::regprocedure)),
    ('app.v39_gc_routing_list(uuid)', pg_get_functiondef('app.v39_gc_routing_list(uuid)'::regprocedure)),
    ('app.v39_lv_registrar_visita(uuid, uuid, jsonb)', pg_get_functiondef('app.v39_lv_registrar_visita(uuid, uuid, jsonb)'::regprocedure)),
    ('app.edge_lv_geo_salvar(uuid, numeric, numeric, text)', pg_get_functiondef('app.edge_lv_geo_salvar(uuid, numeric, numeric, text)'::regprocedure));

  /* ---------- 1. estrutura ---------- */
  alter table app.person_addresses add column if not exists geocoded_at timestamptz;
  alter table app.growth_groups add column if not exists geocoding_source text, add column if not exists geocoded_at timestamptz;
  comment on column app.person_addresses.geocoded_at is 'GEO_GC_1: quando a coordenada (ou o "nao encontrado") foi gravada';
  comment on column app.growth_groups.geocoding_source is 'GEO_GC_1: origem da coordenada do GC (osm:endereco, osm:rua, osm:bairro, osm:nao_encontrado, manual)';
  comment on column app.growth_groups.geocoded_at is 'GEO_GC_1: quando a coordenada do GC foi gravada';

  -- pontos de GPS das visitas do Lar de Vida usados para achar a casa (so a posicao da casa; o aparelho nao e rastreado)
  create table app.person_address_gps_points (
    id uuid primary key default gen_random_uuid(),
    church_id uuid not null references app.churches(id),
    person_id uuid not null references app.people(id),
    address_id uuid not null references app.person_addresses(id),
    observed_on date not null,
    latitude numeric(10,7),
    longitude numeric(10,7),
    accuracy_m integer,
    status text not null default 'candidato' check (status in ('candidato', 'usado', 'descartado')),
    discarded_reason text,
    created_at timestamptz not null default now(),
    unique (address_id, observed_on)
  );
  create index person_address_gps_points_addr_idx on app.person_address_gps_points (address_id, status);
  alter table app.person_address_gps_points enable row level security;
  revoke all on app.person_address_gps_points from public, anon, authenticated;
  comment on table app.person_address_gps_points is 'GEO_GC_1: GPS das visitas do Lar de Vida na casa. Vira coordenada da casa quando confirma o endereco ou quando 2 visitas em dias diferentes concordam (100 m). Endereco alterado: pontos descartados e sem coordenada.';

  /* ---------- 2. apoio ---------- */
  create or replace function private.v39_geo_rank(p_fonte text) returns integer
  language sql immutable set search_path to 'pg_catalog' as $f$
    select case p_fonte when 'manual' then 6 when 'gps:visita' then 5 when 'osm:endereco' then 4 when 'osm:rua' then 3 when 'osm:bairro' then 2 else 0 end
  $f$;

  create or replace function private.v39_geo_fonte_txt(p_fonte text) returns text
  language sql immutable set search_path to 'pg_catalog' as $f$
    select case p_fonte when 'manual' then 'posição manual' when 'gps:visita' then 'pelo GPS da visita' when 'osm:endereco' then 'pelo endereço'
                        when 'osm:rua' then 'pela rua' when 'osm:bairro' then 'pelo bairro' else 'sem localização' end
  $f$;

  create or replace function private.v39_geo_km_txt(p_m integer) returns text
  language sql immutable set search_path to 'pg_catalog' as $f$
    select case when p_m is null then null when p_m < 1000 then p_m::text || ' m'
                else replace(to_char(round(p_m / 1000.0, 1), 'FM99990.0'), '.', ',') || ' km' end
  $f$;

  -- impressao digital do endereco: o navegador devolve a mesma chave; endereco mudou no meio do caminho -> resultado ignorado
  create or replace function private.v39_geo_chave(p_rua text, p_num text, p_bairro text, p_cidade text, p_cep text) returns text
  language sql immutable set search_path to 'pg_catalog' as $f$
    select md5(lower(concat_ws('|', btrim(coalesce(p_rua, '')), btrim(coalesce(p_num, '')), btrim(coalesce(p_bairro, '')),
                                    btrim(coalesce(p_cidade, '')), regexp_replace(coalesce(p_cep, ''), '\D', '', 'g'))))
  $f$;

  create or replace function private.v39_geo_tentar(p_lat numeric, p_fonte text, p_em timestamptz) returns boolean
  language sql stable set search_path to 'pg_catalog' as $f$
    select (p_lat is null and (p_fonte is null or (p_fonte = 'osm:nao_encontrado' and coalesce(p_em, '-infinity'::timestamptz) < now() - interval '7 days')))
        or (p_fonte = 'osm:bairro' and coalesce(p_em, '-infinity'::timestamptz) < now() - interval '7 days')
  $f$;

  /* ---------- 3. endereco alterado: coordenada antiga sai ---------- */
  create or replace function private.v39_geo_endereco_mudou() returns trigger
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if (new.street, new.street_number, new.district, new.city, new.postal_code, new.state_code)
       is distinct from (old.street, old.street_number, old.district, old.city, old.postal_code, old.state_code) then
      if (new.latitude, new.longitude) is not distinct from (old.latitude, old.longitude) then
        new.latitude := null; new.longitude := null; new.geocoding_source := null; new.geocoded_at := null;
      elsif new.geocoded_at is not distinct from old.geocoded_at then
        -- endereco e posicao mudaram juntos (ex.: "Localizacao no mapa" do GC): posicao informada pela pessoa
        new.geocoding_source := case when new.latitude is null or new.longitude is null then null else 'manual' end;
        new.geocoded_at := now();
      end if;
      if tg_table_name = 'person_addresses' then
        update app.person_address_gps_points set status = 'descartado', latitude = null, longitude = null, discarded_reason = 'endereço alterado'
         where address_id = new.id and status <> 'descartado';
      end if;
    elsif (new.latitude, new.longitude) is distinct from (old.latitude, old.longitude) and new.geocoded_at is not distinct from old.geocoded_at then
      -- coordenada escrita sem passar pelas rotinas do GEO_GC_1 (ex.: update_growth_group com latitude/longitude)
      new.geocoding_source := case when new.latitude is null or new.longitude is null then null else 'manual' end;
      new.geocoded_at := now();
    end if;
    return new;
  end $f$;
  create trigger trg_v39_geo_endereco_mudou before update on app.person_addresses for each row execute function private.v39_geo_endereco_mudou();
  create trigger trg_v39_geo_endereco_mudou before update on app.growth_groups for each row execute function private.v39_geo_endereco_mudou();

  /* ---------- 4. regra do GC: sexo e idade, depois a menor distancia casa x GC ---------- */
  create or replace function private.v39_gc_route_perfil(p_church_id uuid, p_person_id uuid)
  returns table(sexo text, idade integer, jovem boolean)
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_sexo text; v_idade int; v_jovem boolean;
  begin
    select private.v39_sexo(p.sex), case when p.birth_date is null then null else extract(year from age(current_date, p.birth_date))::int end
      into v_sexo, v_idade from app.people p where p.id = p_person_id;
    -- jovem: na faixa de algum GC de jovens ativo; sem GC de jovens, ate 25 anos (regra do ENCAMINHA_GC_1)
    if v_idade is null then v_jovem := false;
    elsif exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens') then
      v_jovem := exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens'
                          and (coalesce(x.age_range_min, x.age_range_max) is null and v_idade <= 25
                               or coalesce(x.age_range_min, x.age_range_max) is not null
                                  and (x.age_range_min is null or v_idade >= x.age_range_min) and (x.age_range_max is null or v_idade <= x.age_range_max)));
    else v_jovem := v_idade <= 25;
    end if;
    return query select coalesce(v_sexo, ''), v_idade, v_jovem;
  end $f$;

  -- GCs compativeis em ordem: jovens primeiro (regra existente); depois a menor distancia casa x GC; sem coordenada: bairro, cidade, nome
  create or replace function private.v39_gc_route_opcoes(p_church_id uuid, p_person_id uuid)
  returns table(gc_id uuid, sector_id uuid, ordem integer, dist_m integer, gc_fonte text, casa_fonte text, mesmo_bairro boolean)
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare pf record; v_bairro text; v_cidade text; v_lat numeric; v_lng numeric; v_src text;
  begin
    select * into pf from private.v39_gc_route_perfil(p_church_id, p_person_id);
    if pf.sexo = '' and not pf.jovem then return; end if;
    select lower(btrim(coalesce(a.district, ''))), private.v39_cidade_chave(a.city), a.latitude, a.longitude, a.geocoding_source
      into v_bairro, v_cidade, v_lat, v_lng, v_src
      from app.person_addresses a where a.person_id = p_person_id and (a.valid_until is null or a.valid_until > current_date)
     order by a.is_primary desc, a.created_at desc limit 1;
    v_bairro := coalesce(v_bairro, ''); v_cidade := coalesce(v_cidade, '');
    return query
    with c as (
      select x.id as gid, x.sector_id as sid, x.name as nome, x.geocoding_source as gsrc,
             (private.v39_gc_tipo(x.group_type) = 'Jovens') as ej,
             private.v39_lv_distancia_m(v_lat, v_lng, x.latitude::numeric, x.longitude::numeric) as m,
             (v_bairro <> '' and lower(btrim(coalesce(x.district, ''))) = v_bairro) as mb,
             (v_cidade <> '' and private.v39_cidade_chave(x.city) = v_cidade) as mc
        from app.growth_groups x
       where x.church_id = p_church_id and x.status = 'active'
         and (case private.v39_gc_tipo(x.group_type) when 'Homens' then pf.sexo = 'Masculino' and not pf.jovem
                                                     when 'Mulheres' then pf.sexo = 'Feminino' and not pf.jovem
                                                     when 'Jovens' then pf.jovem and (private.v39_sexo(x.audience) = '' or private.v39_sexo(x.audience) = pf.sexo)
                                                     else false end)
         and (x.age_range_min is null or (pf.idade is not null and pf.idade >= x.age_range_min))
         and (case when private.v39_gc_tipo(x.group_type) = 'Jovens' and x.age_range_min is null and x.age_range_max is null then pf.idade is not null and pf.idade <= 25
                   else x.age_range_max is null or (pf.idade is not null and pf.idade <= x.age_range_max) end)
    )
    select c.gid, c.sid, (row_number() over (order by c.ej desc, (c.m is null), c.m, c.mb desc, c.mc desc, c.nome))::int, c.m, c.gsrc, v_src, c.mb
      from c order by 3;
  end $f$;

  create or replace function private.v39_gc_route_pick(p_church_id uuid, p_person_id uuid)
  returns table(gc_id uuid, sup_person uuid, sup_ua uuid, fila text, motivo text)
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare pf record; o record; v_gc uuid; v_sector uuid; v_sp uuid; v_ua uuid; v_motivo text;
  begin
    select * into pf from private.v39_gc_route_perfil(p_church_id, p_person_id);
    if pf.sexo = '' and not pf.jovem then
      return query select null::uuid, null::uuid, null::uuid, 'pastor'::text, 'Sexo não informado: complete o cadastro'::text; return;
    end if;
    select * into o from private.v39_gc_route_opcoes(p_church_id, p_person_id) x order by x.ordem limit 1;
    if o.gc_id is null then
      return query select null::uuid, null::uuid, null::uuid, 'pastor'::text, 'Nenhum GC compatível (sexo e idade)'::text; return;
    end if;
    v_gc := o.gc_id; v_sector := o.sector_id;
    v_motivo := case when o.dist_m is not null then 'GC compatível mais próximo: ' || private.v39_geo_km_txt(o.dist_m) || ' (casa ' || private.v39_geo_fonte_txt(o.casa_fonte) || ')'
                     when o.casa_fonte is null or o.casa_fonte = 'osm:nao_encontrado' then 'GC compatível pelo bairro/cidade (casa sem localização)'
                     else 'GC compatível pelo bairro/cidade (GCs sem localização)' end;
    -- supervisor do setor do GC; na falta, o supervisor do GC
    select s.person_id into v_sp from app.growth_group_sector_supervisors s
     where s.sector_id = v_sector and (s.ended_at is null or s.ended_at > now()) order by s.started_at desc nulls last, s.created_at desc limit 1;
    if v_sp is null then
      select m.person_id into v_sp from app.growth_group_memberships m
       where m.growth_group_id = v_gc and m.role_type = 'supervisor' and m.status = 'active' order by m.started_at desc nulls last limit 1;
    end if;
    if v_sp is not null then
      select ua.id into v_ua from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
       where ua.person_id = v_sp and ua.status = 'active' and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       order by ua.created_at limit 1;
    end if;
    if v_ua is null then
      return query select v_gc, v_sp, null::uuid, 'pastor'::text, ('GC sugerido sem supervisor com acesso ao app · ' || v_motivo)::text; return;
    end if;
    return query select v_gc, v_sp, v_ua, 'supervisor'::text, v_motivo;
  end $f$;

  /* ---------- 5. recalcular o encaminhamento pendente (historico preservado) ---------- */
  create or replace function private.v39_gc_routing_recalc(p_church_id uuid, p_person_id uuid, p_actor uuid) returns boolean
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare r app.person_gc_routing; n record;
  begin
    select * into r from app.person_gc_routing where church_id = p_church_id and person_id = p_person_id and status = 'pending' for update;
    if r.id is null or r.reason like 'Devolvido por%' then return false; end if;   -- devolvido pelo supervisor: decisao do pastor, nao mexe
    if not exists (select 1 from private.v39_gc_route_candidates(p_church_id) x where x.person_id = p_person_id) then return false; end if;
    select * into n from private.v39_gc_route_pick(p_church_id, p_person_id);
    if n.gc_id is not distinct from r.suggested_growth_group_id and n.sup_ua is not distinct from r.supervisor_user_account_id and n.fila = r.queue then
      return false;
    end if;
    update app.person_gc_routing set status = 'rerouted', decided_at = now(), decided_by = p_actor,
           decision_note = left('Recalculado pela distância (GEO_GC_1): ' || n.motivo, 500)
     where id = r.id;
    perform private.v39_gc_route_open(p_church_id, p_person_id, coalesce(p_actor, r.created_by), 'Recalculado');
    return true;
  end $f$;

  create or replace function app.v39_gc_routing_recalcular(p_church_id uuid) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_actor uuid := app.current_user_account_id(); v_p uuid; v_n int := 0;
  begin
    if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    for v_p in select r.person_id from app.person_gc_routing r where r.church_id = p_church_id and r.status = 'pending' loop
      if private.v39_gc_routing_recalc(p_church_id, v_p, v_actor) then v_n := v_n + 1; end if;
    end loop;
    return jsonb_build_object('ok', true, 'recalculados', v_n);
  end $f$;

  /* ---------- 6. enderecos sem coordenada (o navegador consulta o OpenStreetMap) ---------- */
  create or replace function app.v39_geo_pendentes(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    return jsonb_build_object('ok', true, 'itens', coalesce((
      select jsonb_agg(u.item order by u.ord, u.oid)
        from (
          select * from (
            select 1 as ord, g.id::text as oid, jsonb_build_object('tipo', 'gc', 'id', g.id,
                     'chave', private.v39_geo_chave(g.street, g.street_number, g.district, g.city, g.postal_code),
                     'rua', coalesce(g.street, ''), 'numero', coalesce(g.street_number, ''), 'bairro', coalesce(g.district, ''),
                     'cidade', coalesce(g.city, ''), 'uf', coalesce(g.state_code, ''), 'cep', coalesce(g.postal_code, ''), 'fonte', g.geocoding_source) as item
              from app.growth_groups g
             where g.church_id = p_church_id and g.status = 'active' and private.v39_geo_tentar(g.latitude, g.geocoding_source, g.geocoded_at)
               and (btrim(coalesce(g.street, '')) <> '' or btrim(coalesce(g.district, '')) <> '')
            union all
            select case when exists (select 1 from app.person_gc_routing r where r.church_id = p_church_id and r.person_id = a.person_id and r.status = 'pending') then 2 else 3 end,
                   a.id::text, jsonb_build_object('tipo', 'pessoa', 'id', a.id,
                     'chave', private.v39_geo_chave(a.street, a.street_number, a.district, a.city, a.postal_code),
                     'rua', coalesce(a.street, ''), 'numero', coalesce(a.street_number, ''), 'bairro', coalesce(a.district, ''),
                     'cidade', coalesce(a.city, ''), 'uf', coalesce(a.state_code, ''), 'cep', coalesce(a.postal_code, ''), 'fonte', a.geocoding_source)
              from (select distinct on (pa.person_id) pa.*
                      from app.person_addresses pa
                      join (select x.person_id from private.v39_gc_route_candidates(p_church_id) x
                            union select r.person_id from app.person_gc_routing r where r.church_id = p_church_id and r.status = 'pending'
                            union select j.person_id from app.life_home_journeys j where j.church_id = p_church_id and j.status in ('in_progress', 'paused')) pp
                        on pp.person_id = pa.person_id
                      join app.people pe on pe.id = pa.person_id and pe.anonymized_at is null and pe.status is distinct from 'restricted'
                     where pa.valid_until is null
                     order by pa.person_id, pa.is_primary desc, pa.created_at desc) a
             where private.v39_geo_tentar(a.latitude, a.geocoding_source, a.geocoded_at)
               and (btrim(coalesce(a.street, '')) <> '' or btrim(coalesce(a.district, '')) <> '')
          ) t order by t.ord, t.oid limit 40
        ) u), '[]'::jsonb));
  end $f$;

  create or replace function app.v39_geo_salvar(p_church_id uuid, p_itens jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare v_actor uuid := app.current_user_account_id(); it jsonb; v_tipo text; v_id uuid; v_fonte text; v_lat numeric; v_lng numeric;
          a app.person_addresses%rowtype; g app.growth_groups%rowtype; v_cur_src text; v_cur_lat numeric;
          v_ok int := 0; v_ign int := 0; v_err int := 0; v_gc boolean := false; v_pessoas uuid[] := '{}'; v_p uuid; v_rec int := 0;
  begin
    if v_actor is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if jsonb_typeof(p_itens) is distinct from 'array' or jsonb_array_length(p_itens) > 60 then
      perform app.raise_domain_error('GEO_ITENS_INVALIDOS', 'Lista de coordenadas invalida');
    end if;
    for it in select e from jsonb_array_elements(p_itens) e loop
      begin
        v_tipo := it->>'tipo'; v_id := (it->>'id')::uuid; v_fonte := it->>'fonte';
        if v_fonte is null or v_fonte not in ('osm:endereco', 'osm:rua', 'osm:bairro', 'osm:nao_encontrado') then v_ign := v_ign + 1; continue; end if;
        if v_fonte = 'osm:nao_encontrado' then v_lat := null; v_lng := null;
        else
          v_lat := round((it->>'lat')::numeric, 7); v_lng := round((it->>'lng')::numeric, 7);
          -- so territorio brasileiro (aproximado): evita resultado de outro pais
          if v_lat is null or v_lng is null or v_lat not between -34 and 6 or v_lng not between -74.5 and -28 then v_ign := v_ign + 1; continue; end if;
        end if;
        if v_tipo = 'gc' then
          select * into g from app.growth_groups x where x.id = v_id and x.church_id = p_church_id for update;
          if g.id is null or private.v39_geo_chave(g.street, g.street_number, g.district, g.city, g.postal_code) is distinct from (it->>'chave') then
            v_ign := v_ign + 1; continue;
          end if;
          v_cur_src := g.geocoding_source; v_cur_lat := g.latitude;
        elsif v_tipo = 'pessoa' then
          select pa.* into a from app.person_addresses pa
           where pa.id = v_id and pa.valid_until is null
             and exists (select 1 from app.church_people cp where cp.person_id = pa.person_id and cp.church_id = p_church_id)
           for update;
          if a.id is null or private.v39_geo_chave(a.street, a.street_number, a.district, a.city, a.postal_code) is distinct from (it->>'chave') then
            v_ign := v_ign + 1; continue;
          end if;
          v_cur_src := a.geocoding_source; v_cur_lat := a.latitude;
        else
          v_ign := v_ign + 1; continue;
        end if;
        -- nunca piora: GPS da visita e posicao manual ficam; "nao encontrado" nao apaga coordenada existente
        if v_fonte = 'osm:nao_encontrado' then
          if v_cur_lat is not null then v_ign := v_ign + 1; continue; end if;
        elsif v_cur_lat is not null and private.v39_geo_rank(v_fonte) < private.v39_geo_rank(v_cur_src) then
          v_ign := v_ign + 1; continue;
        end if;
        if v_tipo = 'gc' then
          update app.growth_groups set latitude = v_lat, longitude = v_lng, geocoding_source = v_fonte, geocoded_at = clock_timestamp() where id = v_id;
          v_gc := true;
        else
          update app.person_addresses set latitude = v_lat, longitude = v_lng, geocoding_source = v_fonte, geocoded_at = clock_timestamp(), updated_by = v_actor where id = v_id;
          v_pessoas := v_pessoas || a.person_id;
        end if;
        v_ok := v_ok + 1;
      exception when others then v_err := v_err + 1;
      end;
    end loop;
    -- GC ganhou posicao: todos os pendentes da igreja podem mudar; senao, so as pessoas gravadas
    for v_p in select r.person_id from app.person_gc_routing r
                where r.church_id = p_church_id and r.status = 'pending' and (v_gc or r.person_id = any(v_pessoas)) loop
      if private.v39_gc_routing_recalc(p_church_id, v_p, v_actor) then v_rec := v_rec + 1; end if;
    end loop;
    return jsonb_build_object('ok', true, 'salvos', v_ok, 'ignorados', v_ign, 'erros', v_err, 'recalculados', v_rec);
  end $f$;

  /* ---------- 7. GPS da visita do Lar de Vida vira a posicao da casa ---------- */
  create or replace function private.v39_geo_gps_visita(p_church_id uuid, p_person_id uuid, p_lat numeric, p_lng numeric, p_acc integer,
                                                       p_dist integer, p_raio integer, p_rsrc text) returns text
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  declare a app.person_addresses%rowtype; v_hoje date := private.v39_lv_hoje(); v_par uuid; v_aceita boolean := false; v_lat numeric; v_lng numeric;
  begin
    if p_lat is null or p_lng is null or p_acc is null or p_acc > 50 then return 'impreciso'; end if;   -- precisao do GPS ate 50 m
    select * into a from app.person_addresses where person_id = p_person_id and valid_until is null order by is_primary desc, created_at desc limit 1 for update;
    if a.id is null then return 'sem_endereco'; end if;
    if exists (select 1 from app.person_address_gps_points where address_id = a.id and observed_on = v_hoje) then return 'ja_registrado'; end if;
    if p_rsrc in ('osm:endereco', 'osm:rua', 'gps:visita', 'manual') and p_dist is not null and p_raio is not null and p_dist <= p_raio then
      v_aceita := true;   -- o endereco confirma o ponto
    else
      -- sem referencia confiavel (ou longe dela): vale quando outra visita, em outro dia, marcou o mesmo lugar (ate 100 m)
      select pt.id into v_par from app.person_address_gps_points pt
       where pt.address_id = a.id and pt.status = 'candidato' and pt.observed_on <> v_hoje and pt.latitude is not null
         and private.v39_lv_distancia_m(pt.latitude, pt.longitude, p_lat, p_lng) <= 100
       order by pt.observed_on desc limit 1;
      v_aceita := v_par is not null;
    end if;
    insert into app.person_address_gps_points (church_id, person_id, address_id, observed_on, latitude, longitude, accuracy_m, status)
    values (p_church_id, p_person_id, a.id, v_hoje, round(p_lat, 7), round(p_lng, 7), p_acc, case when v_aceita then 'usado' else 'candidato' end);
    if not v_aceita then return 'candidato'; end if;
    if v_par is not null then update app.person_address_gps_points set status = 'usado' where id = v_par; end if;
    -- casa = media das ultimas 5 visitas confirmadas perto deste ponto (pontos fora de 100 m nao entram)
    select avg(s.latitude), avg(s.longitude) into v_lat, v_lng
      from (select pt.latitude, pt.longitude from app.person_address_gps_points pt
             where pt.address_id = a.id and pt.status = 'usado' and pt.latitude is not null
               and private.v39_lv_distancia_m(pt.latitude, pt.longitude, p_lat, p_lng) <= 100
             order by pt.observed_on desc limit 5) s;
    update app.person_addresses set latitude = round(v_lat, 7), longitude = round(v_lng, 7), geocoding_source = 'gps:visita', geocoded_at = clock_timestamp()
     where id = a.id;
    perform private.v39_gc_routing_recalc(p_church_id, p_person_id, app.current_user_account_id());
    return 'casa_atualizada';
  end $f$;

  -- visita: (A) centro do bairro nao serve de referencia para "fora do local"; (B) GPS da visita alimenta a posicao da casa
  v_def := pg_get_functiondef('app.v39_lv_registrar_visita(uuid, uuid, jsonb)'::regprocedure);
  v_a := 'pa.valid_until is null and pa.latitude is not null and pa.longitude is not null';
  v_b := 'if v_local = ''sem_referencia'' then v_raio := null; end if;';
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 then raise exception 'GEO_GC_1 ABORTADO: trecho A da v39_lv_registrar_visita mudou'; end if;
  if (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b) <> 1 then raise exception 'GEO_GC_1 ABORTADO: trecho B da v39_lv_registrar_visita mudou'; end if;
  if position('v_estava' in v_def) = 0 then raise exception 'GEO_GC_1 ABORTADO: v_estava nao existe na v39_lv_registrar_visita'; end if;
  v_def := replace(v_def, v_a, v_a || ' and coalesce(pa.geocoding_source, '''') <> ''osm:bairro''');
  v_def := replace(v_def, v_b, 'if coalesce(v_estava, '''') <> ''Não'' then perform private.v39_geo_gps_visita(p_church_id, p_person_id, v_lat, v_lng, v_acc, v_dist, v_raio, v_rsrc); end if; /* GEO_GC_1 */'
                                || chr(10) || '        ' || v_b);
  execute v_def;

  -- Edge "geoLV": pode melhorar coordenada pior (bairro) e grava geocoded_at
  create or replace function app.edge_lv_geo_salvar(p_address_id uuid, p_lat numeric, p_lng numeric, p_fonte text) returns boolean
  language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
  declare v_n integer;
  begin
    if p_fonte not in ('osm:endereco', 'osm:rua', 'osm:nao_encontrado') then return false; end if;
    if p_fonte <> 'osm:nao_encontrado' and (p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180) then return false; end if;
    update app.person_addresses set
           latitude = case when p_fonte = 'osm:nao_encontrado' then null else round(p_lat, 7) end,
           longitude = case when p_fonte = 'osm:nao_encontrado' then null else round(p_lng, 7) end,
           geocoding_source = p_fonte, geocoded_at = clock_timestamp(), updated_at = now()
     where id = p_address_id and valid_until is null
       and (case when p_fonte = 'osm:nao_encontrado' then latitude is null
                 else latitude is null or private.v39_geo_rank(geocoding_source) < private.v39_geo_rank(p_fonte) end);
    get diagnostics v_n = row_count;
    return v_n = 1;
  end $f$;

  /* ---------- 8. lista do encaminhamento com as distancias do banco (a tela mostra o mesmo calculo) ---------- */
  create or replace function app.v39_gc_routing_list(p_church_id uuid) returns jsonb
  language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  begin
    if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    return coalesce((select jsonb_object_agg(r.person_id, jsonb_build_object(
              'gcSugeridoId', r.suggested_growth_group_id,
              'supRespId', case when r.queue = 'pastor' then '__pastor__' else r.supervisor_user_account_id::text end,
              'supRespNome', case when r.queue = 'pastor' then 'Pastor' else coalesce(sp.preferred_name, sp.full_name) end,
              'filaMotivo', r.reason, 'desde', r.created_at,
              'casaFonte', (select pa.geocoding_source from app.person_addresses pa where pa.person_id = r.person_id and pa.valid_until is null
                             order by pa.is_primary desc, pa.created_at desc limit 1),
              'opcoes', (select coalesce(jsonb_agg(jsonb_build_object('gcId', o.gc_id, 'm', o.dist_m, 'gcFonte', o.gc_fonte) order by o.ordem), '[]'::jsonb)
                           from private.v39_gc_route_opcoes(p_church_id, r.person_id) o)))
       from app.person_gc_routing r left join app.people sp on sp.id = r.supervisor_person_id
      where r.church_id = p_church_id and r.status = 'pending'), '{}'::jsonb);
  end $f$;

  /* ---------- 9. permissoes ---------- */
  revoke all on function private.v39_geo_rank(text), private.v39_geo_fonte_txt(text), private.v39_geo_km_txt(integer),
    private.v39_geo_chave(text, text, text, text, text), private.v39_geo_tentar(numeric, text, timestamptz), private.v39_geo_endereco_mudou(),
    private.v39_gc_route_perfil(uuid, uuid), private.v39_gc_route_opcoes(uuid, uuid), private.v39_gc_routing_recalc(uuid, uuid, uuid),
    private.v39_geo_gps_visita(uuid, uuid, numeric, numeric, integer, integer, integer, text)
    from public, anon, authenticated;
  revoke all on function app.v39_geo_pendentes(uuid), app.v39_geo_salvar(uuid, jsonb), app.v39_gc_routing_recalcular(uuid) from public, anon;
  grant execute on function app.v39_geo_pendentes(uuid), app.v39_geo_salvar(uuid, jsonb), app.v39_gc_routing_recalcular(uuid) to authenticated;
end
$a$;
commit;
