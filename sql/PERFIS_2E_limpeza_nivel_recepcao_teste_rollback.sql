-- =====================================================================
-- PERFIS_2E · TESTE COM ROLLBACK (rodar inteiro; termina em ERRO de propósito, nada fica gravado). Requer o PERFIS_2D aplicado.
--   Matriz antes x depois (usuários de teste de Matão): cultos, cadastrar pessoa, duplicado, consentimento, ALTERAR pessoa,
--   salvar culto, salvar evento, encaminhar, colocar no GC, encontro do GC.
--   T1 o que deve sair: teste.medico (nível Voluntário + Profissional de saúde) não cadastra nem altera pessoa; ninguém só pelo
--      nível Voluntário altera pessoa; Recepção não altera pessoa nem salva evento.
--   T2 o que deve continuar: Recepção (teste.kids2) e Voluntário (teste.voluntario) listam cultos e cadastram pessoa; discípulo,
--      líder, supervisor e pastor iguais a antes.
--   T3 REVERTER: a matriz volta a ser igual à de antes.
-- =====================================================================
do $t$
declare v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_gc uuid; v_p uuid; v_antes jsonb; v_depois jsonb; v_rev jsonb; k text; c text; d text := ''; v_res text := '';
begin
  create function pg_temp.e_as(p uuid) returns void language sql as $x$
    select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true),
           set_config('request.jwt.claim.sub', coalesce(p::text, ''), true) $x$;
  create function pg_temp.e_try(p_sql text) returns text language plpgsql as $x$
    begin execute 'select (' || p_sql || ')'; raise exception 'OKROLL'; exception when others then
      if sqlerrm = 'OKROLL' then return 'OK'; end if;
      if sqlerrm ~* 'PERMISSION|permiss|Sem acesso|ACCESS_DENIED' then return 'NEGADO'; end if;
      return 'ok*'; end $x$;
  create function pg_temp.e_matriz(p_ch uuid, p_gc uuid, p_p uuid) returns jsonb language plpgsql as $x$
  declare u record; v jsonb := '{}';
  begin
    for u in select ua.username, ua.auth_user_id au from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_ch and cua.status = 'active'
              where ua.status = 'active' and ua.username <> 'diogo.garcia' order by ua.username loop
      perform pg_temp.e_as(u.au);
      v := v || jsonb_build_object(u.username, jsonb_build_object(
        'cultos', pg_temp.e_try(format('app.list_worship_services(%L, current_date-30, current_date+30, null)', p_ch)),
        'criarPessoa', pg_temp.e_try(format('app.create_person(%L, %L::jsonb)', p_ch, '{"full_name":"Aud X","sex":"Masculino"}')),
        'duplicado', pg_temp.e_try(format('app.v39_check_person_duplicate(%L, %L)', p_ch, 'Aud')),
        'consent', pg_temp.e_try(format('app.record_person_consent(%L, %L, null, %L, %L, %L, null, %L, %L, %L, now(), %L)', p_ch, p_p, 'x','x','x','x','x','x','x')),
        'alterarPessoa', pg_temp.e_try(format('app.update_person(%L, %L, null, %L::jsonb)', p_ch, p_p, '{"notes":"aud"}')),
        'salvarCulto', pg_temp.e_try(format('app.save_worship_service(%L, null, %L::jsonb, %L)', p_ch, '{}', 'x')),
        'salvarEvento', pg_temp.e_try(format('app.v39_save_church_event(%L, null, %L::jsonb)', p_ch, '{}')),
        'encaminhar', pg_temp.e_try(format('app.v39_gc_route_pending(%L)', p_ch)),
        'entrarGC', pg_temp.e_try(format('app.set_growth_group_membership(%L, %L, %L, %L, %L)', p_gc, p_p, 'participant', 'active', 'auditoria')),
        'encontroGC', pg_temp.e_try(format('app.save_gc_meeting(%L, null, %L::jsonb, %L)', p_gc, '{"meeting_date":"2026-11-30"}', 'x'))));
    end loop;
    perform pg_temp.e_as(null);
    return v;
  end $x$;
  select id into v_gc from app.growth_groups where church_id = v_ch and name = 'GC Bela Vista';
  insert into app.people (full_name, sex, birth_date) values ('Auditoria Pessoa', 'Masculino', current_date - interval '30 years') returning id into v_p;
  insert into app.church_people (church_id, person_id, status) values (v_ch, v_p, 'visiting');
  v_antes := pg_temp.e_matriz(v_ch, v_gc, v_p);

  -- APLICAR (identico ao _aplicar, sem begin/commit)
-- PERFIS2E-BODY-BEGIN
do $g$
begin
  if to_regclass('app.access_profile_grant_log') is null then raise exception 'PERFIS_2E ABORTADO: aplique antes o PERFIS_2D.'; end if;
  if to_regclass('app.access_profile_revoke_log') is not null then raise exception 'PERFIS_2E ABORTADO: ja aplicado.'; end if;
end $g$;

create table app.access_profile_revoke_log (
  id uuid primary key default gen_random_uuid(),
  migration text not null,
  profile_id uuid not null references app.access_profiles(id) on update restrict on delete restrict,
  permission_id uuid not null references app.permissions(id) on update restrict on delete restrict,
  effect text,
  requires_additional_authorization boolean,
  original_created_at timestamptz,
  original_created_by uuid,
  reason text not null,
  created_at timestamptz not null default now()
);
alter table app.access_profile_revoke_log enable row level security;
revoke all on table app.access_profile_revoke_log from public, anon, authenticated;

with alvo(profile_code, perm_code, motivo) as (
  select 'volunteer_level', p.code, 'Nível Voluntário sozinho não libera módulos (PERFIS_2); o acesso vem do perfil'
    from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id and ap.code = 'volunteer_level' join app.permissions p on p.id = pp.permission_id
  union all
  select 'reception', x, 'Recepção: ver cultos e eventos, presença e cadastro de visitante; criar/editar fica com a Secretaria'
    from unnest(array['events.create', 'events.update', 'events.participants.manage', 'events.financial.report',
                      'worship.create', 'worship.update', 'worship.assignments.manage', 'worship.financial.report']) x),
sai as (
  select pp.*, a.motivo from alvo a join app.access_profiles ap on ap.code = a.profile_code join app.permissions p on p.code = a.perm_code
    join app.profile_permissions pp on pp.profile_id = ap.id and pp.permission_id = p.id),
reg as (
  insert into app.access_profile_revoke_log (migration, profile_id, permission_id, effect, requires_additional_authorization, original_created_at, original_created_by, reason)
  select 'PERFIS_2E', profile_id, permission_id, effect, requires_additional_authorization, created_at, created_by, motivo from sai
  returning profile_id, permission_id)
delete from app.profile_permissions pp using reg where pp.profile_id = reg.profile_id and pp.permission_id = reg.permission_id;
-- PERFIS2E-BODY-END

  v_depois := pg_temp.e_matriz(v_ch, v_gc, v_p);
  -- T1
  if v_depois->'teste.medico'->>'criarPessoa' = 'OK' or v_depois->'teste.medico'->>'alterarPessoa' = 'OK' then raise exception 'FALHOU T1a (medico): %', v_depois->'teste.medico'; end if;
  if v_depois->'teste.voluntario'->>'alterarPessoa' = 'OK' or v_depois->'teste.kids2'->>'alterarPessoa' = 'OK' then raise exception 'FALHOU T1b: voluntario/recepcao altera pessoa'; end if;
  if v_depois->'teste.kids2'->>'salvarEvento' = 'OK' then raise exception 'FALHOU T1c: recepcao salva evento'; end if;
  v_res := v_res || 'T1 ok; ';
  -- T2
  if v_depois->'teste.kids2'->>'cultos' <> 'OK' or v_depois->'teste.kids2'->>'criarPessoa' <> 'OK' then raise exception 'FALHOU T2a (recepcao): %', v_depois->'teste.kids2'; end if;
  if v_depois->'teste.voluntario'->>'cultos' <> 'OK' or v_depois->'teste.voluntario'->>'criarPessoa' <> 'OK' then raise exception 'FALHOU T2b (voluntario): %', v_depois->'teste.voluntario'; end if;
  for k in select unnest(array['teste.discipulo', 'teste.lider55', 'teste.supervisor', 'teste.pastor1', 'clariceduarte']) loop
    if (v_antes->k) is distinct from (v_depois->k) then raise exception 'FALHOU T2c: % mudou: % -> %', k, v_antes->k, v_depois->k; end if;
  end loop;
  v_res := v_res || 'T2 ok; ';
  for k in select jsonb_object_keys(v_antes) loop
    for c in select jsonb_object_keys(v_antes->k) loop
      if v_antes->k->>c <> v_depois->k->>c then d := d || k || '.' || c || ' ' || (v_antes->k->>c) || '->' || (v_depois->k->>c) || '; '; end if;
    end loop;
  end loop;
  v_res := v_res || 'MUDOU: ' || d || ' ';

  -- REVERTER (identico ao _reverter, sem begin/commit)
-- PERFIS2E-REV-BEGIN
insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization, created_at, created_by)
select r.profile_id, r.permission_id, coalesce(r.effect, 'allow'), coalesce(r.requires_additional_authorization, false), coalesce(r.original_created_at, now()), r.original_created_by
  from app.access_profile_revoke_log r
 where r.migration = 'PERFIS_2E'
   and not exists (select 1 from app.profile_permissions pp where pp.profile_id = r.profile_id and pp.permission_id = r.permission_id);
-- PERFIS2E-REV-END

  v_rev := pg_temp.e_matriz(v_ch, v_gc, v_p);
  if v_rev <> v_antes then raise exception 'FALHOU T3: reverter nao voltou a matriz'; end if;
  v_res := v_res || '| T3 ok (REVERTER ok)';
  raise exception 'TESTE PERFIS_2E CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
