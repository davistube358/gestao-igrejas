-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- CAD_LIDER_1 · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
-- Aplica o corpo do CAD_LIDER_1_aplicar.sql dentro da transação e confere:
--  T1 estrutura · T2 quem pode chamar · T3 cadastro grava líder por ministério e por GC (Voluntário não lidera GC)
--  T4 lista da liberação traz o campo · T5 Líder que disse 'participante' entra como participante; ministério por item
--  T6 líder do GC com nível Voluntário é recusado · T7 quem libera troca para líder · T8 vaga de líder ocupada
--  T9 pedido antigo segue a regra de antes · T10 sem conta, recusa
-- Resultado esperado: ERROR 'TESTE CAD_LIDER_1 CONCLUIDO (nada foi gravado): T1 ok; ... T10 ok;'
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
-- CADLIDER1-BODY-START

-- 1) coluna nova (opcional)
alter table app.access_requests add column if not exists requested_gc_as_leader boolean;
comment on column app.access_requests.requested_gc_as_leader is
  'CAD_LIDER_1: no cadastro ou na liberação, a pessoa é LÍDER do GC pedido (true) ou participante (false). Nulo = pedido antigo: vale a regra antiga (nível Líder + GC sem líder).';

-- 2) o nível pode liderar GC? (pela ordem do nível: Líder=3, Supervisor=4, Pastor=5; Master à parte)
create or replace function private.v39_nivel_lidera(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce((select ap.role_group = 'master' or (ap.role_group = 'jornada' and coalesce(ap.level_order, 0) >= 3)
                     from app.access_profiles ap where ap.id = p_profile_id and ap.is_active), false)
$f$;
revoke all on function private.v39_nivel_lidera(uuid) from public, anon, authenticated;

-- 3) approve_access_request: só o trecho da liderança do GC
do $p$
declare d text; v_old text := 'if v_code = ''leader'' then'; n int;
begin
  d := pg_get_functiondef('app.approve_access_request(uuid,uuid,text,uuid,uuid,text,text)'::regprocedure);
  if position('CAD_LIDER_1' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'CAD_LIDER_1: trecho da liderança do GC não encontrado em approve_access_request (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old,
    'if (v_req.requested_gc_as_leader is null and v_code = ''leader'') or (v_req.requested_gc_as_leader is true and private.v39_nivel_lidera(p_profile_id)) then   /* CAD_LIDER_1 */');
  execute d;
end $p$;

-- 4) list_access_requests devolve o "líder do GC" pedido
do $p$
declare d text; v_old text := '''requested_gc_id'', x.requested_gc_id,'; n int;
begin
  d := pg_get_functiondef('app.list_access_requests(uuid,text,integer,integer)'::regprocedure);
  if position('requested_gc_as_leader' in d) > 0 then return; end if;
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'CAD_LIDER_1: trecho do GC não encontrado em list_access_requests (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_old || ' ''requested_gc_as_leader'', x.requested_gc_as_leader,');
  execute d;
end $p$;

-- 5) cadastro (Edge): _v4 + "sou líder do GC"
create or replace function app.edge_create_access_request_with_consent_v5(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid,
  p_full_name text, p_term_version text, p_whatsapp text, p_preferred_name text, p_requested_profile_code text, p_requested_gc_id uuid,
  p_notes text, p_fingerprint text, p_perfis jsonb, p_ministerios jsonb, p_gc_lider boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v jsonb; v_req uuid; v_lider boolean;
begin
  v := app.edge_create_access_request_with_consent_v4(p_auth_user_id, p_username, p_email, p_church_id, p_full_name, p_term_version,
         p_whatsapp, p_preferred_name, p_requested_profile_code, p_requested_gc_id, p_notes, p_fingerprint,
         coalesce(p_perfis, '[]'::jsonb), coalesce(p_ministerios, '[]'::jsonb));
  v_req := (v ->> 'request_id')::uuid;
  -- só nível que lidera pode pedir a liderança do GC; sem GC gravado (o banco pode ter descartado), fica nulo
  update app.access_requests r
     set requested_gc_as_leader = case when r.requested_gc_id is null then null
                                       when private.v39_nivel_lidera(r.requested_profile_id) then coalesce(p_gc_lider, false)
                                       else false end
   where r.id = v_req
  returning r.requested_gc_as_leader into v_lider;
  return v || jsonb_build_object('gcLider', v_lider);
end $f$;
revoke all on function app.edge_create_access_request_with_consent_v5(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb, boolean) from public, anon, authenticated;
grant execute on function app.edge_create_access_request_with_consent_v5(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb, boolean) to service_role;

-- 6) liberação: _v3 + "líder do GC" (nulo = mantém o que o cadastro pediu)
create or replace function app.v39_access_approve_v4(p_request_id uuid, p_confirmed_person_id uuid, p_cpf text, p_profile_id uuid, p_gc_id uuid,
  p_church_person_status text, p_reason text, p_perfis jsonb, p_ministerios jsonb, p_gc_lider boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_req app.access_requests%rowtype;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  select * into v_req from app.access_requests where id = p_request_id for update;
  if not found or v_req.status not in ('pending', 'under_review', 'correction_requested') then
    perform app.raise_domain_error('ACCESS_REQUEST_NOT_PENDING', 'Solicitacao indisponivel');
  end if;
  if not app.has_permission('access.request.approve', v_req.church_id, 'church', v_req.church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if p_gc_lider is true and p_gc_id is not null and not private.v39_nivel_lidera(p_profile_id) then
    perform app.raise_domain_error('GC_LEADER_LEVEL', 'Para liderar o GC, o nivel precisa ser Lider, Supervisor ou Pastor');
  end if;
  if p_gc_lider is not null then
    update app.access_requests set requested_gc_as_leader = case when p_gc_id is null then null else p_gc_lider end where id = p_request_id;
  end if;
  return app.v39_access_approve_v3(p_request_id, p_confirmed_person_id, p_cpf, p_profile_id, p_gc_id, p_church_person_status, p_reason,
                                   coalesce(p_perfis, '[]'::jsonb), coalesce(p_ministerios, '[]'::jsonb));
end $f$;
revoke all on function app.v39_access_approve_v4(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb, boolean) from public, anon;
grant execute on function app.v39_access_approve_v4(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb, boolean) to authenticated;

-- CADLIDER1-BODY-END
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_m_au uuid; v_res text := ''; v_s text; v_j jsonb; v_n int;
  v_g uuid; v_g2 uuid; v_kids uuid; v_vol uuid; v_ver text;
  v_lead uuid; v_volp uuid;
  r1 uuid; r2 uuid; r3 uuid; r4 uuid; r5 uuid; p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid;
begin
  create function pg_temp.c1_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.c1_err(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; return 'OK'; exception when others then return sqlerrm; end $x$;
  -- cria a conta de login (só nesta transação) e o pedido pela _v5, como a Edge faz
  create function pg_temp.c1_pedido(p_ch uuid, p_tag text, p_nivel text, p_gc uuid, p_mins jsonb, p_lider boolean, p_ver text) returns uuid language plpgsql as $x$
    declare v_au uuid := gen_random_uuid(); v_mail text := 'teste.cadlider.' || p_tag || '.' || substr(md5(v_au::text), 1, 6) || '@exemplo.invalid'; v jsonb;
    begin
      insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
      values ('00000000-0000-0000-0000-000000000000', v_au, 'authenticated', 'authenticated', v_mail, now(), now(), now(), '{}', '{}');
      v := app.edge_create_access_request_with_consent_v5(v_au, 'teste.cl.' || p_tag || substr(md5(v_au::text), 1, 5), v_mail, p_ch,
             'Teste Cad Lider ' || p_tag, p_ver, null, null, p_nivel, p_gc, null, 'fp-' || v_au::text, '[]'::jsonb, p_mins, p_lider);
      return (v ->> 'request_id')::uuid;
    end $x$;
  create function pg_temp.c1_papel(p_gc uuid, p_p uuid) returns text language sql as $x$
    select string_agg(role_type, ',' order by role_type) from app.growth_group_memberships where growth_group_id = p_gc and person_id = p_p and ended_at is null $x$;
  execute 'grant execute on function pg_temp.c1_as(uuid) to authenticated';
  execute 'grant execute on function pg_temp.c1_err(text) to authenticated';

  select ua.auth_user_id into v_m_au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_ch and cua.status = 'active'
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary and upa.valid_until is null
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' where ua.status = 'active' limit 1;
  select id into v_lead from app.access_profiles where code = 'leader' and church_id is null;
  select id into v_volp from app.access_profiles where code = 'volunteer_level' and church_id is null;
  -- dois GCs ativos sem líder
  select g.id into v_g from app.growth_groups g where g.church_id = v_ch and g.status = 'active'
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id and m.role_type = 'leader' and m.ended_at is null and m.status in ('pending','active','inactive'))
   order by g.name limit 1;
  select g.id into v_g2 from app.growth_groups g where g.church_id = v_ch and g.status = 'active' and g.id <> v_g
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id and m.role_type = 'leader' and m.ended_at is null and m.status in ('pending','active','inactive'))
   order by g.name limit 1;
  select id into v_kids from app.ministries where church_id = v_ch and lower(name) = 'kids' and status = 'active' limit 1;
  select id into v_vol from app.ministries where church_id = v_ch and lower(name) = 'voluntários' and status = 'active' limit 1;
  v_ver := app.edge_privacy_policy_public(v_ch) ->> 'versao';
  if v_m_au is null or v_g is null or v_g2 is null or v_kids is null or v_vol is null or v_ver is null then
    raise exception 'FALHOU T0: dados de apoio faltando (master %, gc %, gc2 %, kids %, vol %, politica %)', v_m_au, v_g, v_g2, v_kids, v_vol, v_ver; end if;

  -- T1: estrutura
  if not exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'access_requests' and column_name = 'requested_gc_as_leader')
     or position('CAD_LIDER_1' in pg_get_functiondef('app.approve_access_request(uuid,uuid,text,uuid,uuid,text,text)'::regprocedure)) = 0
     or position('requested_gc_as_leader' in pg_get_functiondef('app.list_access_requests(uuid,text,integer,integer)'::regprocedure)) = 0 then
    raise exception 'FALHOU T1: estrutura'; end if;
  if not private.v39_nivel_lidera(v_lead) or private.v39_nivel_lidera(v_volp)
     or not private.v39_nivel_lidera((select id from app.access_profiles where code = 'pastor' and church_id is null))
     or private.v39_nivel_lidera((select id from app.access_profiles where code = 'disciple' and church_id is null)) then
    raise exception 'FALHOU T1: v39_nivel_lidera'; end if;
  v_res := v_res || 'T1 ok; ';

  -- T2: quem pode chamar
  if has_function_privilege('authenticated', 'app.edge_create_access_request_with_consent_v5(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb,boolean)', 'execute')
     or has_function_privilege('anon', 'app.edge_create_access_request_with_consent_v5(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb,boolean)', 'execute')
     or not has_function_privilege('service_role', 'app.edge_create_access_request_with_consent_v5(uuid,text,text,uuid,text,text,text,text,text,uuid,text,text,jsonb,jsonb,boolean)', 'execute')
     or has_function_privilege('anon', 'app.v39_access_approve_v4(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb,boolean)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_access_approve_v4(uuid,uuid,text,uuid,uuid,text,text,jsonb,jsonb,boolean)', 'execute')
     or has_function_privilege('authenticated', 'private.v39_nivel_lidera(uuid)', 'execute') then
    raise exception 'FALHOU T2: permissoes'; end if;
  v_res := v_res || 'T2 ok; ';

  -- T3: cadastro grava a liderança por ministério e por GC
  r1 := pg_temp.c1_pedido(v_ch, 'a', 'leader', v_g, jsonb_build_array(jsonb_build_object('ministerioId', v_kids, 'lider', true), jsonb_build_object('ministerioId', v_vol, 'lider', false)), false, v_ver);
  r2 := pg_temp.c1_pedido(v_ch, 'b', 'volunteer_level', v_g, '[]'::jsonb, true, v_ver);
  r3 := pg_temp.c1_pedido(v_ch, 'c', 'leader', v_g, '[]'::jsonb, false, v_ver);
  r4 := pg_temp.c1_pedido(v_ch, 'd', 'leader', v_g, '[]'::jsonb, true, v_ver);
  r5 := pg_temp.c1_pedido(v_ch, 'e', 'leader', v_g2, '[]'::jsonb, null, v_ver);
  select person_id into p1 from app.access_requests where id = r1; select person_id into p2 from app.access_requests where id = r2;
  select person_id into p3 from app.access_requests where id = r3; select person_id into p4 from app.access_requests where id = r4;
  select person_id into p5 from app.access_requests where id = r5;
  if (select requested_gc_as_leader from app.access_requests where id = r1) is distinct from false
     or (select requested_gc_as_leader from app.access_requests where id = r2) is distinct from false   -- Voluntário não lidera GC
     or (select requested_gc_as_leader from app.access_requests where id = r4) is distinct from true
     or (select requested_gc_as_leader from app.access_requests where id = r5) is distinct from false then
    raise exception 'FALHOU T3: coluna r1=% r2=% r4=% r5=%', (select requested_gc_as_leader from app.access_requests where id = r1),
      (select requested_gc_as_leader from app.access_requests where id = r2), (select requested_gc_as_leader from app.access_requests where id = r4),
      (select requested_gc_as_leader from app.access_requests where id = r5); end if;
  select string_agg(case ministry_id when v_kids then 'kids' when v_vol then 'vol' else 'x' end || ':' || as_leader::text, ',' order by 1) into v_s
    from app.access_request_ministries where request_id = r1;
  if v_s is distinct from 'kids:true,vol:false' then raise exception 'FALHOU T3: ministerios %', v_s; end if;
  -- pedido antigo: sem a informação (nulo)
  update app.access_requests set requested_gc_as_leader = null where id = r5;
  v_res := v_res || 'T3 ok; ';

  -- T4: lista da liberação traz o campo
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.list_access_requests(v_ch, 'pending', 200, 0);
  execute 'reset role';
  if not exists (select 1 from jsonb_array_elements(v_j) e where e->>'id' = r4::text and (e->>'requested_gc_as_leader')::boolean) then
    raise exception 'FALHOU T4: lista sem requested_gc_as_leader'; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5: nível Líder que disse "participante" entra como participante (o GC está sem líder) e o ministério respeita o item
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v4(%L::uuid, %L::uuid, null, %L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::jsonb, null)',
           r1, p1, v_lead, v_g, 'member', 'teste CAD_LIDER_1', '[]',
           jsonb_build_array(jsonb_build_object('ministerioId', v_kids, 'lider', true), jsonb_build_object('ministerioId', v_vol, 'lider', false))));
  execute 'reset role';
  if v_s <> 'OK' then raise exception 'FALHOU T5 liberar: %', v_s; end if;
  if pg_temp.c1_papel(v_g, p1) is distinct from 'participant' then raise exception 'FALHOU T5: papel no GC %', pg_temp.c1_papel(v_g, p1); end if;
  select string_agg(case ministry_id when v_kids then 'kids' when v_vol then 'vol' else 'x' end || ':' || membership_type, ',' order by 1) into v_s
    from app.ministry_memberships where person_id = p1 and status = 'active';
  if v_s is distinct from 'kids:coordinator,vol:volunteer' then raise exception 'FALHOU T5 equipes: %', v_s; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6: líder do GC com nível Voluntário é recusado (e nada é gravado no pedido)
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v4(%L::uuid, %L::uuid, null, %L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::jsonb, true)',
           r2, p2, v_volp, v_g, 'member', 'teste CAD_LIDER_1', '[]', '[]'));
  execute 'reset role';
  if v_s not like '%GC_LEADER_LEVEL%' then raise exception 'FALHOU T6: %', v_s; end if;
  if (select status from app.access_requests where id = r2) <> 'pending' then raise exception 'FALHOU T6: pedido mudou'; end if;
  v_res := v_res || 'T6 ok; ';

  -- T7: quem libera troca para líder (o cadastro disse participante) -> líder do GC
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v4(%L::uuid, %L::uuid, null, %L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::jsonb, true)',
           r3, p3, v_lead, v_g, 'member', 'teste CAD_LIDER_1', '[]', '[]'));
  execute 'reset role';
  if v_s <> 'OK' then raise exception 'FALHOU T7 liberar: %', v_s; end if;
  if pg_temp.c1_papel(v_g, p3) is distinct from 'leader' then raise exception 'FALHOU T7: papel no GC %', pg_temp.c1_papel(v_g, p3); end if;
  if (select requested_gc_as_leader from app.access_requests where id = r3) is distinct from true then raise exception 'FALHOU T7: coluna'; end if;
  v_res := v_res || 'T7 ok; ';

  -- T8: pediu liderança, mas o GC já tem líder -> participante (vaga ocupada)
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_j := app.v39_access_approve_v4(r4, p4, null, v_lead, v_g, 'member', 'teste CAD_LIDER_1', '[]'::jsonb, '[]'::jsonb, null);
  execute 'reset role';
  if pg_temp.c1_papel(v_g, p4) is distinct from 'participant' then raise exception 'FALHOU T8: papel no GC %', pg_temp.c1_papel(v_g, p4); end if;
  v_res := v_res || 'T8 ok (' || coalesce(v_j->>'leader_slot_taken', 'sem aviso') || '); ';

  -- T9: pedido antigo (nulo) segue a regra de antes: nível Líder + GC sem líder = líder
  perform pg_temp.c1_as(v_m_au); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v3(%L::uuid, %L::uuid, null, %L::uuid, %L::uuid, %L, %L, %L::jsonb, %L::jsonb)',
           r5, p5, v_lead, v_g2, 'member', 'teste CAD_LIDER_1', '[]', '[]'));
  execute 'reset role';
  if v_s <> 'OK' then raise exception 'FALHOU T9 liberar: %', v_s; end if;
  if pg_temp.c1_papel(v_g2, p5) is distinct from 'leader' then raise exception 'FALHOU T9: papel no GC %', pg_temp.c1_papel(v_g2, p5); end if;
  v_res := v_res || 'T9 ok; ';

  -- T10: sem conta (anônimo) a _v4 recusa
  perform pg_temp.c1_as(null); execute 'set local role authenticated';
  v_s := pg_temp.c1_err(format('app.v39_access_approve_v4(%L::uuid, %L::uuid, null, %L::uuid, null, %L, %L, %L::jsonb, %L::jsonb, false)',
           r2, p2, v_volp, 'member', 'x', '[]', '[]'));
  execute 'reset role';
  if v_s not like '%PERMISSION_DENIED%' and v_s not like '%Sem permissao%' then raise exception 'FALHOU T10: %', v_s; end if;
  v_res := v_res || 'T10 ok; ';

  raise exception 'TESTE CAD_LIDER_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
