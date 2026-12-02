-- =====================================================================
-- CAD_MIN_1 · VERIFICACAO POS-APLICACAO (rodar inteiro DEPOIS do _aplicar; termina em ERRO de propósito, nada fica gravado)
--   T1 Viver Matão: Música, Instituto e Secretaria criados; perfis padrão combinados em cada ministério
--   T2 perfis de Voluntários: 4 para membro (Recepção com o ministério; os de igreja sem); líder soma Líder de ministério
--   T3 lista do cadastro avisa porMinisterio e traz os ministérios novos
--   T4 cadastro grava os ministérios pedidos (ignora ministério de fora; repetir não duplica)
--   T5 quem libera vê os ministérios pedidos com os perfis padrão
--   T6 liberar (v3): perfis sem repetir + equipes (Voluntários e Instituto como voluntário; Kids como coordenador)
--   T7 tela do ministério: master lê e grava os padrões; o que sai fica inativo (não apaga)
--   T8 permissão: quem é só membro não lê nem grava os padrões
--   T9 grants
-- =====================================================================
begin;
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_m_au uuid; v_au uuid := gen_random_uuid(); v_p uuid; v_r uuid;
  v_cpf text; v_disc uuid; v_mail text; v_user text; v_res text := ''; v_s text; v_j jsonb; v_n int;
  v_vol uuid; v_kids uuid; v_inst uuid; v_mus uuid; v_sec uuid; v_perfis jsonb; v_mins jsonb; v_cua uuid;
begin
  create function pg_temp.c1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.c1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; return 'OK'; exception when others then return sqlerrm; end $x$;
  create function pg_temp.c1_cpf() returns text language plpgsql as $x$
    declare d int[] := array[]::int[]; s int; i int; v int;
    begin
      for i in 1..9 loop d := d || (floor(random() * 10))::int; end loop;
      s := 0; for i in 1..9 loop s := s + d[i] * (11 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      s := 0; for i in 1..10 loop s := s + d[i] * (12 - i); end loop; v := 11 - (s % 11); if v >= 10 then v := 0; end if; d := d || v;
      return array_to_string(d, '');
    end $x$;
  create function pg_temp.c1_min(p_ch uuid, p_nome text) returns uuid language sql as $x$
    select id from app.ministries where church_id = p_ch and lower(name) = lower(p_nome) and status in ('planned', 'active') order by created_at limit 1 $x$;
  create function pg_temp.c1_codes(p_ch uuid, p_min uuid, p_leader boolean) returns text language sql as $x$
    select string_agg(ap.code, ',' order by ap.code) from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
     where d.church_id = p_ch and d.ministry_id = p_min and d.is_active and d.for_leader = p_leader $x$;

  -- as funções de apoio rodam também como 'authenticated' (o Supabase não libera função nova para todos)
  execute 'grant execute on function pg_temp.c1_as(uuid) to authenticated';
  execute 'grant execute on function pg_temp.c1_err(text) to authenticated';
  select ua.auth_user_id into v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  select id into v_disc from app.access_profiles where code = 'disciple' and church_id is null limit 1;
  v_vol := pg_temp.c1_min(v_ch, 'Voluntários'); v_kids := pg_temp.c1_min(v_ch, 'Kids'); v_inst := pg_temp.c1_min(v_ch, 'Instituto');
  v_mus := pg_temp.c1_min(v_ch, 'Música'); v_sec := pg_temp.c1_min(v_ch, 'Secretaria');

  -- T1
  if v_inst is null or v_mus is null or v_sec is null or v_vol is null or v_kids is null then raise exception 'FALHOU T1: ministerios faltando'; end if;
  if pg_temp.c1_codes(v_ch, v_vol, false) is distinct from 'institute_volunteer,life_home_volunteer,reception,volunteer'
     or pg_temp.c1_codes(v_ch, v_mus, false) is distinct from 'musician' or pg_temp.c1_codes(v_ch, v_kids, false) is distinct from 'teacher'
     or pg_temp.c1_codes(v_ch, v_inst, false) is distinct from 'institute_volunteer' or pg_temp.c1_codes(v_ch, v_sec, false) is distinct from 'secretary'
     or pg_temp.c1_codes(v_ch, v_kids, true) is distinct from 'ministry_leader' then
    raise exception 'FALHOU T1: padroes vol=% mus=% kids=% inst=% sec=% lider=%', pg_temp.c1_codes(v_ch, v_vol, false), pg_temp.c1_codes(v_ch, v_mus, false),
      pg_temp.c1_codes(v_ch, v_kids, false), pg_temp.c1_codes(v_ch, v_inst, false), pg_temp.c1_codes(v_ch, v_sec, false), pg_temp.c1_codes(v_ch, v_kids, true);
  end if;
  v_res := v_res || 'T1 ok; ';

  -- T2
  v_j := private.v39_ministry_profiles_for(v_ch, v_vol, false);
  if jsonb_array_length(v_j) <> 4 then raise exception 'FALHOU T2: membro tem % perfis', jsonb_array_length(v_j); end if;
  if not exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'reception' and e->>'ministerioId' = v_vol::text)
     or exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'volunteer' and e->>'ministerioId' is not null) then
    raise exception 'FALHOU T2: escopo errado %', v_j; end if;
  v_j := private.v39_ministry_profiles_for(v_ch, v_vol, true);
  if jsonb_array_length(v_j) <> 5 or not exists (select 1 from jsonb_array_elements(v_j) e where e->>'code' = 'ministry_leader' and e->>'ministerioId' = v_vol::text) then
    raise exception 'FALHOU T2 lider: %', v_j; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3
  v_j := app.edge_signup_profiles(v_ch);
  if (v_j->>'porMinisterio') is distinct from 'true' or not exists (select 1 from jsonb_array_elements(v_j->'listaMinisterios') e where e->>'id' = v_mus::text) then
    raise exception 'FALHOU T3: %', left(v_j::text, 200); end if;
  v_res := v_res || 'T3 ok; ';

  -- T4 (pedido de teste: só nesta transação)
  v_mail := 'teste.cadmin.' || substr(md5(v_au::text), 1, 8) || '@exemplo.invalid';
  v_user := 'teste.cm.' || substr(md5(v_au::text), 1, 6);
  loop v_cpf := pg_temp.c1_cpf(); exit when app.is_valid_cpf(v_cpf) and not exists (select 1 from app.people where cpf = v_cpf); end loop;
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
  values ('00000000-0000-0000-0000-000000000000', v_au, 'authenticated', 'authenticated', v_mail, now(), now(), now(), '{}', '{}');
  insert into app.people (full_name) values ('Teste Cadastro Ministerio') returning id into v_p;
  insert into app.access_requests (church_id, person_id, email, status, requested_username, requested_auth_user_id)
  values (v_ch, v_p, v_mail, 'pending', v_user, v_au) returning id into v_r;
  v_n := private.v39_signup_ministries_apply(v_r, v_ch, jsonb_build_array(
    jsonb_build_object('ministerioId', v_vol, 'lider', false), jsonb_build_object('ministerioId', v_kids, 'lider', true),
    jsonb_build_object('ministerioId', v_inst), jsonb_build_object('ministerioId', gen_random_uuid())));
  if v_n <> 3 then raise exception 'FALHOU T4: gravou %', v_n; end if;
  perform private.v39_signup_ministries_apply(v_r, v_ch, jsonb_build_array(jsonb_build_object('ministerioId', v_vol)));
  if (select count(*) from app.access_request_ministries where request_id = v_r) <> 3
     or not (select as_leader from app.access_request_ministries where request_id = v_r and ministry_id = v_kids) then
    raise exception 'FALHOU T4: duplicou ou perdeu o lider'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_access_request_ministries(v_ch) -> v_r::text;
  execute 'reset role';
  if jsonb_array_length(v_j) <> 3 then raise exception 'FALHOU T5: %', v_j; end if;
  if not exists (select 1 from jsonb_array_elements(v_j) e, jsonb_array_elements(e->'perfis') p where e->>'ministerioId' = v_kids::text and (e->>'lider')::boolean and p->>'code' = 'ministry_leader') then
    raise exception 'FALHOU T5: Kids sem lider %', v_j; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6 (perfis como a tela manda: todos os padrões, com repetição de Voluntário Instituto)
  select coalesce(jsonb_agg(jsonb_build_object('codigo', p->>'code', 'ministerioId', p->>'ministerioId')), '[]'::jsonb) into v_perfis
    from jsonb_array_elements(v_j) e, jsonb_array_elements(e->'perfis') p;
  select jsonb_agg(jsonb_build_object('ministerioId', e->>'ministerioId', 'lider', (e->>'lider')::boolean)) into v_mins from jsonb_array_elements(v_j) e;
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v3(%L::uuid, %L::uuid, %L, %L::uuid, null, %L, %L, %L::jsonb, %L::jsonb)',
           v_r, v_p, v_cpf, v_disc, 'member', 'teste CAD_MIN_1', v_perfis, v_mins));
  execute 'reset role';
  if v_s <> 'OK' then raise exception 'FALHOU T6 liberar: %', v_s; end if;
  select created_church_user_access_id into v_cua from app.access_requests where id = v_r;
  select string_agg(ap.code || coalesce('@' || case upa.ministry_id when v_vol then 'vol' when v_kids then 'kids' when v_inst then 'inst' else 'x' end, ''), ',' order by ap.code) into v_s
    from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where upa.church_user_access_id = v_cua and not upa.is_primary and upa.valid_until is null;
  if v_s is distinct from 'institute_volunteer,life_home_volunteer,ministry_leader@kids,reception@vol,teacher@kids,volunteer' then
    raise exception 'FALHOU T6 perfis: %', v_s; end if;
  select string_agg(case ministry_id when v_vol then 'vol' when v_kids then 'kids' when v_inst then 'inst' else 'x' end || ':' || membership_type, ',' order by 1) into v_s
    from app.ministry_memberships where person_id = v_p and status = 'active';
  if v_s is distinct from 'inst:volunteer,kids:coordinator,vol:volunteer' then raise exception 'FALHOU T6 equipes: %', v_s; end if;
  v_res := v_res || 'T6 ok; ';

  -- T7
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_ministry_default_profiles_get(v_ch, v_vol);
  if jsonb_array_length(v_j->'membros') <> 4 or not (v_j->>'master')::boolean then raise exception 'FALHOU T7 get: %', left(v_j::text, 200); end if;
  v_j := app.v39_ministry_default_profiles_set(v_ch, v_vol, array['volunteer', 'reception', 'institute_volunteer', 'media'], array['ministry_leader']);
  execute 'reset role';
  if pg_temp.c1_codes(v_ch, v_vol, false) is distinct from 'institute_volunteer,media,reception,volunteer' then
    raise exception 'FALHOU T7 set: %', pg_temp.c1_codes(v_ch, v_vol, false); end if;
  if not exists (select 1 from app.ministry_default_profiles d join app.access_profiles ap on ap.id = d.profile_id
                  where d.ministry_id = v_vol and ap.code = 'life_home_volunteer' and not d.is_active) then raise exception 'FALHOU T7: apagou em vez de inativar'; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8 (a pessoa liberada é só voluntária em Voluntários)
  perform pg_temp.c1_as(v_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_ministry_default_profiles_get(%L::uuid, %L::uuid)', v_ch, v_vol));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T8 get: %', v_s; end if;
  v_s := pg_temp.c1_err(format('app.v39_ministry_default_profiles_set(%L::uuid, %L::uuid, array[%L], array[]::text[])', v_ch, v_vol, 'secretary'));
  if v_s not like '%PERMISSION%' and v_s not like '%permiss%' then raise exception 'FALHOU T8 set: %', v_s; end if;
  execute 'reset role';
  v_res := v_res || 'T8 ok; ';

  -- T9
  if has_function_privilege('authenticated', 'app.edge_create_access_request_with_consent_v4(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_create_access_request_with_consent_v4(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb)', 'execute')
     or has_function_privilege('anon', 'app.v39_access_approve_v3(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_access_approve_v3(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_signup_ministries_apply(uuid,uuid,jsonb)', 'execute')
     or has_table_privilege('authenticated', 'app.ministry_default_profiles', 'select')
     or not has_function_privilege('authenticated', 'app.v39_ministry_default_profiles_set(uuid,uuid,text[],text[])', 'execute') then
    raise exception 'FALHOU T9 grants'; end if;
  v_res := v_res || 'T9 ok';

  raise exception 'VERIFICACAO CAD_MIN_1 CONCLUIDA (nada foi gravado): %', v_res;
end $t$;
commit;
