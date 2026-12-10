-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_TEAM_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- Usa o GC Bela Vista - Homens da Viver e o líder dele (usuário simulado).
-- T1 a troca entrou uma vez; T2 quem está em outro GC é recusado (GC_PERSON_IN_OTHER_GC, com nome e GC);
-- T3 quem não tem GC entra; T4 recusa desfaz a chamada inteira (ninguém entra); T5 quem já está no GC
-- não é recusado; T6 reaplicar não duplica; T7 o reverter volta ao texto original.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
create temp table _gt_def on commit drop as select pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure) d;
-- GCTEAM1-BODY-START
do $p$
declare d text; n int;
  v_old text := 'perform app.set_growth_group_membership(p_gc_id, v_p, ''participant'', ''active'', ''Discipulo incluido no GC pelo app'');';
  v_new text := '/* GC_TEAM_1: participante novo nao pode estar em outro GC ativo da igreja */
      select og.name, op.full_name into v_outro_gc, v_nome
        from app.growth_group_memberships o
        join app.growth_groups og on og.id = o.growth_group_id and og.church_id = p_church_id and og.status = ''active''
        join app.people op on op.id = o.person_id
       where o.person_id = v_p and o.growth_group_id <> p_gc_id and o.role_type in (''participant'', ''leader'')
         and o.ended_at is null and o.status = ''active''
       order by (o.role_type = ''leader'') desc limit 1;
      if v_outro_gc is not null then
        perform app.raise_domain_error(''GC_PERSON_IN_OTHER_GC'', ''Pessoa ja esta em outro GC'', jsonb_build_object(''nome'', v_nome, ''gc'', v_outro_gc));
      end if;
      ';
begin
  d := pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure);
  if position('GC_TEAM_1' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_TEAM_1: inclusão de participante não encontrada em v39_set_gc_team (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_new || v_old);
  -- variáveis novas no declare
  n := (length(d) - length(replace(d, 'v_m record; v_u uuid; v_p uuid;', ''))) / length('v_m record; v_u uuid; v_p uuid;');
  if n <> 1 then raise exception 'GC_TEAM_1: declare de v39_set_gc_team diferente do esperado (achou %). Nada foi alterado.', n; end if;
  d := replace(d, 'v_m record; v_u uuid; v_p uuid;', 'v_m record; v_u uuid; v_p uuid; v_outro_gc text; v_nome text;');
  execute d;
end $p$;
-- GCTEAM1-BODY-START
do $p$
declare d text; n int;
  v_old text := 'perform app.set_growth_group_membership(p_gc_id, v_p, ''participant'', ''active'', ''Discipulo incluido no GC pelo app'');';
  v_new text := '/* GC_TEAM_1: participante novo nao pode estar em outro GC ativo da igreja */
      select og.name, op.full_name into v_outro_gc, v_nome
        from app.growth_group_memberships o
        join app.growth_groups og on og.id = o.growth_group_id and og.church_id = p_church_id and og.status = ''active''
        join app.people op on op.id = o.person_id
       where o.person_id = v_p and o.growth_group_id <> p_gc_id and o.role_type in (''participant'', ''leader'')
         and o.ended_at is null and o.status = ''active''
       order by (o.role_type = ''leader'') desc limit 1;
      if v_outro_gc is not null then
        perform app.raise_domain_error(''GC_PERSON_IN_OTHER_GC'', ''Pessoa ja esta em outro GC'', jsonb_build_object(''nome'', v_nome, ''gc'', v_outro_gc));
      end if;
      ';
begin
  d := pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure);
  if position('GC_TEAM_1' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_TEAM_1: inclusão de participante não encontrada em v39_set_gc_team (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_new || v_old);
  -- variáveis novas no declare
  n := (length(d) - length(replace(d, 'v_m record; v_u uuid; v_p uuid;', ''))) / length('v_m record; v_u uuid; v_p uuid;');
  if n <> 1 then raise exception 'GC_TEAM_1: declare de v39_set_gc_team diferente do esperado (achou %). Nada foi alterado.', n; end if;
  d := replace(d, 'v_m record; v_u uuid; v_p uuid;', 'v_m record; v_u uuid; v_p uuid; v_outro_gc text; v_nome text;');
  execute d;
end $p$;
create or replace function pg_temp.como(p_auth uuid) returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_auth::text, true);
end $f$;
do $t$
declare
  v_ch uuid; v_gc uuid; v_lider_user uuid; v_lider_auth uuid; v_ana uuid; v_joseli uuid; v_tv2 uuid; v_diogo uuid;
  r text := ''; n int; d text; v_msg text; v_det text; v_atuais uuid[];
begin
  select id into v_ch from app.churches where name = 'Viver Church Matao';
  select id into v_gc from app.growth_groups where church_id = v_ch and name = 'GC Bela Vista - Homens';
  select ua.id, ua.auth_user_id into v_lider_user, v_lider_auth from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
   where m.growth_group_id = v_gc and m.role_type = 'leader' and m.ended_at is null and m.status = 'active' limit 1;
  select ua.id into v_ana from app.user_accounts ua join app.people p on p.id = ua.person_id where p.full_name = 'Ana Paula Vanin' limit 1;
  select ua.id into v_joseli from app.user_accounts ua join app.people p on p.id = ua.person_id where p.full_name = 'Joseli Silva' limit 1;
  select ua.id into v_tv2 from app.user_accounts ua join app.people p on p.id = ua.person_id where p.full_name = 'Teste Voluntario2' limit 1;
  select ua.id into v_diogo from app.user_accounts ua join app.people p on p.id = ua.person_id where p.full_name = 'DIOGO ALEXANDRE GARCIA' limit 1;
  if v_gc is null or v_lider_auth is null or v_ana is null or v_joseli is null or v_tv2 is null or v_diogo is null then
    raise exception 'TESTE GC_TEAM_1: dados de teste não encontrados';
  end if;
  d := pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure);
  n := (length(d) - length(replace(d, 'GC_TEAM_1', ''))) / length('GC_TEAM_1');
  if n <> 1 then raise exception 'T1/T6 FALHOU: GC_TEAM_1 aparece % vez(es)', n; end if; r := r || 'T1 ok; T6 ok; ';
  select coalesce(array_agg(ua.id), '{}') into v_atuais from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
   where m.growth_group_id = v_gc and m.role_type = 'participant' and m.ended_at is null and m.status = 'active';
  perform pg_temp.como(v_lider_auth);
  -- T2
  begin
    perform app.v39_set_gc_team(v_ch, v_gc, v_lider_user, null, v_atuais || v_ana, v_atuais);
    raise exception 'T2 FALHOU: pessoa de outro GC entrou';
  exception when others then
    get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
    if v_msg <> 'GC_PERSON_IN_OTHER_GC' then raise exception 'T2 FALHOU: erro %', v_msg; end if;
    if (v_det::jsonb -> 'detail' ->> 'gc') is null or (v_det::jsonb -> 'detail' ->> 'nome') is null then raise exception 'T2 FALHOU: detail sem nome/gc: %', v_det; end if;
    r := r || 'T2 ok (' || (v_det::jsonb -> 'detail' ->> 'nome') || ' em ' || (v_det::jsonb -> 'detail' ->> 'gc') || '); ';
  end;
  -- T4: Teste Voluntario2 (sem GC) + Ana Paula (outro GC) na mesma chamada: nenhum entra
  begin
    perform app.v39_set_gc_team(v_ch, v_gc, v_lider_user, null, v_atuais || v_tv2 || v_ana, v_atuais);
    raise exception 'T4 FALHOU: chamada passou';
  exception when others then
    get stacked diagnostics v_msg = message_text;
    if v_msg <> 'GC_PERSON_IN_OTHER_GC' then raise exception 'T4 FALHOU: erro %', v_msg; end if;
  end;
  select count(*) into n from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
   where ua.id = v_tv2 and m.growth_group_id = v_gc and m.ended_at is null;
  if n <> 0 then raise exception 'T4 FALHOU: Teste Voluntario2 ficou no GC'; end if; r := r || 'T4 ok; ';
  -- T5: reenviar quem já está (inclui o Diogo) não é recusado
  perform app.v39_set_gc_team(v_ch, v_gc, v_lider_user, null, v_atuais, v_atuais);
  r := r || 'T5 ok (' || coalesce(array_length(v_atuais, 1), 0) || ' já no GC); ';
  -- T3: quem não tem GC entra
  perform app.v39_set_gc_team(v_ch, v_gc, v_lider_user, null, v_atuais || v_joseli, v_atuais);
  select count(*) into n from app.growth_group_memberships m join app.user_accounts ua on ua.person_id = m.person_id
   where ua.id = v_joseli and m.growth_group_id = v_gc and m.role_type = 'participant' and m.ended_at is null and m.status = 'active';
  if n <> 1 then raise exception 'T3 FALHOU: Joseli não entrou (%)', n; end if; r := r || 'T3 ok; ';
  -- T7: reverter (mesmo bloco do GC_TEAM_1_reverter.sql)
  perform set_config('request.jwt.claims', '', true);
  raise exception using message = 'T7PASSO', detail = r;
exception when others then
  get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
  if v_msg <> 'T7PASSO' then raise; end if;
  r := v_det;
  perform set_config('gt.r', r, true);
end $t$;
do $p$
declare d text; n int;
  v_old text := 'perform app.set_growth_group_membership(p_gc_id, v_p, ''participant'', ''active'', ''Discipulo incluido no GC pelo app'');';
  v_new text := '/* GC_TEAM_1: participante novo nao pode estar em outro GC ativo da igreja */
      select og.name, op.full_name into v_outro_gc, v_nome
        from app.growth_group_memberships o
        join app.growth_groups og on og.id = o.growth_group_id and og.church_id = p_church_id and og.status = ''active''
        join app.people op on op.id = o.person_id
       where o.person_id = v_p and o.growth_group_id <> p_gc_id and o.role_type in (''participant'', ''leader'')
         and o.ended_at is null and o.status = ''active''
       order by (o.role_type = ''leader'') desc limit 1;
      if v_outro_gc is not null then
        perform app.raise_domain_error(''GC_PERSON_IN_OTHER_GC'', ''Pessoa ja esta em outro GC'', jsonb_build_object(''nome'', v_nome, ''gc'', v_outro_gc));
      end if;
      ';
begin
  d := pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure);
  if position('GC_TEAM_1' in d) = 0 then raise notice 'v39_set_gc_team já estava sem o GC_TEAM_1'; return; end if;
  d := replace(d, v_new || v_old, v_old);
  d := replace(d, 'v_m record; v_u uuid; v_p uuid; v_outro_gc text; v_nome text;', 'v_m record; v_u uuid; v_p uuid;');
  if position('GC_TEAM_1' in d) > 0 then raise exception 'GC_TEAM_1 reverter: texto diferente do esperado. Nada foi alterado.'; end if;
  execute d;
end $p$;
do $t$
declare d0 text;
begin
  select x.d into d0 from _gt_def x;
  if pg_get_functiondef('app.v39_set_gc_team(uuid,uuid,uuid,uuid,uuid[],uuid[])'::regprocedure) <> d0 then raise exception 'T7 FALHOU: reverter não voltou ao texto original'; end if;
  raise exception 'TESTE GC_TEAM_1 CONCLUIDO (nada foi gravado): % T7 ok;', current_setting('gt.r', true);
end $t$;
