-- GC_VOL_1 — TESTE COM ROLLBACK (nada e gravado; termina sempre em erro: espere "TESTE GC_VOL_1 CONCLUIDO")
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_davi text := '724283c0-dce4-486a-a65b-bc088ed3f076';
  v_vol text := '92f79bd6-20bd-401d-af06-826e62dcd843'; v_vol_p uuid := '8d67cc66-b770-415e-973e-2b3c29f1db94';
  v_vol2 text := 'a34d6269-c741-4dfc-bbe3-a1281daa5bd8';
  v_r text; v_res text := ''; v_d1 text; v_n int; v_membros int;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  v_d1 := pg_get_functiondef('app.v39_list_people(uuid)'::regprocedure);
  select count(distinct cp.person_id) into v_membros from app.church_people cp
   where cp.church_id = v_ch and cp.status <> 'closed'
     and not exists (select 1 from app.people rp where rp.id = cp.person_id and rp.status = 'restricted')
     and exists (select 1 from app.growth_group_memberships gm where gm.person_id = cp.person_id and gm.growth_group_id = v_gc and gm.ended_at is null and gm.status = 'active');

  -- garante a liberacao de 'Ver o GC' para o voluntario (como o master faz na ficha)
  v_r := pg_temp.g_como('9c04ce1b-6107-469d-b9d5-16a67858ba1d', format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_vol_p, 'gcs.view', 'liberar', 'teste GC_VOL_1'));
  if v_r like 'X:%' then raise exception 'FALHOU V0 (master libera): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_list_people(%L::uuid)::text', v_ch));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU V0 (antes: voluntario recusado): %', left(v_r, 60); end if;
  v_res := v_res || 'V0 antes recusado; ';

  begin
    if to_regclass('private.gc_vol1_backup') is not null then
      raise exception 'GC_VOL_1 ABORTADO: ja aplicado (private.gc_vol1_backup existe)';
    end if;
    if to_regclass('private.acesso_mod1_backup') is null then
      raise exception 'GC_VOL_1 ABORTADO: aplique o ACESSO_MOD_1 antes';
    end if;
    create table private.gc_vol1_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.gc_vol1_backup from public, anon, authenticated;
    insert into private.gc_vol1_backup (fn, def) values
      ('app.v39_list_people', pg_get_functiondef('app.v39_list_people(uuid)'::regprocedure));

    -- GCs que a pessoa logada participa e pode ver (regra unica private.v39_gc_pode: nivel, padrao do GC e liberacao do master)
    create or replace function app.v39_my_gc_liberados(p_church_id uuid)
    returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_pid uuid;
    begin
      if app.current_user_account_id() is null or p_church_id is null or not private.has_active_church_access(p_church_id) then
        return '[]'::jsonb;
      end if;
      select ua.person_id into v_pid from app.user_accounts ua where ua.id = app.current_user_account_id();
      if v_pid is null then return '[]'::jsonb; end if;
      return coalesce((select jsonb_agg(distinct gm.growth_group_id)
                         from app.growth_group_memberships gm
                         join app.growth_groups g on g.id = gm.growth_group_id and g.church_id = p_church_id
                        where gm.person_id = v_pid and gm.ended_at is null and gm.status = 'active'
                          and private.v39_gc_pode(gm.growth_group_id, 'gcs.view')), '[]'::jsonb);
    end $f$;
    revoke all on function app.v39_my_gc_liberados(uuid) from public, anon;
    grant execute on function app.v39_my_gc_liberados(uuid) to authenticated;

    -- Lista de pessoas: perfis de antes iguais; quem esta so no nivel Voluntario com GC liberado recebe so as pessoas desses GCs
    create or replace function app.v39_list_people(p_church_id uuid)
     returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_map jsonb := '{}'::jsonb; v_l jsonb; v_gcs uuid[];
    begin
      if app.current_user_account_id() is null then
        perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
      end if;
      if not private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor','leader','disciple']) then
        -- GC_VOL_1: Voluntario com o GC liberado pelo master ve so as pessoas dos GCs liberados (sem dados do Instituto)
        select array_agg(x::uuid) into v_gcs from jsonb_array_elements_text(app.v39_my_gc_liberados(p_church_id)) x;
        if v_gcs is null then
          perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
        end if;
        return coalesce((select jsonb_agg(app.v39_person_legacy(p_church_id, cp.person_id) || jsonb_build_object('instAtividades', '[]'::jsonb))
                           from app.church_people cp
                          where cp.church_id = p_church_id and cp.status <> 'closed'
                            and not exists (select 1 from app.people rp where rp.id = cp.person_id and rp.status = 'restricted')
                            and exists (select 1 from app.growth_group_memberships gm where gm.person_id = cp.person_id
                                          and gm.growth_group_id = any (v_gcs) and gm.ended_at is null and gm.status = 'active')), '[]'::jsonb);
      end if;
      -- INST-4: auxílios do Instituto por pessoa (código). Sem acesso ao Instituto: lista vazia, sem erro.
      begin
        v_l := app.v39_inst_people(p_church_id => p_church_id, p_filtro => 'todos');
        select coalesce(jsonb_object_agg(k, a), '{}'::jsonb) into v_map from (
          select distinct on (ltrim(x->>'codigo', '0')) ltrim(x->>'codigo', '0') k, coalesce(x->'atividades', '[]'::jsonb) a
            from jsonb_array_elements(coalesce(v_l->'pessoas', '[]'::jsonb)) x
           where coalesce(x->>'codigo', '') <> '') t;
      exception when others then v_map := '{}'::jsonb;
      end;
      -- B63_5 (QA63R-01): pessoa restringida ou anonimizada (people.status 'restricted') fica fora da lista
      --   geral de TODOS os perfis. Prontuario/receitas seguem pelas RPCs do Instituto/Farmacia (guarda legal).
      return coalesce((select jsonb_agg(l || jsonb_build_object('instAtividades', coalesce(v_map->ltrim(l->>'codigo', '0'), '[]'::jsonb)))
                         from (select app.v39_person_legacy(p_church_id, cp.person_id) l
                                 from app.church_people cp
                                where cp.church_id = p_church_id and cp.status <> 'closed'
                                  and not exists (select 1 from app.people rp where rp.id = cp.person_id and rp.status = 'restricted')) s), '[]'::jsonb);
    end;
    $f$;
  end;

  v_r := pg_temp.g_como(v_davi, format('select jsonb_array_length(app.v39_list_people(%L::uuid))::text', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU V1 (Davi lista): %', v_r; end if;
  v_n := v_r::int;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_my_gc_liberados(%L::uuid) @> %L::jsonb', v_ch, json_build_array(v_gc)::text));
  if v_r <> 'true' then raise exception 'FALHOU V1 (GC liberado do voluntario): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select jsonb_array_length(app.v39_list_people(%L::uuid))::text', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU V1 (voluntario liberado lista): %', v_r; end if;
  if v_r::int <> v_membros then raise exception 'FALHOU V1 (so as pessoas do GC: % de %)', v_r, v_membros; end if;
  v_r := pg_temp.g_como(v_vol, format('select (select count(*) from jsonb_array_elements(app.v39_list_people(%L::uuid)) x where jsonb_array_length(x->''instAtividades'') > 0)::text', v_ch));
  if v_r <> '0' then raise exception 'FALHOU V1 (sem dados do Instituto): %', v_r; end if;
  v_r := pg_temp.g_como(v_davi, format('select jsonb_array_length(app.v39_list_people(%L::uuid))::text', v_ch));
  if v_r::int <> v_n then raise exception 'FALHOU V1 (Davi igual): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol2, format('select app.v39_my_gc_liberados(%L::uuid)::text', v_ch));
  if v_r <> '[]' then raise exception 'FALHOU V1 (voluntario2 sem liberacao): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol2, format('select app.v39_list_people(%L::uuid)::text', v_ch));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU V1 (voluntario2 recusado): %', left(v_r, 60); end if;
  v_res := v_res || 'V1 liberado ve so o GC, discipulo igual, sem liberacao recusado; ';

  v_r := pg_temp.g_como('9c04ce1b-6107-469d-b9d5-16a67858ba1d', format('select app.v39_gc_member_access_set(%L::uuid, %L::uuid, %L, %L, %L)::text', v_gc, v_vol_p, 'gcs.view', 'padrao', 'teste GC_VOL_1'));
  if v_r like 'X:%' then raise exception 'FALHOU V2 (master volta ao padrao): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_list_people(%L::uuid)::text', v_ch));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU V2 (sem liberacao volta a recusar): %', left(v_r, 60); end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_my_gc_liberados(%L::uuid)::text', v_ch));
  if v_r <> '[]' then raise exception 'FALHOU V2 (sem GC liberado): %', v_r; end if;
  v_res := v_res || 'V2 tirar a liberacao fecha; ';

  if has_function_privilege('anon', 'app.v39_my_gc_liberados(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_my_gc_liberados(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_list_people(uuid)', 'execute') then
    raise exception 'FALHOU V3 (grants)';
  end if;
  v_res := v_res || 'V3 grants; ';

  begin
    if to_regclass('private.gc_vol1_backup') is null then
      raise exception 'GC_VOL_1 REVERTER ABORTADO: GC_VOL_1 nao esta aplicado';
    end if;
    execute (select def from private.gc_vol1_backup where fn = 'app.v39_list_people');
    revoke all on function app.v39_my_gc_liberados(uuid) from public, anon, authenticated;
    alter table private.gc_vol1_backup rename to gc_vol1_backup_revertido;
  end;
  if pg_get_functiondef('app.v39_list_people(uuid)'::regprocedure) <> v_d1 then raise exception 'FALHOU V4 (lista nao voltou identica)'; end if;
  v_res := v_res || 'V4 reverter volta identico';

  raise exception 'TESTE GC_VOL_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
