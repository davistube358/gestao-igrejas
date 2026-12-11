-- =====================================================================
-- MEUS_CAD_1 · REVERTER
-- Volta app.v39_list_people ao corpo de antes (GC_VOL_1 / B63_5) e retira app.v39_checar_pessoa_cadastro.
-- Nada de dados é tocado. O front (checarPessoaV39) cai sozinho na busca local quando a função não existe.
-- GERADO por sql/gerar_meus_cad1.py (o teste usa o mesmo corpo). Não editar à mão.
-- =====================================================================
--@@CORPO_REVERTER_INICIO
create or replace function app.v39_list_people(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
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
    $function$;

drop function if exists app.v39_checar_pessoa_cadastro(uuid, text, text, text);
--@@CORPO_REVERTER_FIM
