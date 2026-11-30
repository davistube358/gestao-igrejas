-- =====================================================================
-- PERFIS_2D · Regras e acessos de antes no modelo de nível + perfil · APLICAR
-- 30/11/2026 · pedido do Diogo: "faça uma análise em todas as regras e acessos criados antes deste modelo de perfil… garanta que
-- os acessos e regras sejam mantidos, preencha os perfis e níveis com os acessos necessários".
-- Auditoria (matriz com rollback, usuários de teste) achou:
--  1. Cultos, presença no culto e consentimento (LGPD) conferem o NOME do perfil (master, pastor, secretary, volunteer). O perfil
--     novo Recepção (com permissão de Cultos) era recusado. -> passa a valer também a PERMISSÃO (nome OU permissão; nada sai).
--  2. Supervisor não conseguia colocar a pessoa no GC (set_growth_group_membership), o que quebrava o "supervisor libera" do
--     encaminhamento (ENCAMINHA_GC_1) e o "direcionar ao GC" de antes. -> supervisor nos GCs do setor dele, com os mesmos papéis
--     do líder (participante e anfitrião).
--  3. Cadastro de pessoa (create_person) exige people.create. Discípulo, Líder, Supervisor e os perfis Voluntário, Voluntário Lar
--     de Vida e Recepção não tinham: o cadastro de visitante (regra de antes: "visitantes" e GC) era recusado. -> recebem
--     people.create e people.view (busca de duplicado). people.view não abre nada novo para discípulo/líder/supervisor: a lista
--     de pessoas (v39_list_people) já é deles pelo nome. people.update NÃO é dado: update_person não confere a regra das 48 horas.
--  4. Voluntário, Voluntário Lar de Vida e Recepção: worship.view e worship.attendance.manage (cultos e presença do visitante).
-- Cada permissão nova fica registrada em app.access_profile_grant_log (o reverter tira só as que este script deu).
-- VALIDACAO: PERFIS_2D_acessos_legados_teste_rollback.sql · Reverter: PERFIS_2D_acessos_legados_reverter.sql
-- =====================================================================
begin;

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

commit;

-- VERIFICACAO (deve dar tudo true)
select (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app'
          and p.proname in ('list_worship_services', 'get_worship_service', 'save_worship_attendance', 'record_person_consent', 'set_growth_group_membership')
          and pg_get_functiondef(p.oid) like '%PERFIS_2D%') = 5 as funcoes,
       exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id join app.permissions p on p.id = pp.permission_id
                where ap.code = 'supervisor' and p.code = 'people.create') as permissoes;
