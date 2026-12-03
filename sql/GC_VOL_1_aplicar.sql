-- GC_VOL_1 — APLICAR (rode depois do teste passar)
-- Voluntario com o GC liberado pelo master (ACESSO_MOD_1) passa a ver o GC no app:
--   app.v39_my_gc_liberados(church) diz quais GCs a pessoa pode ver;
--   app.v39_list_people devolve, para quem esta so no nivel Voluntario, apenas as pessoas desses GCs (sem dados do Instituto).
-- Perfis que ja listavam pessoas (master, pastor, supervisor, lider, discipulo): sem mudanca.
do $a$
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
end $a$;
