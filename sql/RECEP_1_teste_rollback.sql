-- RECEP_1_teste_rollback: roda o RECEP_1 e o reverter dentro de uma transação e desfaz tudo no fim (raise exception).
-- Gerado a partir de RECEP_1_aplicar.sql e RECEP_1_reverter.sql (mesmo corpo). Resultado esperado:
-- A foto compara sem updated_at (o gatilho set_updated_at grava a hora de cada mudança).
--   ERROR: P0001: TESTE RECEP_1 CONCLUIDO (nada foi gravado): R0 ... R5
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_kids text := '92f79bd6-20bd-401d-af06-826e62dcd843';    -- Teste Novo Kids (tinha Recepção)
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735';     -- Teste Voluntário (só nível Voluntário + base)
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_antes text; v_depois text; v_r text; v_res text := ''; c text;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  create function pg_temp.foto() returns text language sql as $x$
    select md5(concat_ws('|',
      (select (to_jsonb(ap) - 'updated_at')::text from app.access_profiles ap where ap.code = 'reception' and ap.church_id is null),
      (select (to_jsonb(am) - 'updated_at')::text from app.access_modules am where am.code = 'reception'),
      (select jsonb_agg((to_jsonb(s) - 'updated_at') order by s.id)::text from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id where ap.code = 'reception'),
      (select jsonb_agg((to_jsonb(m) - 'updated_at') order by m.id)::text from app.ministry_default_profiles m join app.access_profiles ap on ap.id = m.profile_id where ap.code = 'reception'),
      (select jsonb_agg((to_jsonb(u) - 'updated_at') order by u.id)::text from app.user_profile_assignments u join app.access_profiles ap on ap.id = u.profile_id where ap.code = 'reception'),
      (select jsonb_agg(p.code order by p.code)::text from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id join app.permissions p on p.id = pp.permission_id where ap.code = 'volunteer' and ap.church_id is null)))
  $x$;

  -- R0: antes — Kids tem as 5 funções da Recepção; Voluntário não vê eventos
  foreach c in array array['events.view','people.create','people.view','worship.attendance.manage','worship.view'] loop
    v_r := pg_temp.g_como(v_kids, format('select app.has_permission(%L, %L::uuid)::text', c, v_ch));
    if v_r <> 'true' then raise exception 'FALHOU R0 (Kids antes, %): %', c, v_r; end if;
  end loop;
  v_r := pg_temp.g_como(v_vol, format('select app.has_permission(%L, %L::uuid)::text', 'events.view', v_ch));
  if v_r <> 'false' then raise exception 'FALHOU R0 (Voluntário antes já via eventos): %', v_r; end if;
  v_antes := pg_temp.foto();
  v_res := v_res || 'R0 antes ok; ';

  -- aplica (mesmo corpo do RECEP_1_aplicar.sql)
  execute $q$do $a$
declare
  v_rec uuid; v_vol uuid; v_ev uuid; v_motivo text := 'RECEP_1 (03/12/2026): funções já cobertas pelo Voluntário base + ver eventos';
begin
  select id into v_rec from app.access_profiles where code = 'reception' and church_id is null;
  select id into v_vol from app.access_profiles where code = 'volunteer' and church_id is null;
  select id into v_ev from app.permissions where code = 'events.view' and is_active;
  if v_rec is null or v_vol is null or v_ev is null then raise exception 'RECEP_1: perfil reception/volunteer ou permissão events.view não encontrado'; end if;
  if to_regclass('private.recep1_backup') is not null then raise exception 'RECEP_1 já foi aplicado (private.recep1_backup existe)'; end if;

  create table private.recep1_backup (tabela text not null, id uuid not null, antes jsonb, criado boolean not null default false, em timestamptz not null default now());
  revoke all on private.recep1_backup from public, anon, authenticated;

  -- 1. events.view no Voluntário base
  if not exists (select 1 from app.profile_permissions where profile_id = v_vol and permission_id = v_ev) then
    with i as (insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
               values (v_vol, v_ev, 'allow', false) returning id)
    insert into private.recep1_backup (tabela, id, criado) select 'profile_permissions', id, true from i;
  end if;

  -- 2. atribuições ativas da Recepção
  insert into private.recep1_backup (tabela, id, antes)
    select 'user_profile_assignments', u.id, to_jsonb(u) from app.user_profile_assignments u
     where u.profile_id = v_rec and (u.valid_until is null or u.valid_until > now());
  update app.user_profile_assignments set valid_until = greatest(valid_from, now())
   where profile_id = v_rec and (valid_until is null or valid_until > now());

  -- 3. padrão das equipes e opções do cadastro
  insert into private.recep1_backup (tabela, id, antes)
    select 'ministry_default_profiles', m.id, to_jsonb(m) from app.ministry_default_profiles m where m.profile_id = v_rec and m.is_active;
  update app.ministry_default_profiles set is_active = false, updated_at = now() where profile_id = v_rec and is_active;

  insert into private.recep1_backup (tabela, id, antes)
    select 'access_profile_signup', s.id, to_jsonb(s) from app.access_profile_signup s where s.profile_id = v_rec and s.show_in_signup;
  update app.access_profile_signup set show_in_signup = false, updated_at = now() where profile_id = v_rec and show_in_signup;

  -- 4. módulo e perfil
  insert into private.recep1_backup (tabela, id, antes)
    select 'access_modules', gen_random_uuid(), to_jsonb(am) from app.access_modules am where am.code = 'reception' and am.is_active;
  update app.access_modules set is_active = false where code = 'reception' and is_active;

  insert into private.recep1_backup (tabela, id, antes) select 'access_profiles', ap.id, to_jsonb(ap) from app.access_profiles ap where ap.id = v_rec;
  update app.access_profiles set is_active = false, updated_at = now(),
         description = coalesce(description, '') || ' — Inativado: ' || v_motivo
   where id = v_rec;
end $a$$q$;

  -- R1: Kids continua com as 5 funções (agora pelo base); Voluntário passa a ver eventos
  foreach c in array array['events.view','people.create','people.view','worship.attendance.manage','worship.view'] loop
    v_r := pg_temp.g_como(v_kids, format('select app.has_permission(%L, %L::uuid)::text', c, v_ch));
    if v_r <> 'true' then raise exception 'FALHOU R1 (Kids depois, %): %', c, v_r; end if;
  end loop;
  v_r := pg_temp.g_como(v_vol, format('select app.has_permission(%L, %L::uuid)::text', 'events.view', v_ch));
  if v_r <> 'true' then raise exception 'FALHOU R1 (Voluntário depois não vê eventos): %', v_r; end if;
  v_res := v_res || 'R1 ninguém perde, base vê eventos; ';

  -- R2: perfil, módulo, padrão de equipe, cadastro e atribuições
  if exists (select 1 from app.access_profiles where code = 'reception' and church_id is null and is_active) then raise exception 'FALHOU R2 perfil ativo'; end if;
  if exists (select 1 from app.access_modules where code = 'reception' and is_active) then raise exception 'FALHOU R2 módulo ativo'; end if;
  if exists (select 1 from app.ministry_default_profiles m join app.access_profiles ap on ap.id = m.profile_id where ap.code = 'reception' and m.is_active) then raise exception 'FALHOU R2 padrão de equipe'; end if;
  if exists (select 1 from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id where ap.code = 'reception' and s.show_in_signup) then raise exception 'FALHOU R2 cadastro'; end if;
  if exists (select 1 from app.user_profile_assignments u join app.access_profiles ap on ap.id = u.profile_id where ap.code = 'reception' and (u.valid_until is null or u.valid_until > now())) then raise exception 'FALHOU R2 atribuição ativa'; end if;
  if (select count(*) from app.user_profile_assignments u join app.access_profiles ap on ap.id = u.profile_id where ap.code = 'reception') = 0 then raise exception 'FALHOU R2 atribuições apagadas'; end if;
  v_res := v_res || 'R2 inativado sem apagar; ';

  -- R3: telas — cadastro sem Recepção; Módulos e níveis (master) sem Recepção, com os outros 3 adicionais
  v_r := app.edge_signup_profiles(v_ch)::text;
  if v_r like '%"reception"%' then raise exception 'FALHOU R3 cadastro ainda oferece Recepção'; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_access_modules_get(%L::uuid)::text', v_ch));
  if v_r like 'X:%' or v_r like '%"reception"%' then raise exception 'FALHOU R3 Módulos e níveis: %', left(v_r, 80); end if;
  if v_r not like '%"secretary"%' or v_r not like '%"treasury"%' or v_r not like '%"health_professional"%' then raise exception 'FALHOU R3 adicionais sumiram'; end if;
  v_res := v_res || 'R3 telas sem Recepção; ';

  -- R4: aplicar de novo é recusado
  begin
    execute $q$do $a$
declare
  v_rec uuid; v_vol uuid; v_ev uuid; v_motivo text := 'RECEP_1 (03/12/2026): funções já cobertas pelo Voluntário base + ver eventos';
begin
  select id into v_rec from app.access_profiles where code = 'reception' and church_id is null;
  select id into v_vol from app.access_profiles where code = 'volunteer' and church_id is null;
  select id into v_ev from app.permissions where code = 'events.view' and is_active;
  if v_rec is null or v_vol is null or v_ev is null then raise exception 'RECEP_1: perfil reception/volunteer ou permissão events.view não encontrado'; end if;
  if to_regclass('private.recep1_backup') is not null then raise exception 'RECEP_1 já foi aplicado (private.recep1_backup existe)'; end if;

  create table private.recep1_backup (tabela text not null, id uuid not null, antes jsonb, criado boolean not null default false, em timestamptz not null default now());
  revoke all on private.recep1_backup from public, anon, authenticated;

  -- 1. events.view no Voluntário base
  if not exists (select 1 from app.profile_permissions where profile_id = v_vol and permission_id = v_ev) then
    with i as (insert into app.profile_permissions (profile_id, permission_id, effect, requires_additional_authorization)
               values (v_vol, v_ev, 'allow', false) returning id)
    insert into private.recep1_backup (tabela, id, criado) select 'profile_permissions', id, true from i;
  end if;

  -- 2. atribuições ativas da Recepção
  insert into private.recep1_backup (tabela, id, antes)
    select 'user_profile_assignments', u.id, to_jsonb(u) from app.user_profile_assignments u
     where u.profile_id = v_rec and (u.valid_until is null or u.valid_until > now());
  update app.user_profile_assignments set valid_until = greatest(valid_from, now())
   where profile_id = v_rec and (valid_until is null or valid_until > now());

  -- 3. padrão das equipes e opções do cadastro
  insert into private.recep1_backup (tabela, id, antes)
    select 'ministry_default_profiles', m.id, to_jsonb(m) from app.ministry_default_profiles m where m.profile_id = v_rec and m.is_active;
  update app.ministry_default_profiles set is_active = false, updated_at = now() where profile_id = v_rec and is_active;

  insert into private.recep1_backup (tabela, id, antes)
    select 'access_profile_signup', s.id, to_jsonb(s) from app.access_profile_signup s where s.profile_id = v_rec and s.show_in_signup;
  update app.access_profile_signup set show_in_signup = false, updated_at = now() where profile_id = v_rec and show_in_signup;

  -- 4. módulo e perfil
  insert into private.recep1_backup (tabela, id, antes)
    select 'access_modules', gen_random_uuid(), to_jsonb(am) from app.access_modules am where am.code = 'reception' and am.is_active;
  update app.access_modules set is_active = false where code = 'reception' and is_active;

  insert into private.recep1_backup (tabela, id, antes) select 'access_profiles', ap.id, to_jsonb(ap) from app.access_profiles ap where ap.id = v_rec;
  update app.access_profiles set is_active = false, updated_at = now(),
         description = coalesce(description, '') || ' — Inativado: ' || v_motivo
   where id = v_rec;
end $a$$q$;
    raise exception 'FALHOU R4 aplicou duas vezes';
  exception when others then
    if sqlerrm not like '%já foi aplicado%' then raise exception 'FALHOU R4: %', sqlerrm; end if;
  end;
  v_res := v_res || 'R4 não aplica duas vezes; ';

  -- R5: reverter volta idêntico
  execute $q$do $r$
begin
  if to_regclass('private.recep1_backup') is null then raise exception 'RECEP_1 não está aplicado (private.recep1_backup não existe)'; end if;

  update app.access_profiles ap set is_active = (b.antes->>'is_active')::boolean, description = b.antes->>'description'
    from private.recep1_backup b where b.tabela = 'access_profiles' and b.id = ap.id;

  update app.access_modules am set is_active = (b.antes->>'is_active')::boolean
    from private.recep1_backup b where b.tabela = 'access_modules' and am.code = b.antes->>'code';

  update app.access_profile_signup s set show_in_signup = (b.antes->>'show_in_signup')::boolean
    from private.recep1_backup b where b.tabela = 'access_profile_signup' and b.id = s.id;

  update app.ministry_default_profiles m set is_active = (b.antes->>'is_active')::boolean
    from private.recep1_backup b where b.tabela = 'ministry_default_profiles' and b.id = m.id;

  update app.user_profile_assignments u set valid_until = (b.antes->>'valid_until')::timestamptz
    from private.recep1_backup b where b.tabela = 'user_profile_assignments' and b.id = u.id;

  delete from app.profile_permissions pp using private.recep1_backup b
   where b.tabela = 'profile_permissions' and b.criado and b.id = pp.id;

  drop table private.recep1_backup;
end $r$$q$;
  v_depois := pg_temp.foto();
  if v_depois is distinct from v_antes then raise exception 'FALHOU R5 reverter não volta idêntico'; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.has_permission(%L, %L::uuid)::text', 'events.view', v_ch));
  if v_r <> 'false' then raise exception 'FALHOU R5 base ainda vê eventos: %', v_r; end if;
  v_res := v_res || 'R5 reverter volta idêntico';

  raise exception 'TESTE RECEP_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
