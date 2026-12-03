-- MIN_AREA_1_aplicar (03/12/2026): encerra os ministérios "Secretaria" e "Instituto", que não são ministérios.
-- Decisão do Diogo (03/12): Secretaria e Tesouraria são módulos dados à pessoa na ficha (Módulos e níveis › Módulos adicionais);
-- Instituto é uma área da igreja, com módulos e funções próprios (INST_PERM_1).
-- Como era: os dois apareciam na lista "ministérios em que serve" do Solicitar acesso, e entrar na equipe não dava o módulo.
-- Como fica: encerrados com motivo, pela mesma função da tela Ministérios (app.v39_min_save, como o master), com histórico.
--   Saem do cadastro e das listas de ministérios ativos; o registro fica (nada é apagado).
-- Encerrado não reabre (regra da tela Ministérios). Por isso não há script de reverter: o teste com rollback mostra o resultado antes.

begin;

do $a$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; m record; v_r jsonb; v_n int := 0;
  v_motivo text := 'Não é ministério: Secretaria é módulo adicional dado na ficha do usuário; Instituto é área da igreja com módulos próprios (decisão de 03/12/2026, MIN_AREA_1).';
begin
  select ua.auth_user_id::text into v_master
    from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' and ap.church_id is null
   where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null
     and (upa.valid_until is null or upa.valid_until > now())
   order by ua.created_at limit 1;
  if v_master is null then raise exception 'MIN_AREA_1: nenhum master com conta na igreja'; end if;

  for m in select * from app.ministries
            where church_id = v_ch and id in ('d7378d1b-06d9-49d5-ab2f-81ef59685900', '6afa6d51-b393-4282-96cc-017df4922cf2') loop
    if m.name not in ('Secretaria', 'Instituto') then raise exception 'MIN_AREA_1: ministério % mudou de nome (%)', m.id, m.name; end if;
    if m.status = 'closed' then raise exception 'MIN_AREA_1: % já está encerrado', m.name; end if;
    if exists (select 1 from app.ministry_memberships x where x.ministry_id = m.id and x.status in ('requested', 'active', 'paused')) then
      raise exception 'MIN_AREA_1: % tem pessoas na equipe; tire antes de encerrar', m.name;
    end if;
    if exists (select 1 from app.access_request_ministries x join app.access_requests q on q.id = x.request_id
                where x.ministry_id = m.id and q.status = 'pending') then
      raise exception 'MIN_AREA_1: há cadastro aguardando liberação com o ministério %', m.name;
    end if;

    -- como o master, pela função da tela (mantém todos os outros dados do ministério)
    perform set_config('request.jwt.claims', json_build_object('sub', v_master, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_master, true);
    v_r := app.v39_min_save(v_ch, jsonb_build_object(
      'id', m.id, 'nome', m.name, 'codigo', m.code, 'descricao', m.description, 'proposito', m.purpose,
      'liderId', m.leader_person_id, 'auxiliarId', m.assistant_person_id, 'obs', m.notes, 'tipo', m.kind,
      'acompanhaCultos', m.follows_church_services, 'idadeMax', m.max_age_years,
      'status', 'closed', 'motivo', v_motivo));
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    if v_r->>'status' is distinct from 'closed' then raise exception 'MIN_AREA_1: % não encerrou: %', m.name, v_r; end if;
    v_n := v_n + 1;
  end loop;
  if v_n <> 2 then raise exception 'MIN_AREA_1: esperava 2 ministérios, achei %', v_n; end if;
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select (select count(*) from app.ministries where id in ('d7378d1b-06d9-49d5-ab2f-81ef59685900', '6afa6d51-b393-4282-96cc-017df4922cf2')
          and status = 'closed' and close_reason like '%MIN_AREA_1%') = 2 as dois_encerrados_com_motivo,
       not exists (select 1 from jsonb_array_elements(coalesce(app.edge_signup_profiles('51ee3c29-8b22-4492-a2ee-b3d7969f5426')->'listaMinisterios', '[]'::jsonb)) x
                    where x->>'nome' in ('Secretaria', 'Instituto')) as fora_do_cadastro,
       (select count(*) from app.ministries where church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426' and status in ('planned', 'active')) as ministerios_ativos_restantes;
