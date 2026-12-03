-- RECEP_1 (03/12/2026, decisão do Diogo): a Recepção deixa de ser módulo adicional.
-- Motivo: o perfil Recepção tinha 5 funções e 4 delas já vêm no Voluntário base (todo usuário tem):
--   worship.view, worship.attendance.manage, people.view, people.create. A única a mais era events.view.
-- O que faz (nada é apagado; tudo fica em private.recep1_backup para o RECEP_1_reverter.sql):
--   1. events.view (Visualizar eventos) passa para o Voluntário base.
--   2. As atribuições ativas do perfil Recepção são encerradas (valid_until = agora).
--   3. A Recepção sai do padrão das equipes (ministry_default_profiles.is_active = false) e das opções do cadastro (show_in_signup = false).
--   4. O módulo adicional Recepção e o perfil Recepção são inativados, com motivo na descrição.
-- Não mexe em equipe de ministério, nas funções "Recepção" que a igreja criou dentro de um ministério, nem em pedidos já decididos.
-- Rodar RECEP_1_teste_rollback.sql antes. Verificação no fim.

begin;

do $a$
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
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select
  (select not is_active from app.access_profiles where code = 'reception' and church_id is null) as perfil_inativo,
  (select not is_active from app.access_modules where code = 'reception') as modulo_inativo,
  not exists (select 1 from app.user_profile_assignments u join app.access_profiles ap on ap.id = u.profile_id
               where ap.code = 'reception' and (u.valid_until is null or u.valid_until > now())) as sem_atribuicao_ativa,
  exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id join app.permissions p on p.id = pp.permission_id
           where ap.code = 'volunteer' and ap.church_id is null and p.code = 'events.view' and pp.effect = 'allow') as base_ve_eventos;
