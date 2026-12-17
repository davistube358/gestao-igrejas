-- =====================================================================
-- NIVEL_PESSOA_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- Cole o conteúdo de NIVEL_PESSOA_1_aplicar.sql ANTES deste bloco, no mesmo envio
-- (no Supabase, o erro final desfaz tudo, inclusive o aplicar).
-- Igreja Demo. Confere:
--   T1 master dá nível a membro sem usuário (grava coluna + histórico)
--   T2 visitante recusado (LEVEL_NOT_ELIGIBLE)
--   T3 pessoa com usuário recusada (LEVEL_FROM_USER)
--   T4 motivo obrigatório; nível inválido/master recusado; mesmo nível recusado
--   T5 pastor (não master) não dá nível pastor; quem não tem access.user.change_profile é recusado
--   T6 v39_person_levels: devolve o nível da pessoa e o do usuário; vazio para quem não vê usuários
--   T7 histórico imutável; limpar nível (null) grava histórico
--   T8 visitante que vira membro (status active) passa a aceitar nível
-- =====================================================================
create or replace function pg_temp.np_as(p_username text) returns uuid language plpgsql as $x$
declare v_auth uuid; v_ua uuid;
begin
  select ua.auth_user_id, ua.id into v_auth, v_ua from app.user_accounts ua where ua.username = p_username;
  if v_auth is null then raise exception 'usuario de teste % nao encontrado', p_username; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  return v_ua;
end $x$;
create or replace function pg_temp.np_err(p_sql text) returns text language plpgsql as $x$
begin
  execute p_sql; return 'SEM ERRO';
exception when others then
  return coalesce(nullif(split_part(sqlerrm, ':', 1), ''), sqlstate) || ' | ' || sqlerrm;
end $x$;

do $t$
declare
  c_ig uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_mem uuid; v_vis uuid; v_usu uuid; v_r jsonb; v_e text; v_n int; v_lv jsonb; v_log text := '';
begin
  select cp.person_id into v_mem from app.church_people cp
   where cp.church_id = c_ig and cp.ended_at is null and cp.status = 'active'
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id) limit 1;
  select cp.person_id into v_vis from app.church_people cp
   where cp.church_id = c_ig and cp.ended_at is null and cp.status = 'visiting'
     and not exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id) limit 1;
  select ua.person_id into v_usu from app.user_accounts ua where ua.username = 'demo.lucas';
  if v_mem is null or v_vis is null or v_usu is null then raise exception 'massa de teste incompleta'; end if;

  -- T1
  perform pg_temp.np_as('treino.master');
  v_r := app.v39_person_level_set(c_ig, v_mem, 'disciple', 'teste NIVEL_PESSOA_1');
  if (select level_code from app.church_people where church_id = c_ig and person_id = v_mem and ended_at is null) <> 'disciple'
    then raise exception 'T1 coluna nao gravada'; end if;
  select count(*) into v_n from app.church_people_level_history where person_id = v_mem and new_level_code = 'disciple';
  if v_n <> 1 then raise exception 'T1 historico %', v_n; end if;
  v_log := v_log || 'T1 ok; ';

  -- T2
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_vis, 'disciple', 'teste'));
  if v_e not like '%LEVEL_NOT_ELIGIBLE%' then raise exception 'T2 esperado LEVEL_NOT_ELIGIBLE, veio %', v_e; end if;
  v_log := v_log || 'T2 ok; ';

  -- T3
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_usu, 'disciple', 'teste'));
  if v_e not like '%LEVEL_FROM_USER%' then raise exception 'T3 esperado LEVEL_FROM_USER, veio %', v_e; end if;
  v_log := v_log || 'T3 ok; ';

  -- T4
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'leader', ' '));
  if v_e not like '%REASON_REQUIRED%' then raise exception 'T4a %', v_e; end if;
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'master', 'teste'));
  if v_e not like '%LEVEL_NOT_AVAILABLE%' then raise exception 'T4b %', v_e; end if;
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'secretaria', 'teste'));
  if v_e not like '%LEVEL_NOT_AVAILABLE%' then raise exception 'T4c %', v_e; end if;
  v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'disciple', 'teste'));
  if v_e not like '%LEVEL_UNCHANGED%' then raise exception 'T4d %', v_e; end if;
  v_log := v_log || 'T4 ok; ';

  -- T5
  perform pg_temp.np_as('demo.ricardo');   -- pastor
  if app.has_permission('access.user.change_profile', c_ig, 'church', c_ig) then
    v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'pastor', 'teste'));
    if v_e not like '%PROFILE_CHANGE_RESTRICTED%' then raise exception 'T5a %', v_e; end if;
    v_r := app.v39_person_level_set(c_ig, v_mem, 'leader', 'teste pastor');
    v_log := v_log || 'T5a ok (pastor da leader, nao da pastor); ';
  else
    v_log := v_log || 'T5a pulado (pastor sem change_profile); ';
  end if;
  perform pg_temp.np_as('demo.lucas');     -- lider
  if not app.has_permission('access.user.change_profile', c_ig, 'church', c_ig) then
    v_e := pg_temp.np_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_mem, 'leader', 'teste'));
    if v_e not like '%PERMISSION_DENIED%' then raise exception 'T5b %', v_e; end if;
    v_lv := app.v39_person_levels(c_ig);
    if v_lv <> '[]'::jsonb and not app.has_permission('access.user.view', c_ig, 'church', c_ig) then raise exception 'T6b lider viu niveis'; end if;
    v_log := v_log || 'T5b ok; ';
  else
    v_log := v_log || 'T5b pulado (lider tem change_profile); ';
  end if;

  -- T6
  perform pg_temp.np_as('treino.master');
  v_lv := app.v39_person_levels(c_ig);
  if not exists (select 1 from jsonb_array_elements(v_lv) e where e->>'id' = v_mem::text and e->>'origem' = 'pessoa' and e->>'nivel' in ('disciple', 'leader'))
    then raise exception 'T6 nivel da pessoa ausente'; end if;
  if not exists (select 1 from jsonb_array_elements(v_lv) e where e->>'id' = v_usu::text and e->>'origem' = 'usuario' and e->>'nivel' = 'leader')
    then raise exception 'T6 nivel do usuario ausente'; end if;
  if exists (select 1 from jsonb_array_elements(v_lv) e where e->>'id' = v_vis::text)
    then raise exception 'T6 visitante sem nivel nao deveria vir'; end if;
  v_log := v_log || 'T6 ok (' || jsonb_array_length(v_lv) || ' pessoas); ';

  -- T7
  v_e := pg_temp.np_err(format('update app.church_people_level_history set reason = %L where person_id = %L', 'x', v_mem));
  if v_e = 'SEM ERRO' then raise exception 'T7 historico alteravel'; end if;
  v_r := app.v39_person_level_set(c_ig, v_mem, null, 'tirar nivel');
  select count(*) into v_n from app.church_people_level_history where person_id = v_mem and new_level_code is null;
  if v_n <> 1 then raise exception 'T7 limpar sem historico'; end if;
  v_log := v_log || 'T7 ok; ';

  -- T8
  update app.church_people set status = 'active' where church_id = c_ig and person_id = v_vis and ended_at is null;
  v_r := app.v39_person_level_set(c_ig, v_vis, 'volunteer_level', 'virou membro');
  v_log := v_log || 'T8 ok; ';

  raise exception 'TESTE NIVEL_PESSOA_1 CONCLUIDO (nada foi gravado): %', v_log;
end $t$;
