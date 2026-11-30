-- =====================================================================
-- PERFIS_2E · Nível Voluntário sem permissões e Recepção enxuta · APLICAR
-- 30/11/2026 · aprovado pelo Diogo ("Sim, aplicar") sobre a matriz de níveis e perfis da auditoria (AUDITORIA_PERFIS_2_acessos.md):
--  - Nível Voluntário: sozinho não libera módulos (desenho do PERFIS_2). Saem as 11 permissões marcadas em teste (consultar,
--    cadastrar, ALTERAR pessoa e foto; criar culto, evento e escala), que valiam para todo voluntário (inclusive Profissional de
--    saúde). Quem cadastra visitante recebe pelo perfil (Voluntário, Voluntário Lar de Vida, Recepção; PERFIS_2D).
--  - Recepção: fica com ver cultos e eventos, presença no culto e cadastro/consulta de pessoa. Saem criar/editar culto e evento,
--    escala do culto, participantes do evento e financeiro operacional (ficam com a Secretaria).
-- Nada se perde: cada permissão retirada fica em app.access_profile_revoke_log (com o efeito e a data original); o reverter devolve.
-- Requer o PERFIS_2D aplicado. VALIDACAO: PERFIS_2E_limpeza_nivel_recepcao_teste_rollback.sql
-- Reverter: PERFIS_2E_limpeza_nivel_recepcao_reverter.sql
-- =====================================================================
begin;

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

commit;

-- VERIFICACAO (deve dar tudo true)
select not exists (select 1 from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id where ap.code = 'volunteer_level') as nivel_voluntario_vazio,
  (select string_agg(p.code, ',' order by p.code) from app.profile_permissions pp join app.access_profiles ap on ap.id = pp.profile_id and ap.code = 'reception'
     join app.permissions p on p.id = pp.permission_id) = 'events.view,people.create,people.view,worship.attendance.manage,worship.view' as recepcao_enxuta;
