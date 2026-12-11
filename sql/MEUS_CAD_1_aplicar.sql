-- =====================================================================
-- MEUS_CAD_1 · APLICAR
-- Voluntário perdia "Meus cadastros" e o aviso "Esta pessoa já está cadastrada?" depois de sair e entrar
-- (achado do teste logado do LV-RASC-1, 10/12/2026, conta teste.voluntario2, Viver Church Matão).
-- Causa: app.v39_list_people só devolve ao Voluntário as pessoas dos GCs liberados a ele (GC_VOL_1); sem GC
-- liberado, recusa (PERMISSION_DENIED). O visitante que ele cadastra no culto nasce sem GC, então nunca voltava.
--
-- 1) app.v39_list_people, ramo de quem NÃO tem perfil master/pastor/supervisor/leader/disciple:
--    passa a devolver também os cadastros que a própria conta fez (church_people.created_by), mas só
--      - os que ainda esperam GC (sem vínculo ativo de GC), ou
--      - os feitos nos últimos 30 dias
--    (decisão do Diogo em 10/12/2026: o voluntário vê o que precisa acompanhar, nada além — LGPD).
--    Pessoa restringida/anonimizada e vínculo encerrado continuam fora. Sem GC liberado e sem cadastro
--    próprio nessas condições: a mesma recusa de antes. Os demais perfis: sem nenhuma mudança.
-- 2) app.v39_checar_pessoa_cadastro(igreja, nome, fone, nasc) — NOVA: checagem de duplicado no servidor para
--    quem pode cadastrar pessoas (people.create, a mesma regra do create_person), sem precisar da lista geral.
--    Só casa forte (mesmo nome + mesmo telefone, ou mesmo nome + mesma data de nascimento; nome pela regra da
--    v38: igual, ou mesmo primeiro e último nome). Devolve no máximo 5, só com o mínimo para reconhecer:
--    id, nome, apelido, GC, bairro, 4 últimos dígitos do telefone, tipo, situação e visitas ao culto.
--    Sem endereço, CPF, nascimento ou telefone inteiro.
-- DEPENDÊNCIA DATA: nenhuma tabela ou coluna nova; 1 função alterada e 1 função nova. Nada é apagado.
-- Rodar ANTES o MEUS_CAD_1_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- GERADO por sql/gerar_meus_cad1.py (o teste usa os mesmos corpos). Não editar à mão.
-- =====================================================================
--@@CORPO_APLICAR_INICIO
create or replace function app.v39_list_people(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
    declare v_map jsonb := '{}'::jsonb; v_l jsonb; v_gcs uuid[]; v_acc uuid := app.current_user_account_id(); v_meus boolean := false; /* MEUS_CAD_1 */
    begin
      if v_acc is null then
        perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
      end if;
      if not private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor','leader','disciple']) then
        -- GC_VOL_1: Voluntario com o GC liberado pelo master ve so as pessoas dos GCs liberados (sem dados do Instituto)
        select array_agg(x::uuid) into v_gcs from jsonb_array_elements_text(app.v39_my_gc_liberados(p_church_id)) x;
        -- MEUS_CAD_1: e os proprios cadastros que ainda esperam GC ou foram feitos nos ultimos 30 dias
        v_meus := private.has_active_church_access(p_church_id);
        if v_gcs is null and not (v_meus and exists (select 1 from app.church_people cp
                                                      where cp.church_id = p_church_id and cp.created_by = v_acc and cp.status <> 'closed'
                                                        and (cp.created_at > now() - interval '30 days'
                                                             or not exists (select 1 from app.growth_group_memberships g2 where g2.person_id = cp.person_id
                                                                              and g2.ended_at is null and g2.status = 'active')))) then
          perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
        end if;
        return coalesce((select jsonb_agg(app.v39_person_legacy(p_church_id, cp.person_id) || jsonb_build_object('instAtividades', '[]'::jsonb))
                           from app.church_people cp
                          where cp.church_id = p_church_id and cp.status <> 'closed'
                            and not exists (select 1 from app.people rp where rp.id = cp.person_id and rp.status = 'restricted')
                            and ((v_gcs is not null
                                  and exists (select 1 from app.growth_group_memberships gm where gm.person_id = cp.person_id
                                                and gm.growth_group_id = any (v_gcs) and gm.ended_at is null and gm.status = 'active'))
                                 or (v_meus and cp.created_by = v_acc
                                     and (cp.created_at > now() - interval '30 days'
                                          or not exists (select 1 from app.growth_group_memberships g2 where g2.person_id = cp.person_id
                                                           and g2.ended_at is null and g2.status = 'active'))))), '[]'::jsonb);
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

create or replace function app.v39_checar_pessoa_cadastro(p_church_id uuid, p_nome text, p_fone text default null, p_nasc text default null)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
/* MEUS_CAD_1: checagem de duplicado no cadastro sem expor a base de pessoas. So casa forte; dados minimos. */
declare
  v_nome text := private.v32_norm_name(p_nome);
  v_tok  text[];
  v_fone text := right(regexp_replace(coalesce(p_fone, ''), '\D', '', 'g'), 8);
  v_nasc date;
  v_out  jsonb;
begin
  if app.current_user_account_id() is null or p_church_id is null or not private.has_active_church_access(p_church_id)
     or not app.has_permission('people.create', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  begin v_nasc := nullif(btrim(coalesce(p_nasc, '')), '')::date; exception when others then v_nasc := null; end;
  if length(v_fone) < 8 then v_fone := ''; end if;
  v_tok := array_remove(string_to_array(v_nome, ' '), '');
  if v_nome = '' or (v_fone = '' and v_nasc is null) then return jsonb_build_object('ok', true, 'itens', '[]'::jsonb); end if;

  with cand as (   -- primeiro so os que casam (nome + telefone/nascimento); os dados de exibicao so para estes
    select p.id, p.full_name, p.preferred_name, f.fone
      from app.people p
      join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id and cp.ended_at is null and cp.status <> 'closed'
      cross join lateral (select string_to_array(private.v32_norm_name(p.full_name), ' ') t) n
      left join lateral (select regexp_replace(pc.normalized_value, '\D', '', 'g') fone from app.person_contacts pc
                          where v_fone <> '' and pc.person_id = p.id and pc.contact_type in ('whatsapp', 'phone') and pc.valid_until is null
                            and right(regexp_replace(pc.normalized_value, '\D', '', 'g'), 8) = v_fone
                          order by pc.is_primary desc, pc.created_at desc limit 1) f on true
     where p.status not in ('merged', 'restricted')
       and (private.v32_norm_name(p.full_name) = v_nome
            or (array_length(v_tok, 1) >= 2 and array_length(n.t, 1) >= 2
                and n.t[1] = v_tok[1] and n.t[array_length(n.t, 1)] = v_tok[array_length(v_tok, 1)]))
       and (f.fone is not null or (v_nasc is not null and p.birth_date = v_nasc))
     order by (f.fone is not null) desc, p.full_name
     limit 5)
  select coalesce(jsonb_agg(jsonb_build_object(
             'id', c.id, 'nome', c.full_name, 'apelido', coalesce(c.preferred_name, ''),
             'gcId', coalesce(lg.l->>'gcId', ''), 'gc', coalesce(g.name, 'sem GC'), 'lider', '',
             'bairro', coalesce(lg.l->>'bairro', ''), 'fone4', right(coalesce(c.fone, ''), 4),
             'tipo', coalesce(lg.l->>'tipo', ''), 'status', coalesce(lg.l->>'status', ''),
             'visitasIgreja', coalesce(nullif(lg.l->>'visitasIgreja', '')::int, 0), 'visitaIgrejaEm', coalesce(lg.l->>'visitaIgrejaEm', ''),
             'mesmoFone', c.fone is not null, 'forte', true)
           order by (c.fone is not null) desc, c.full_name), '[]'::jsonb)
    into v_out
    from cand c
    cross join lateral (select app.v39_person_legacy(p_church_id, c.id) l) lg
    left join app.growth_groups g on g.id = nullif(lg.l->>'gcId', '')::uuid and g.church_id = p_church_id;
  return jsonb_build_object('ok', true, 'itens', v_out);
end $function$;

revoke all on function app.v39_checar_pessoa_cadastro(uuid, text, text, text) from public, anon;
grant execute on function app.v39_checar_pessoa_cadastro(uuid, text, text, text) to authenticated;
--@@CORPO_APLICAR_FIM
