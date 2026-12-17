-- =====================================================================
-- CONVITE_APP_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- Cole o conteúdo de CONVITE_APP_1_aplicar.sql ANTES deste bloco, no mesmo envio.
-- Igreja Demo. Confere:
--   T1 master convida membro sem usuário: token volta uma vez; no banco só o hash
--   T2 recusas: visitante (PERSON_NOT_MEMBER), quem já tem usuário (PERSON_HAS_USER), master como nível, nível de
--      perfil (secretaria), pastor por quem não é master, sem permissão (líder)
--   T3 convite novo cancela o anterior; o token velho fica INVITE_INVALID
--   T4 edge_invite_check devolve só nome, igreja e nível; authenticated não chama as funções edge_*
--   T5 aceitar: versão da política errada recusa; certa cria conta ativa ligada à MESMA pessoa, acesso, nível,
--      pedido aprovado, aceite LGPD, histórico; convite vira used; segunda vez INVITE_USED
--   T6 convite vencido: INVITE_EXPIRED; histórico do convite não pode ser apagado
-- =====================================================================
create or replace function pg_temp.cv_as(p_username text) returns uuid language plpgsql as $x$
declare v_auth uuid; v_ua uuid;
begin
  select ua.auth_user_id, ua.id into v_auth, v_ua from app.user_accounts ua where ua.username = p_username;
  if v_auth is null then raise exception 'usuario de teste % nao encontrado', p_username; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  return v_ua;
end $x$;
create or replace function pg_temp.cv_err(p_sql text) returns text language plpgsql as $x$
begin
  execute p_sql; return 'SEM ERRO';
exception when others then return sqlerrm;
end $x$;
create or replace function pg_temp.cv_hash(t text) returns text language sql as $x$ select encode(sha256(convert_to(t, 'UTF8')), 'hex') $x$;

do $t$
declare
  c_ig uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_mem uuid; v_vis uuid; v_usu uuid; v_r jsonb; v_r2 jsonb; v_e text; v_n int; v_log text := '';
  v_auth uuid := gen_random_uuid(); v_ver text; v_ua record;
begin
  select cp.person_id into v_mem from app.church_people cp join app.people p on p.id = cp.person_id and p.status = 'active' and p.anonymized_at is null
   where cp.church_id = c_ig and cp.ended_at is null and cp.status = 'active'
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id) limit 1;
  select cp.person_id into v_vis from app.church_people cp
   where cp.church_id = c_ig and cp.ended_at is null and cp.status = 'visiting'
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id) limit 1;
  select ua.person_id into v_usu from app.user_accounts ua where ua.username = 'demo.lucas';
  if v_mem is null or v_vis is null or v_usu is null then raise exception 'massa de teste incompleta'; end if;

  -- T1
  perform pg_temp.cv_as('treino.master');
  v_r := app.v39_invite_create(c_ig, v_mem, 'disciple', 'whatsapp');
  if length(v_r->>'token') <> 64 then raise exception 'T1 token %', v_r->>'token'; end if;
  if exists (select 1 from app.app_invites where token_hash = v_r->>'token') then raise exception 'T1 token em claro no banco'; end if;
  if not exists (select 1 from app.app_invites where token_hash = pg_temp.cv_hash(v_r->>'token') and status = 'pending') then raise exception 'T1 hash'; end if;
  v_log := v_log || 'T1 ok; ';

  -- T2
  v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_vis, 'disciple'));
  if v_e not like 'PERSON_NOT_MEMBER%' then raise exception 'T2a %', v_e; end if;
  v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_usu, 'disciple'));
  if v_e not like 'PERSON_HAS_USER%' then raise exception 'T2b %', v_e; end if;
  v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_mem, 'master'));
  if v_e not like 'LEVEL_NOT_AVAILABLE%' then raise exception 'T2c %', v_e; end if;
  v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_mem, 'secretary'));
  if v_e not like 'LEVEL_NOT_AVAILABLE%' then raise exception 'T2d %', v_e; end if;
  perform pg_temp.cv_as('demo.ricardo');
  if app.has_permission('access.request.approve', c_ig, 'church', c_ig) then
    v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_mem, 'pastor'));
    if v_e not like 'PROFILE_CHANGE_RESTRICTED%' then raise exception 'T2e %', v_e; end if;
    v_log := v_log || 'T2e ok; ';
  end if;
  perform pg_temp.cv_as('demo.lucas');
  if not app.has_permission('access.request.approve', c_ig, 'church', c_ig) then
    v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_mem, 'disciple'));
    if v_e not like 'PERMISSION_DENIED%' then raise exception 'T2f %', v_e; end if;
    if (app.v39_invite_status(c_ig, v_mem)->>'pode')::boolean then raise exception 'T2f status'; end if;
    v_log := v_log || 'T2f ok; ';
  end if;
  v_log := v_log || 'T2 ok; ';

  -- T3
  perform pg_temp.cv_as('treino.master');
  v_r2 := app.v39_invite_create(c_ig, v_mem, 'leader', 'link');
  if (v_r2->>'cancelados')::int <> 1 then raise exception 'T3 cancelados %', v_r2->>'cancelados'; end if;
  v_e := pg_temp.cv_err(format('select app.edge_invite_check(%L)', pg_temp.cv_hash(v_r->>'token')));
  if v_e not like 'INVITE_INVALID%' then raise exception 'T3 token velho %', v_e; end if;
  if (app.v39_invite_status(c_ig, v_mem)->'pendente'->>'nivel') <> 'leader' then raise exception 'T3 status'; end if;
  v_log := v_log || 'T3 ok; ';

  -- T4
  v_r := app.edge_invite_check(pg_temp.cv_hash(v_r2->>'token'));
  if v_r ? 'fone' or v_r ? 'email' or v_r->>'nivel' is null or v_r->>'igreja' is null then raise exception 'T4 retorno %', v_r; end if;
  if has_function_privilege('authenticated', 'app.edge_invite_check(text)', 'execute')
     or has_function_privilege('anon', 'app.edge_invite_accept(text,uuid,text,text,text,text)', 'execute')
     or has_function_privilege('authenticated', 'app.edge_invite_accept(text,uuid,text,text,text,text)', 'execute')
     or has_table_privilege('authenticated', 'app.app_invites', 'select') then raise exception 'T4 privilegios abertos'; end if;
  v_log := v_log || 'T4 ok; ';

  -- T5
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, created_at, updated_at)
  values (v_auth, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'convite.teste@exemplo.invalid', '', now(), now());
  select (private.v39_privacy_current(c_ig)).version into v_ver;
  v_e := pg_temp.cv_err(format('select app.edge_invite_accept(%L, %L, %L, %L, %L)', pg_temp.cv_hash(v_r2->>'token'), v_auth, 'convite.teste', 'convite.teste@exemplo.invalid', 'versao-velha'));
  if v_e not like 'PRIVACY_VERSION_NOT_CURRENT%' then raise exception 'T5a %', v_e; end if;
  v_r := app.edge_invite_accept(pg_temp.cv_hash(v_r2->>'token'), v_auth, 'Convite.Teste', 'Convite.Teste@exemplo.invalid', v_ver, 'fp');
  select ua.* into v_ua from app.user_accounts ua where ua.auth_user_id = v_auth;
  if v_ua.person_id <> v_mem or v_ua.status <> 'active' or v_ua.username <> 'convite.teste' then raise exception 'T5 conta %', row_to_json(v_ua); end if;
  if not exists (select 1 from app.church_user_access cua join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and upa.is_primary
                  join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'leader'
                 where cua.user_account_id = v_ua.id and cua.church_id = c_ig and cua.status = 'active') then raise exception 'T5 nivel'; end if;
  if not exists (select 1 from app.access_requests where created_user_account_id = v_ua.id and status = 'approved' and person_id = v_mem) then raise exception 'T5 pedido'; end if;
  if not exists (select 1 from app.person_consents where person_id = v_mem and church_id = c_ig and status = 'granted' and collection_channel = 'app_invite') then raise exception 'T5 aceite'; end if;
  if not exists (select 1 from app.access_history where user_account_id = v_ua.id and action = 'approved') then raise exception 'T5 historico'; end if;
  if (select status from app.app_invites where token_hash = pg_temp.cv_hash(v_r2->>'token')) <> 'used' then raise exception 'T5 convite'; end if;
  select count(*) into v_n from app.people where id = v_mem and status = 'active';
  if v_n <> 1 then raise exception 'T5 pessoa duplicada/mesclada'; end if;
  v_e := pg_temp.cv_err(format('select app.edge_invite_accept(%L, %L, %L, %L, %L)', pg_temp.cv_hash(v_r2->>'token'), gen_random_uuid(), 'outro.user', 'o@exemplo.invalid', v_ver));
  if v_e not like 'INVITE_USED%' then raise exception 'T5b %', v_e; end if;
  v_e := pg_temp.cv_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_mem, 'disciple'));
  if v_e not like 'PERSON_HAS_USER%' then raise exception 'T5c %', v_e; end if;
  v_log := v_log || 'T5 ok; ';

  -- T6
  select cp.person_id into v_mem from app.church_people cp join app.people p on p.id = cp.person_id and p.status = 'active' and p.anonymized_at is null
   where cp.church_id = c_ig and cp.ended_at is null and cp.status = 'active'
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id) limit 1;
  v_r := app.v39_invite_create(c_ig, v_mem, 'volunteer_level');
  update app.app_invites set expires_at = now() - interval '1 minute' where token_hash = pg_temp.cv_hash(v_r->>'token');
  v_e := pg_temp.cv_err(format('select app.edge_invite_check(%L)', pg_temp.cv_hash(v_r->>'token')));
  if v_e not like 'INVITE_EXPIRED%' then raise exception 'T6a %', v_e; end if;
  v_e := pg_temp.cv_err(format('delete from app.app_invites where token_hash = %L', pg_temp.cv_hash(v_r->>'token')));
  if v_e = 'SEM ERRO' then raise exception 'T6b convite apagavel'; end if;
  v_log := v_log || 'T6 ok; ';

  raise exception 'TESTE CONVITE_APP_1 CONCLUIDO (nada foi gravado): %', v_log;
end $t$;
