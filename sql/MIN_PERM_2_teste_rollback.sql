-- MIN_PERM_2_teste_rollback: aplica o MIN_PERM_2, prova que só quem pode editar os detalhes consegue (líder sim, voluntário não),
-- que o líder não muda nome/líder/situação, testa o padrão e a exceção do master, roda o reverter e desfaz tudo no fim.
-- Gerado a partir de MIN_PERM_2_aplicar.sql e MIN_PERM_2_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE MIN_PERM_2 CONCLUIDO (nada foi gravado): D1 ... D8
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text;
  v_md5_antes text; v_md5_depois text; v_r text; v_esp boolean; v_res text := ''; v_p text; v_n int; v_tot int; v_err int;
  u record; m record; v_lid record; v_vol record; v_old app.ministries; v_new app.ministries;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 120); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 120); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;

  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.person_id pid from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  create temp table t_min on commit drop as select id, name, kind, status from app.ministries where church_id = v_ch and status <> 'closed';
  select u2.au into v_master from t_us u2
   where pg_temp.g_sub(u2.au, format('select private.has_active_profile_in_church(%L::uuid, array[%L])::text', v_ch, 'master')) = 'true' limit 1;
  if v_master is null then raise exception 'TESTE MIN_PERM_2: nenhum master com conta na igreja'; end if;
  select md5(pg_get_functiondef('app.v39_min_list(uuid)'::regprocedure) || '|' || pg_get_functiondef('app.v39_min_role_defaults_get(uuid)'::regprocedure)
             || '|' || (select count(*) from app.profile_permissions) || '|' || (select count(*) from app.min_role_defaults) || '|' || (select count(*) from app.permissions))
    into v_md5_antes;

  -- aplica (mesmo corpo do MIN_PERM_2_aplicar.sql)
  execute $q$do $a$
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
end $a$;$q$;
  v_res := v_res || 'aplicado; ';

  -- D1: para cada usuário × ministério, gravar os detalhes passa só para quem tem a permissão (mesmo resultado de v39_min_pode)
  v_n := 0; v_tot := 0; v_err := 0;
  for u in select * from t_us loop
    for m in select * from t_min loop
      v_esp := pg_temp.g_sub(u.au, format('select private.v39_min_pode(%L::uuid, %L::uuid, %L)::text', v_ch, m.id, 'ministries.details.manage')) = 'true';
      v_r := pg_temp.g_como(u.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, m.id, '{}'));
      v_tot := v_tot + 1;
      if v_esp then v_n := v_n + 1; end if;
      if (v_r not like 'X:%') <> v_esp then v_err := v_err + 1; raise notice 'D1 divergente: % / % / esperado % / %', u.au, m.name, v_esp, v_r; end if;
    end loop;
  end loop;
  if v_err > 0 then raise exception 'FALHOU D1: % divergência(s) entre a permissão e a gravação', v_err; end if;
  v_res := v_res || format('D1 %s de %s pares podem gravar, 0 divergências; ', v_n, v_tot);

  -- escolhe um líder (não master/pastor) e um voluntário com conta
  select u2.au, m2.id mid, m2.name, m2.kind into v_lid from t_us u2 cross join t_min m2
   where pg_temp.g_sub(u2.au, format('select private.v39_min_role(%L::uuid, %L::uuid)', v_ch, m2.id)) = 'leader' limit 1;
  select u2.au, m2.id mid, m2.name into v_vol from t_us u2 cross join t_min m2
   where pg_temp.g_sub(u2.au, format('select private.v39_min_role(%L::uuid, %L::uuid)', v_ch, m2.id)) = 'volunteer' limit 1;

  if v_lid.au is not null then
    -- D2: líder grava descrição, propósito, observações e idade; nome, líder, auxiliar e situação não mudam; histórico registrado
    select * into v_old from app.ministries where id = v_lid.mid;
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid,
             '{"descricao":"Teste D2","proposito":"Servir","obs":"obs D2","idadeMax":10}'));
    if v_r like 'X:%' then raise exception 'FALHOU D2 líder não gravou: %', v_r; end if;
    select * into v_new from app.ministries where id = v_lid.mid;
    if v_new.description is distinct from 'Teste D2' or v_new.purpose is distinct from 'Servir' or v_new.notes is distinct from 'obs D2' or v_new.max_age_years is distinct from 10
       or v_new.name is distinct from v_old.name or v_new.leader_person_id is distinct from v_old.leader_person_id
       or v_new.assistant_person_id is distinct from v_old.assistant_person_id or v_new.status is distinct from v_old.status or v_new.kind is distinct from v_old.kind then
      raise exception 'FALHOU D2 gravação errada';
    end if;
    if not exists (select 1 from app.ministry_history where entity_id = v_lid.mid and action = 'details_updated' and metadata->'depois'->>'descricao' = 'Teste D2') then
      raise exception 'FALHOU D2 sem histórico';
    end if;
    -- só o que veio no pedido muda
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid, '{"obs":""}'));
    select * into v_new from app.ministries where id = v_lid.mid;
    if v_new.notes is not null or v_new.description is distinct from 'Teste D2' then raise exception 'FALHOU D2 pedido parcial mexeu em outro campo'; end if;
    v_res := v_res || format('D2 líder (%s) grava detalhes, nome/líder/situação intactos, histórico ok; ', v_lid.name);

    -- D3: líder tentando mudar nome, líder ou situação → recusado
    foreach v_p in array array['{"nome":"X"}', '{"liderId":null}', '{"status":"inactive"}', '{"tipo":"general"}', '{"descricao":"a","codigo":"z"}'] loop
      v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid, v_p));
      if v_r not like 'X:MIN_FIELD_NOT_ALLOWED%' then raise exception 'FALHOU D3 campo proibido aceito: %', v_r; end if;
    end loop;
    -- D4: validações
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid, '{"idadeMax":30}'));
    if v_r not like 'X:MIN_AGE_INVALID%' then raise exception 'FALHOU D4 idade 30 aceita: %', v_r; end if;
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid, '{"idadeMax":"abc"}'));
    if v_r not like 'X:MIN_AGE_INVALID%' then raise exception 'FALHOU D4 idade texto aceita: %', v_r; end if;
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_lid.mid, '{"acompanhaCultos":"sim"}'));
    if v_r not like 'X:%' then raise exception 'FALHOU D4 acompanhaCultos texto aceito'; end if;
    v_r := pg_temp.g_como(v_lid.au, format('select app.v39_min_details_save(%L::uuid, null, %L::jsonb)::text', v_ch, '{}'));
    if v_r not like 'X:%' then raise exception 'FALHOU D4 sem ministério aceito'; end if;
    v_res := v_res || 'D3 nome/líder/situação/tipo/código recusados; D4 validações ok; ';

    -- D5: lista devolve podeDetalhes=true e obs para o líder
    v_r := pg_temp.g_como(v_lid.au, format('select (select x->>%L from jsonb_array_elements(app.v39_min_list(%L::uuid)) x where x->>%L = %L)', 'podeDetalhes', v_ch, 'id', v_lid.mid));
    if v_r is distinct from 'true' then raise exception 'FALHOU D5 podeDetalhes do líder: %', v_r; end if;
  else
    v_res := v_res || 'D2-D4 sem líder com conta (pulado); ';
  end if;

  if v_vol.au is not null then
    v_r := pg_temp.g_como(v_vol.au, format('select (select coalesce(x->>%L, %L) || %L || coalesce(x->>%L, %L) from jsonb_array_elements(app.v39_min_list(%L::uuid)) x where x->>%L = %L)',
             'podeDetalhes', '?', '|', 'obs', 'sem', v_ch, 'id', v_vol.mid));
    if v_r is distinct from 'false|sem' then raise exception 'FALHOU D5 voluntário vê podeDetalhes/obs: %', v_r; end if;
    -- D6: master liga para o Voluntário → voluntário passa; master desliga de novo → volta a não poder
    v_r := pg_temp.g_como(v_master, format('select app.v39_min_role_defaults_set(%L::uuid, %L, %L, true, %L)::text', v_ch, 'voluntario', 'ministries.details.manage', 'teste D6'));
    if v_r like 'X:%' then raise exception 'FALHOU D6 master não alterou o padrão: %', v_r; end if;
    v_esp := pg_temp.g_sub(v_vol.au, format('select private.v39_min_pode(%L::uuid, %L::uuid, %L)::text', v_ch, v_vol.mid, 'ministries.view')) = 'true';
    if v_esp is distinct from (pg_temp.g_sub(v_vol.au, format('select private.v39_min_pode(%L::uuid, %L::uuid, %L)::text', v_ch, v_vol.mid, 'ministries.details.manage')) = 'true') then
      raise exception 'FALHOU D6 com o padrão ligado, o voluntário deveria poder igual a ver o ministério';
    end if;
    v_r := pg_temp.g_como(v_vol.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_vol.mid, '{}'));
    if (v_r not like 'X:%') <> v_esp then raise exception 'FALHOU D6 voluntário com padrão ligado: %', v_r; end if;
    v_r := pg_temp.g_como(v_master, format('select app.v39_min_role_defaults_set(%L::uuid, %L, %L, false, %L)::text', v_ch, 'voluntario', 'ministries.details.manage', 'teste D6 volta'));
    v_r := pg_temp.g_como(v_vol.au, format('select app.v39_min_details_save(%L::uuid, %L::uuid, %L::jsonb)::text', v_ch, v_vol.mid, '{}'));
    if v_r not like 'X:%' then raise exception 'FALHOU D6 voluntário grava com padrão desligado'; end if;
    v_res := v_res || format('D5 voluntário (%s) sem podeDetalhes e sem obs; D6 padrão do master liga/desliga; ', v_vol.name);
  else
    v_res := v_res || 'D5-D6 sem voluntário com conta (pulado); ';
  end if;

  -- D7: a tela mostra a nova função depois de "funções"; master/pastor seguem com tudo; aplicar de novo é recusado
  v_r := pg_temp.g_como(v_master, format('select string_agg(f->>%L, %L) from jsonb_array_elements(app.v39_min_role_defaults_get(%L::uuid)->%L) f', 'code', ',', v_ch, 'funcoes'));
  if v_r not like '%ministries.functions.manage,ministries.details.manage,kids.graduate%' then raise exception 'FALHOU D7 ordem na tela: %', v_r; end if;
  begin
    execute $q$do $a$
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
end $a$;$q$;
    raise exception 'FALHOU D7 aplicar duas vezes passou';
  exception when others then
    if sqlerrm like 'FALHOU%' then raise; end if;
  end;
  v_res := v_res || 'D7 tela com a nova função, aplicar 2x recusado; ';

  -- D8: reverter volta idêntico (o histórico do D6 é desta transação: limpa antes, senão o reverter recusa — e isso também é testado)
  if v_vol.au is not null then
    begin
      execute $q$do $r$
declare b record; v_pid uuid;
begin
  if to_regclass('private.min_perm2_backup') is null then raise exception 'MIN_PERM_2 não está aplicado (private.min_perm2_backup não existe)'; end if;
  select id into v_pid from app.permissions where code = 'ministries.details.manage';
  if exists (select 1 from app.min_role_defaults_history where permission_id = v_pid)
     or exists (select 1 from app.min_role_defaults where permission_id = v_pid and church_id is not null) then
    raise exception 'MIN_PERM_2_reverter: o padrão de "Editar detalhes do ministério" já foi alterado pelo master. Reverter apagaria esse registro.';
  end if;
  if exists (select 1 from app.user_permission_overrides where permission_id = v_pid and revoked_at is null) then
    raise exception 'MIN_PERM_2_reverter: há exceção por pessoa em "Editar detalhes do ministério". Volte essas pessoas para "Padrão" antes.';
  end if;

  for b in select fname, def from private.min_perm2_backup loop
    execute b.def;
  end loop;

  drop function app.v39_min_details_save(uuid, uuid, jsonb);
  delete from app.min_role_defaults where permission_id = v_pid and church_id is null;
  delete from app.profile_permissions where permission_id = v_pid;
  -- referenciada em exceção revogada fica inativa; sem referência, sai
  update app.permissions set is_active = false, updated_at = now()
   where id = v_pid and exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);
  delete from app.permissions p where p.id = v_pid and not exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);

  drop table private.min_perm2_backup;
end $r$;$q$;
      raise exception 'FALHOU D8 reverter não recusou com histórico do master';
    exception when others then
      if sqlerrm like 'FALHOU%' then raise; end if;
    end;
  end if;
  delete from app.min_role_defaults_history where permission_id = (select id from app.permissions where code = 'ministries.details.manage');
  delete from app.min_role_defaults where church_id is not null and permission_id = (select id from app.permissions where code = 'ministries.details.manage');
  execute $q$do $r$
declare b record; v_pid uuid;
begin
  if to_regclass('private.min_perm2_backup') is null then raise exception 'MIN_PERM_2 não está aplicado (private.min_perm2_backup não existe)'; end if;
  select id into v_pid from app.permissions where code = 'ministries.details.manage';
  if exists (select 1 from app.min_role_defaults_history where permission_id = v_pid)
     or exists (select 1 from app.min_role_defaults where permission_id = v_pid and church_id is not null) then
    raise exception 'MIN_PERM_2_reverter: o padrão de "Editar detalhes do ministério" já foi alterado pelo master. Reverter apagaria esse registro.';
  end if;
  if exists (select 1 from app.user_permission_overrides where permission_id = v_pid and revoked_at is null) then
    raise exception 'MIN_PERM_2_reverter: há exceção por pessoa em "Editar detalhes do ministério". Volte essas pessoas para "Padrão" antes.';
  end if;

  for b in select fname, def from private.min_perm2_backup loop
    execute b.def;
  end loop;

  drop function app.v39_min_details_save(uuid, uuid, jsonb);
  delete from app.min_role_defaults where permission_id = v_pid and church_id is null;
  delete from app.profile_permissions where permission_id = v_pid;
  -- referenciada em exceção revogada fica inativa; sem referência, sai
  update app.permissions set is_active = false, updated_at = now()
   where id = v_pid and exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);
  delete from app.permissions p where p.id = v_pid and not exists (select 1 from app.user_permission_overrides o where o.permission_id = v_pid);

  drop table private.min_perm2_backup;
end $r$;$q$;
  select md5(pg_get_functiondef('app.v39_min_list(uuid)'::regprocedure) || '|' || pg_get_functiondef('app.v39_min_role_defaults_get(uuid)'::regprocedure)
             || '|' || (select count(*) from app.profile_permissions) || '|' || (select count(*) from app.min_role_defaults) || '|' || (select count(*) from app.permissions))
    into v_md5_depois;
  if v_md5_depois <> v_md5_antes then raise exception 'FALHOU D8 reverter não volta idêntico'; end if;
  v_res := v_res || 'D8 reverter recusa com histórico e volta idêntico';

  raise exception 'TESTE MIN_PERM_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
