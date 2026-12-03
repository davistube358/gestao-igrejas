-- MIN_PERM_2 (03/12/2026): o líder edita os detalhes do próprio ministério.
-- Decisão do Diogo (03/12): Líder × Voluntário em todo ministério; o líder edita "só detalhes"; nome, código, tipo, líder,
-- auxiliar e situação (inativar/encerrar) continuam com master e pastor (v39_min_save, sem mudança).
--
-- O que faz:
--   1. Permissão nova ministries.details.manage ("Editar detalhes do ministério"). Master e pastor recebem.
--   2. Padrão do sistema: Líder ✅ · Voluntário ❌ (app.min_role_defaults). O master muda em Módulos e níveis, como as outras.
--   3. app.v39_min_details_save(igreja, ministério, dados): grava SÓ descrição, propósito, observações, "acompanha os cultos" e
--      idade máxima. Qualquer outro campo no pedido é recusado (MIN_FIELD_NOT_ALLOWED). Ministério encerrado não muda.
--      Confere conta ativa, acesso à igreja e a permissão neste ministério (private.v39_min_need → v39_min_pode).
--      Registra o antes e o depois no histórico do ministério (e na auditoria). Ligar "acompanha os cultos" cria os eventos.
--   4. app.v39_min_list passa a devolver podeDetalhes, proposito e obs (obs só para quem pode editar os detalhes).
--   5. app.v39_min_role_defaults_get mostra a nova função na tela (depois de "Criar e editar as funções da equipe").
--   Cópia das 2 funções reescritas em private.min_perm2_backup (para o MIN_PERM_2_reverter.sql).
-- Precisa do MIN_PERM_1 aplicado. Rodar MIN_PERM_2_teste_rollback.sql antes.

begin;

do $a$
declare
  v_d text; v_pat text; v_novo text;
begin
  if to_regclass('app.min_role_defaults') is null then raise exception 'MIN_PERM_2 precisa do MIN_PERM_1 aplicado'; end if;
  if to_regclass('private.min_perm2_backup') is not null or exists (select 1 from app.permissions where code = 'ministries.details.manage') then
    raise exception 'MIN_PERM_2 já foi aplicado';
  end if;

  create table private.min_perm2_backup (fname text primary key, def text not null, em timestamptz not null default now());
  revoke all on private.min_perm2_backup from public, anon, authenticated;

  -- 1. permissão nova
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity) values
    ('ministries.details.manage', 'Editar detalhes do ministério',
     'Editar descrição, propósito, observações, se acompanha os cultos e a idade máxima (Kids) do ministério. Nome, líder e situação ficam com o pastor ou master.',
     'ministries', 'update', 'standard');
  insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
  select ap.id, p.id, 'allow', false from app.access_profiles ap cross join app.permissions p
   where ap.code in ('master', 'pastor') and ap.church_id is null and p.code = 'ministries.details.manage'
     and not exists (select 1 from app.profile_permissions x where x.profile_id = ap.id and x.permission_id = p.id);

  -- 2. padrão Líder ✅ · Voluntário ❌
  insert into app.min_role_defaults (church_id, role, permission_id, allowed, reason)
  select null, r.role, p.id, r.role = 'lider', 'MIN_PERM_2: líder edita os detalhes do ministério'
    from app.permissions p cross join (values ('lider'), ('voluntario')) r(role)
   where p.code = 'ministries.details.manage';

  -- 4. v39_min_list: podeDetalhes, proposito, obs
  v_d := pg_get_functiondef('app.v39_min_list(uuid)'::regprocedure);
  v_pat := '''meuPapel'', private.v39_min_role(p_church_id, m.id),';
  if (length(v_d) - length(replace(v_d, v_pat, ''))) / length(v_pat) <> 1 then raise exception 'MIN_PERM_2: v39_min_list mudou (trecho meuPapel)'; end if;
  insert into private.min_perm2_backup (fname, def) values ('app.v39_min_list', v_d);
  v_novo := replace(v_d, v_pat, v_pat ||
    ' ''podeDetalhes'', private.v39_min_pode(p_church_id, m.id, ''ministries.details.manage''), ''proposito'', m.purpose,' ||
    ' ''obs'', case when private.v39_min_pode(p_church_id, m.id, ''ministries.details.manage'') then m.notes end,');
  execute v_novo;

  -- 5. v39_min_role_defaults_get: nova função na lista da tela
  v_d := pg_get_functiondef('app.v39_min_role_defaults_get(uuid)'::regprocedure);
  v_pat := '''ministries.functions.manage'',';
  if (length(v_d) - length(replace(v_d, v_pat, ''))) / length(v_pat) <> 1 then raise exception 'MIN_PERM_2: v39_min_role_defaults_get mudou (lista de funções)'; end if;
  insert into private.min_perm2_backup (fname, def) values ('app.v39_min_role_defaults_get', v_d);
  execute replace(v_d, v_pat, '''ministries.functions.manage'',''ministries.details.manage'',');

  -- 3. gravação pelo líder (só os detalhes)
  create function app.v39_min_details_save(p_church_id uuid, p_ministry_id uuid, p jsonb) returns jsonb
  language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare
      v_me uuid := app.current_user_account_id(); v_old app.ministries; m app.ministries;
      v_extra text; v_max integer; v_n integer := 0;
    begin
      if p_ministry_id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
      perform private.v39_min_need(p_church_id, p_ministry_id, 'ministries.details.manage');
      if p is null or jsonb_typeof(p) <> 'object' then perform app.raise_domain_error('MIN_PAYLOAD_INVALID', 'Dados invalidos'); end if;
      select string_agg(k, ', ' order by k) into v_extra from jsonb_object_keys(p) k
       where k not in ('descricao', 'proposito', 'obs', 'acompanhaCultos', 'idadeMax');
      if v_extra is not null then
        perform app.raise_domain_error('MIN_FIELD_NOT_ALLOWED',
          'Aqui so mudam descricao, proposito, observacoes, acompanhar os cultos e idade maxima. ' || v_extra || ': pastor ou master');
      end if;
      if p ? 'acompanhaCultos' and jsonb_typeof(p->'acompanhaCultos') <> 'boolean' then
        perform app.raise_domain_error('MIN_PAYLOAD_INVALID', 'Acompanha os cultos: sim ou nao');
      end if;
      if p ? 'idadeMax' and nullif(btrim(p->>'idadeMax'), '') is not null then
        if btrim(p->>'idadeMax') !~ '^[0-9]{1,2}$' then
          perform app.raise_domain_error('MIN_AGE_INVALID', 'Idade maxima entre 1 e 18 anos');
        end if;
        v_max := btrim(p->>'idadeMax')::integer;
        if v_max < 1 or v_max > 18 then
          perform app.raise_domain_error('MIN_AGE_INVALID', 'Idade maxima entre 1 e 18 anos');
        end if;
      end if;

      select * into v_old from app.ministries where id = p_ministry_id and church_id = p_church_id for update;
      if v_old.id is null then perform app.raise_domain_error('MINISTRY_NOT_FOUND', 'Ministerio nao encontrado'); end if;
      if v_old.status = 'closed' then perform app.raise_domain_error('MIN_CLOSED', 'Ministerio encerrado nao pode ser alterado'); end if;

      update app.ministries set
             description = case when p ? 'descricao' then nullif(btrim(p->>'descricao'), '') else description end,
             purpose = case when p ? 'proposito' then nullif(btrim(p->>'proposito'), '') else purpose end,
             notes = case when p ? 'obs' then nullif(btrim(p->>'obs'), '') else notes end,
             follows_church_services = case when p ? 'acompanhaCultos' then (p->>'acompanhaCultos')::boolean else follows_church_services end,
             max_age_years = case when p ? 'idadeMax' then v_max else max_age_years end,
             updated_by_user_account_id = v_me
       where id = p_ministry_id returning * into m;

      perform private.v39_min_hist(p_church_id, 'ministry', m.id, 'details_updated', v_old.status, m.status, null,
        jsonb_build_object(
          'antes', jsonb_build_object('descricao', v_old.description, 'proposito', v_old.purpose, 'obs', v_old.notes,
                                      'acompanhaCultos', v_old.follows_church_services, 'idadeMax', v_old.max_age_years),
          'depois', jsonb_build_object('descricao', m.description, 'proposito', m.purpose, 'obs', m.notes,
                                       'acompanhaCultos', m.follows_church_services, 'idadeMax', m.max_age_years)));
      if m.follows_church_services and not coalesce(v_old.follows_church_services, false) then
        v_n := private.v39_min_backfill(m.id);
      end if;
      return jsonb_build_object('ok', true, 'id', m.id, 'eventosCriados', v_n);
    end $f$;
  revoke all on function app.v39_min_details_save(uuid, uuid, jsonb) from public, anon;
  grant execute on function app.v39_min_details_save(uuid, uuid, jsonb) to authenticated;
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select exists (select 1 from app.permissions where code = 'ministries.details.manage' and is_active) as permissao_criada,
       (select count(*) from app.min_role_defaults d join app.permissions p on p.id = d.permission_id
         where p.code = 'ministries.details.manage' and d.church_id is null) = 2 as padrao_2,
       (select count(*) from private.min_perm2_backup) = 2 as backup_2,
       pg_get_functiondef('app.v39_min_list(uuid)'::regprocedure) like '%podeDetalhes%' as lista_com_podeDetalhes,
       to_regprocedure('app.v39_min_details_save(uuid,uuid,jsonb)') is not null as rpc_criada;
