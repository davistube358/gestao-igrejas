-- =====================================================================
-- NIVEL_MEMBRO_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- Cole o conteúdo de NIVEL_MEMBRO_1_aplicar.sql ANTES deste bloco, no mesmo envio.
--   T1 preenchimento: todos os membros da regra ficaram 'member', um histórico por pessoa
--   T2 ninguém com usuário, com ministério ativo, visitante ou com nível anterior virou 'member'
--   T3 pastor (demo.ricardo) troca Membro -> Discípulo -> Membro pela função
--   T4 convite com nível 'member' recusado (LEVEL_NOT_AVAILABLE); master continua recusado na troca
--   T5 v39_person_levels devolve 'member' (origem pessoa)
-- =====================================================================
create or replace function pg_temp.nm_as(p_username text) returns uuid language plpgsql as $x$
declare v_auth uuid; v_ua uuid;
begin
  select ua.auth_user_id, ua.id into v_auth, v_ua from app.user_accounts ua where ua.username = p_username;
  if v_auth is null then raise exception 'usuario de teste % nao encontrado', p_username; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  return v_ua;
end $x$;
create or replace function pg_temp.nm_err(p_sql text) returns text language plpgsql as $x$
begin
  execute p_sql; return 'SEM ERRO';
exception when others then
  return coalesce(nullif(split_part(sqlerrm, ':', 1), ''), sqlstate) || ' | ' || sqlerrm;
end $x$;

do $t$
declare
  c_ig uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_tot int; v_hist int; v_ruim int; v_p uuid; v_e text; v_lv jsonb; v_log text := '';
begin
  select count(*) into v_tot from app.church_people where level_code = 'member';
  select count(*) into v_hist from app.church_people_level_history where new_level_code = 'member' and reason like 'NIVEL_MEMBRO_1:%';
  if v_tot = 0 or v_tot <> v_hist then raise exception 'T1 falhou: member=% historico=%', v_tot, v_hist; end if;
  v_log := v_log || format('T1 ok (%s pessoas); ', v_tot);

  select count(*) into v_ruim from app.church_people cp
   where cp.level_code = 'member' and (cp.status <> 'active' or cp.ended_at is not null
     or exists (select 1 from app.user_accounts ua where ua.person_id = cp.person_id)
     or exists (select 1 from app.ministry_memberships mm where mm.person_id = cp.person_id and mm.church_id = cp.church_id
                 and mm.ended_at is null and mm.cancelled_at is null and mm.rejected_at is null));
  if v_ruim > 0 then raise exception 'T2 falhou: % fora da regra', v_ruim; end if;
  if exists (select 1 from app.church_people_level_history h where h.reason like 'NIVEL_MEMBRO_1:%' and h.previous_level_code is not null) then
    raise exception 'T2 falhou: sobrescreveu nivel anterior'; end if;
  v_log := v_log || 'T2 ok; ';

  select person_id into v_p from app.church_people where church_id = c_ig and level_code = 'member' limit 1;
  if v_p is null then raise exception 'T3: sem pessoa Membro na Demo'; end if;
  perform pg_temp.nm_as('demo.ricardo');
  perform app.v39_person_level_set(c_ig, v_p, 'disciple', 'teste nivel membro');
  perform app.v39_person_level_set(c_ig, v_p, 'member', 'teste volta a membro');
  if (select level_code from app.church_people where church_id = c_ig and person_id = v_p and ended_at is null) <> 'member' then
    raise exception 'T3 falhou'; end if;
  v_log := v_log || 'T3 ok; ';

  v_e := pg_temp.nm_err(format('select app.v39_invite_create(%L, %L, %L)', c_ig, v_p, 'member'));
  if v_e not like 'LEVEL_NOT_AVAILABLE%' then raise exception 'T4a falhou: %', v_e; end if;
  v_e := pg_temp.nm_err(format('select app.v39_person_level_set(%L, %L, %L, %L)', c_ig, v_p, 'master', 'teste master'));
  if v_e not like 'LEVEL_NOT_AVAILABLE%' then raise exception 'T4b falhou: %', v_e; end if;
  v_log := v_log || 'T4 ok; ';

  v_lv := app.v39_person_levels(c_ig);
  if not exists (select 1 from jsonb_array_elements(v_lv) x where x->>'id' = v_p::text and x->>'nivel' = 'member' and x->>'origem' = 'pessoa') then
    raise exception 'T5 falhou'; end if;
  v_log := v_log || 'T5 ok';

  raise exception 'TESTE NIVEL_MEMBRO_1 CONCLUIDO (nada foi gravado): %', v_log;
end $t$;
