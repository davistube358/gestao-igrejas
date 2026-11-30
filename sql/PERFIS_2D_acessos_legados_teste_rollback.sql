-- =====================================================================
-- PERFIS_2D · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado)
--   Matriz de acesso (antes x depois) com os usuários de teste de Matão, chamando as funções de cada fluxo:
--   cultos, cadastrar pessoa, duplicado, consentimento, encaminhar, fila de GC, colocar no GC, encontro do GC.
--   T1 o que passa a funcionar: Recepção (teste.kids2) lista cultos e registra consentimento; supervisor cadastra pessoa e coloca
--      no GC do setor; líder e discípulo cadastram pessoa; voluntário continua igual.
--   T2 o que continua recusado: discípulo e Recepção não colocam no GC; supervisor não dá papel de líder; teste.medico não lista
--      cultos; ninguém além de master/pastor/supervisor lê a fila de GC.
--   T3 nada que funcionava parou (nenhum OK do "antes" virou NEGADO no "depois").
--   T4 REVERTER: a matriz volta a ser igual à de antes.
-- =====================================================================
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_gc uuid; v_p uuid; v_antes jsonb; v_depois jsonb; v_rev jsonb; k text; c text; d text := ''; v_res text := '';
begin
  create function pg_temp.d_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.d_try(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; raise exception 'OKROLL'; exception when others then
      if sqlerrm = 'OKROLL' then return 'OK'; end if;
      if sqlerrm ~* 'PERMISSION|permiss|Sem acesso|ACCESS_DENIED' then return 'NEGADO'; end if;
      return 'ok*'; end $x$;
  create function pg_temp.d_matriz(p_ch uuid, p_gc uuid, p_p uuid) returns jsonb language plpgsql as $x$
  declare u record; v jsonb := '{}';
  begin
    for u in select ua.username, ua.auth_user_id au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_ch and cua.status = 'active'
              where ua.status = 'active' and ua.username <> 'diogo.garcia' order by ua.username loop
      perform pg_temp.d_as(u.au);
      v := v || jsonb_build_object(u.username, jsonb_build_object(
        'cultos', pg_temp.d_try(format('app.list_worship_services(%L, current_date-30, current_date+30, null)', p_ch)),
        'criarPessoa', pg_temp.d_try(format('app.create_person(%L, %L::jsonb)', p_ch, '{"full_name":"Aud X","sex":"Masculino"}')),
        'duplicado', pg_temp.d_try(format('app.v39_check_person_duplicate(%L, %L)', p_ch, 'Aud')),
        'listaPessoas', pg_temp.d_try(format('app.v39_list_people(%L)', p_ch)),
        'consent', pg_temp.d_try(format('app.record_person_consent(%L, %L, null, %L, %L, %L, null, %L, %L, %L, now(), %L)', p_ch, p_p, 'x','x','x','x','x','x','x')),
        'encaminhar', pg_temp.d_try(format('app.v39_gc_route_pending(%L)', p_ch)),
        'filaGC', pg_temp.d_try(format('app.v39_gc_routing_list(%L)', p_ch)),
        'entrarGC', pg_temp.d_try(format('app.set_growth_group_membership(%L, %L, %L, %L, %L)', p_gc, p_p, 'participant', 'active', 'auditoria')),
        'liderGC', pg_temp.d_try(format('app.set_growth_group_membership(%L, %L, %L, %L, %L)', p_gc, p_p, 'leader', 'active', 'auditoria')),
        'encontroGC', pg_temp.d_try(format('app.save_gc_meeting(%L, null, %L::jsonb, %L)', p_gc, '{"meeting_date":"2026-11-30"}', 'x'))));
    end loop;
    perform pg_temp.d_as(null);
    return v;
  end $x$;
  select id into v_gc from app.growth_groups where church_id = v_ch and name = 'GC Bela Vista';
  insert into app.people (full_name, sex, birth_date) values ('Auditoria Pessoa', 'Masculino', current_date - interval '30 years') returning id into v_p;
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_p, 'visiting');
  v_antes := pg_temp.d_matriz(v_ch, v_gc, v_p);

  -- APLICAR (identico ao _aplicar, sem begin/commit)
-- PERFIS2D-BODY-BEGIN
do $g$
begin
  if to_regprocedure('private.v39_gc_supervisor_can(uuid)') is null then raise exception 'PERFIS_2D ABORTADO: JORNADA_1 nao aplicado.'; end if;
  if to_regclass('app.access_profile_grant_log') is not null then raise exception 'PERFIS_2D ABORTADO: ja aplicado.'; end if;
end $g$;

create table app.access_profile_grant_log (
  id uuid primary key default gen_random_uuid(),
  migration text not null,
  profile_id uuid not null references app.access_profiles(id) on update restrict on delete restrict,
  permission_id uuid not null references app.permissions(id) on update restrict on delete restrict,
  created_at timestamptz not null default now()
);
alter table app.access_profile_grant_log enable row level security;
revoke all on table app.access_profile_grant_log from public, anon, authenticated;

-- 1 e 2. funções: nome OU permissão (troca de texto com conferência; o reverter faz o inverso)
do $f$
declare v_def text; t record; v_n int;
begin
  for t in select * from (values
    ('app.list_worship_services(uuid,date,date,text)',
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',p_church_id); /* PERFIS_2D */$a$),
    ('app.get_worship_service(uuid)',
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.save_worship_attendance(uuid,jsonb,text)',
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']);$a$,
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']) or app.has_permission('worship.attendance.manage',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)',
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']);$a$,
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']) or app.has_permission('people.create',p_church_id); /* PERFIS_2D */$a$),
    ('app.set_growth_group_membership(uuid,uuid,text,text,text)',
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']);$a$,
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id); /* PERFIS_2D: supervisor nos GCs do setor */$a$)
  ) x(fn, velho, novo) loop
    v_def := pg_get_functiondef(t.fn::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, t.velho, ''))) / length(t.velho);
    if v_n <> 1 then raise exception 'PERFIS_2D ABORTADO: trecho esperado em % aparece % vez(es)', t.fn, v_n; end if;
    execute replace(v_def, t.velho, t.novo);
  end loop;
end $f$;

-- 3 e 4. permissões que faltavam (só as que ainda não existem; ficam registradas)
with alvo(profile_code, perm_code) as (values
  ('disciple', 'people.create'), ('disciple', 'people.view'),
  ('leader', 'people.create'), ('leader', 'people.view'),
  ('supervisor', 'people.create'), ('supervisor', 'people.view'),
  ('volunteer', 'people.create'), ('volunteer', 'people.view'), ('volunteer', 'worship.view'), ('volunteer', 'worship.attendance.manage'),
  ('life_home_volunteer', 'people.create'), ('life_home_volunteer', 'people.view'), ('life_home_volunteer', 'worship.view'), ('life_home_volunteer', 'worship.attendance.manage'),
  ('reception', 'people.create'), ('reception', 'people.view'), ('reception', 'worship.view'), ('reception', 'worship.attendance.manage')),
novos as (
  insert into app.profile_permissions (profile_id, permission_id, effect)
  select ap.id, p.id, 'allow' from alvo a join app.access_profiles ap on ap.code = a.profile_code join app.permissions p on p.code = a.perm_code
   where not exists (select 1 from app.profile_permissions pp where pp.profile_id = ap.id and pp.permission_id = p.id)
  returning profile_id, permission_id)
insert into app.access_profile_grant_log (migration, profile_id, permission_id) select 'PERFIS_2D', profile_id, permission_id from novos;
-- PERFIS2D-BODY-END

  v_depois := pg_temp.d_matriz(v_ch, v_gc, v_p);
  -- T1
  if v_depois->'teste.kids2'->>'cultos' <> 'OK' or v_depois->'teste.kids2'->>'consent' = 'NEGADO' then raise exception 'FALHOU T1a (Recepcao): %', v_depois->'teste.kids2'; end if;
  if v_depois->'teste.supervisor'->>'criarPessoa' <> 'OK' or v_depois->'teste.supervisor'->>'entrarGC' <> 'OK' then raise exception 'FALHOU T1b (supervisor): %', v_depois->'teste.supervisor'; end if;
  if v_depois->'teste.lider55'->>'criarPessoa' <> 'OK' or v_depois->'teste.discipulo'->>'criarPessoa' <> 'OK' then raise exception 'FALHOU T1c (lider/discipulo)'; end if;
  v_res := v_res || 'T1 ok; ';
  -- T2
  if v_depois->'teste.discipulo'->>'entrarGC' = 'OK' or v_depois->'teste.kids2'->>'entrarGC' = 'OK' then raise exception 'FALHOU T2a: discipulo/recepcao colocou no GC'; end if;
  if v_depois->'teste.supervisor'->>'liderGC' = 'OK' then raise exception 'FALHOU T2b: supervisor deu papel de lider'; end if;
  if v_depois->'teste.medico'->>'cultos' = 'OK' and v_antes->'teste.medico'->>'cultos' <> 'OK' then raise exception 'FALHOU T2c: medico passou a listar cultos'; end if;
  for k in select jsonb_object_keys(v_depois) loop
    if v_depois->k->>'filaGC' = 'OK' and k not in ('teste.pastor1', 'teste.supervisor') then raise exception 'FALHOU T2d: % leu a fila', k; end if;
  end loop;
  v_res := v_res || 'T2 ok; ';
  -- T3 nada parou
  for k in select jsonb_object_keys(v_antes) loop
    for c in select jsonb_object_keys(v_antes->k) loop
      if v_antes->k->>c = 'OK' and v_depois->k->>c <> 'OK' then d := d || k || '.' || c || '; '; end if;
    end loop;
  end loop;
  if d <> '' then raise exception 'FALHOU T3 (parou de funcionar): %', d; end if;
  v_res := v_res || 'T3 ok (nada parou); ';
  -- o que mudou (para o relatório)
  for k in select jsonb_object_keys(v_antes) loop
    for c in select jsonb_object_keys(v_antes->k) loop
      if v_antes->k->>c <> v_depois->k->>c then d := d || k || '.' || c || ' ' || (v_antes->k->>c) || '->' || (v_depois->k->>c) || '; '; end if;
    end loop;
  end loop;
  v_res := v_res || 'MUDOU: ' || d || ' ';

  -- REVERTER (identico ao _reverter, sem begin/commit)
-- PERFIS2D-REV-BEGIN
do $f$
declare v_def text; t record;
begin
  for t in select * from (values
    ('app.list_worship_services(uuid,date,date,text)',
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',p_church_id); /* PERFIS_2D */$a$),
    ('app.get_worship_service(uuid)',
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.save_worship_attendance(uuid,jsonb,text)',
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']);$a$,
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']) or app.has_permission('worship.attendance.manage',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)',
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']);$a$,
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']) or app.has_permission('people.create',p_church_id); /* PERFIS_2D */$a$),
    ('app.set_growth_group_membership(uuid,uuid,text,text,text)',
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']);$a$,
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id); /* PERFIS_2D: supervisor nos GCs do setor */$a$)
  ) x(fn, velho, novo) loop
    v_def := pg_get_functiondef(t.fn::regprocedure);
    if position(t.novo in v_def) > 0 then execute replace(v_def, t.novo, t.velho); end if;
  end loop;
end $f$;
delete from app.profile_permissions pp using app.access_profile_grant_log g
 where g.migration = 'PERFIS_2D' and pp.profile_id = g.profile_id and pp.permission_id = g.permission_id;
-- PERFIS2D-REV-END

  v_rev := pg_temp.d_matriz(v_ch, v_gc, v_p);
  if v_rev <> v_antes then raise exception 'FALHOU T4: reverter nao voltou a matriz'; end if;
  v_res := v_res || '| T4 ok (REVERTER ok)';
  raise exception 'TESTE PERFIS_2D CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
