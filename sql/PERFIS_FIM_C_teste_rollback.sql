-- PERFIS_FIM_C_teste_rollback: aplica a PERFIS_FIM_C e prova:
--   R1  cada usuário ativo da igreja × cada permissão ativa: app.has_permission e private.v39_pode iguais antes e depois;
--       funções de cada um (v39_my_functions) iguais;
--   R2  "Líder de ministério" inativo; na Equipe de cada ministério ativo (master) e na ficha de um usuário não sobra perfil para dar;
--   R3  dar "Líder de ministério" (master, pela Equipe) é recusado;
--   R4  rodar 2x é recusado;
--   R5  o reverter volta idêntico (perfil, descrição e o que a Equipe oferece).
-- Gerado a partir de PERFIS_FIM_C_aplicar.sql e PERFIS_FIM_C_reverter.sql.
-- Resultado esperado: ERROR: P0001: TESTE PERFIS_FIM_C CONCLUIDO (nada foi gravado): R1 ... R5
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_master text; v_alvo uuid; v_min uuid; v_res text := ''; v_d int; v_x text; v_ap0 record; v_ap1 record; r record;
begin
  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 200); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;

  create temp table t_us on commit drop as
    select ua.auth_user_id::text au, ua.id uid,
           (select string_agg(ap.code, ',' order by ap.code) from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id and ap.is_active
             where upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())) perfis
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and ua.status = 'active' and ua.auth_user_id is not null;
  select au into v_master from t_us where perfis like '%master%' limit 1;
  if v_master is null then raise exception 'TESTE PERFIS_FIM_C: nenhum master com conta na igreja'; end if;
  select uid into v_alvo from t_us where coalesce(perfis, '') not like '%master%' limit 1;
  create temp table t_min on commit drop as select id from app.ministries where church_id = v_ch and status = 'active';
  select id into v_min from t_min limit 1;
  select is_active, description into v_ap0 from app.access_profiles where church_id is null and code = 'ministry_leader';

  create temp table t_resp (fase int, au text, k text, v text) on commit drop;
  create function pg_temp.foto(p_fase int, p_ch uuid) returns void language plpgsql as $f$
  begin
    insert into t_resp select p_fase, u.au, p.code,
           pg_temp.g_sub(u.au, format('select app.has_permission(%L, %L::uuid)::text', p.code, p_ch)) || '|' ||
           pg_temp.g_sub(u.au, format('select private.v39_pode(%L::uuid, %L)::text', p_ch, p.code))
      from t_us u cross join app.permissions p where p.is_active;
    insert into t_resp select p_fase, u.au, '#funcoes', pg_temp.g_sub(u.au, format('select app.v39_my_functions(%L::uuid)::text', p_ch)) from t_us u;
    insert into t_resp select p_fase, v_master_dummy.au, '#equipe:' || m.id, pg_temp.g_sub(v_master_dummy.au, format('select (app.v39_ministry_team_profiles(%L::uuid, %L::uuid)->''disponiveis'')::text', p_ch, m.id))
      from t_min m cross join (select au from t_us where perfis like '%master%' limit 1) v_master_dummy;
  end $f$;

  perform pg_temp.foto(0, v_ch);
  if not exists (select 1 from t_resp where fase = 0 and k like '#equipe:%' and v like '%ministry_leader%') then
    raise exception 'TESTE PERFIS_FIM_C: antes, a Equipe (master) deveria oferecer ministry_leader: %', (select string_agg(v, ' / ') from t_resp where fase = 0 and k like '#equipe:%');
  end if;

  -- aplicar
  execute $q$do $a$
declare v_n int;
begin
  if not exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and is_active) then
    raise exception 'PERFIS_FIM_C já está aplicado (ou o perfil não existe)';
  end if;
  select count(*) into v_n from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where ap.church_id is null and ap.code = 'ministry_leader' and (upa.valid_until is null or upa.valid_until > now());
  if v_n > 0 then raise exception 'PERFIS_FIM_C: % pessoa(s) com Líder de ministério; conferir antes', v_n; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
              where ap.church_id is null and ap.code = 'ministry_leader') then
    raise exception 'PERFIS_FIM_C: Líder de ministério tem permissão; conferir antes';
  end if;

  update app.access_profiles set is_active = false,
         description = left(coalesce(description, '') || ' [Inativado na PERFIS_FIM_C (04/12/2026): quem manda no ministério é o líder/auxiliar do cadastro e a equipe.]', 500)
   where church_id is null and code = 'ministry_leader';
end $a$;$q$;

  -- R1
  perform pg_temp.foto(1, v_ch);
  select count(*) into v_d from t_resp a join t_resp b on b.fase = 1 and b.au = a.au and b.k = a.k
   where a.fase = 0 and a.k not like '#equipe:%' and a.v is distinct from b.v;
  if v_d > 0 then raise exception 'TESTE PERFIS_FIM_C R1: % resposta(s) mudaram: %', v_d,
    (select string_agg(a.k || ' ' || a.v || ' -> ' || b.v, '; ') from (select * from t_resp where fase = 0 and k not like '#equipe:%') a join t_resp b on b.fase = 1 and b.au = a.au and b.k = a.k where a.v is distinct from b.v limit 5); end if;
  v_res := v_res || format('R1 %s respostas iguais (%s usuarios). ', (select count(*) from t_resp where fase = 0 and k not like '#equipe:%'), (select count(*) from t_us));

  -- R2
  if exists (select 1 from app.access_profiles where code = 'ministry_leader' and is_active) then raise exception 'TESTE PERFIS_FIM_C R2: perfil ativo'; end if;
  select string_agg(k || '=' || v, '; ') into v_x from t_resp where fase = 1 and k like '#equipe:%' and v <> '[]';
  if v_x is not null then raise exception 'TESTE PERFIS_FIM_C R2: Equipe ainda oferece perfil: %', v_x; end if;
  v_x := pg_temp.g_sub(v_master, format('select app.v39_user_functions(%L::uuid, %L::uuid)::text', v_ch, v_alvo));
  if v_x like 'X:%' or v_x like '%ministry_leader%' then raise exception 'TESTE PERFIS_FIM_C R2: ficha: %', left(v_x, 300); end if;
  v_res := v_res || format('R2 perfil inativo; Equipe sem perfil para dar em %s ministerio(s); ficha sem ele. ', (select count(*) from t_min));

  -- R3
  v_x := pg_temp.g_sub(v_master, format('select app.v39_user_profile_set(%L::uuid, %L::uuid, %L, %L::uuid, true, %L)::text', v_ch, v_alvo, 'ministry_leader', v_min, 'teste'));
  if v_x not like 'X:%FUNCTION_NOT_AVAILABLE%' and v_x not like 'X:%nao esta disponivel%' and v_x not like 'X:%não está disponível%' then
    raise exception 'TESTE PERFIS_FIM_C R3: dar Lider de ministerio deveria ser recusado: %', v_x; end if;
  v_res := v_res || 'R3 dar Lider de ministerio recusado (' || left(v_x, 80) || '). ';

  -- R4
  begin
    execute $q$do $a$
declare v_n int;
begin
  if not exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and is_active) then
    raise exception 'PERFIS_FIM_C já está aplicado (ou o perfil não existe)';
  end if;
  select count(*) into v_n from app.user_profile_assignments upa join app.access_profiles ap on ap.id = upa.profile_id
   where ap.church_id is null and ap.code = 'ministry_leader' and (upa.valid_until is null or upa.valid_until > now());
  if v_n > 0 then raise exception 'PERFIS_FIM_C: % pessoa(s) com Líder de ministério; conferir antes', v_n; end if;
  if exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id
              where ap.church_id is null and ap.code = 'ministry_leader') then
    raise exception 'PERFIS_FIM_C: Líder de ministério tem permissão; conferir antes';
  end if;

  update app.access_profiles set is_active = false,
         description = left(coalesce(description, '') || ' [Inativado na PERFIS_FIM_C (04/12/2026): quem manda no ministério é o líder/auxiliar do cadastro e a equipe.]', 500)
   where church_id is null and code = 'ministry_leader';
end $a$;$q$;
    raise exception 'TESTE PERFIS_FIM_C R4: rodou 2x';
  exception when raise_exception then
    if sqlerrm like 'TESTE%' then raise; end if;
    v_res := v_res || 'R4 2x recusado. ';
  end;

  -- R5
  execute $q$do $r$
begin
  if not exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and not is_active
                  and description like '%[Inativado na PERFIS_FIM_C%') then
    raise exception 'PERFIS_FIM_C não está aplicado';
  end if;
  update app.access_profiles set is_active = true,
         description = nullif(replace(description, ' [Inativado na PERFIS_FIM_C (04/12/2026): quem manda no ministério é o líder/auxiliar do cadastro e a equipe.]', ''), '')
   where church_id is null and code = 'ministry_leader';
end $r$;$q$;
  select is_active, description into v_ap1 from app.access_profiles where church_id is null and code = 'ministry_leader';
  if v_ap1.is_active is distinct from v_ap0.is_active or v_ap1.description is distinct from v_ap0.description then
    raise exception 'TESTE PERFIS_FIM_C R5: perfil nao voltou igual (% / %)', v_ap1.is_active, v_ap1.description; end if;
  perform pg_temp.foto(2, v_ch);
  select count(*) into v_d from t_resp a join t_resp b on b.fase = 2 and b.au = a.au and b.k = a.k where a.fase = 0 and a.v is distinct from b.v;
  if v_d > 0 then raise exception 'TESTE PERFIS_FIM_C R5: % resposta(s) diferentes depois do reverter', v_d; end if;
  v_res := v_res || 'R5 reverter volta identico. ';

  raise exception 'TESTE PERFIS_FIM_C CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
