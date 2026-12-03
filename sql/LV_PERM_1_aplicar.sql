-- LV_PERM_1_aplicar (03/12/2026): cada um vê só o Lar de Vida que lhe cabe.
-- Como era: app.v39_list_life_home (private.v39_list_life_home__d5raw) devolvia TODAS as casas da igreja, com visitas e observações,
--   para qualquer pessoa com acesso à igreja. A tela escondia parte, mas os dados chegavam ao aparelho.
-- Como fica (regra nova private.v39_lv_pode_ver, usada na leitura):
--   master e pastor: todas as casas da igreja;
--   supervisor: casas das pessoas dos GCs do seu setor (mesma regra da liberação, private.v39_lv_supervisor_can);
--   líder e co-líder: casas do seu GC (GC de origem da casa ou GC atual da pessoa);
--   quem visita (discípulo ou voluntário do Lar de Vida): só as casas em que é ou foi o responsável.
--   Os demais não recebem nenhuma casa.
-- Nada muda na gravação (app.v39_save_life_home) nem na máscara LGPD (app.v39_list_life_home continua chamando a mesma função).
-- Reverter: sql/LV_PERM_1_reverter.sql (volta a função antiga, guardada em private.lvperm1_backup).

begin;

do $a$
declare
  v_def text; v_novo text;
  v_de   text := $p$left join app.people rp on rp.id = a.responsible_person_id), '[]'::jsonb);$p$;
  v_para text := $p$left join app.people rp on rp.id = a.responsible_person_id where private.v39_lv_pode_ver(p_church_id, j.id)), '[]'::jsonb); /* LV_PERM_1 */$p$;
begin
  if to_regclass('private.lvperm1_backup') is not null then raise exception 'LV_PERM_1 já está aplicado'; end if;
  v_def := pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_de, ''))) / length(v_de) <> 1 then
    raise exception 'LV_PERM_1: private.v39_list_life_home__d5raw mudou (trecho do final não encontrado uma única vez)';
  end if;

  create table private.lvperm1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
  revoke all on private.lvperm1_backup from public, anon, authenticated;
  insert into private.lvperm1_backup (fname, def) values ('private.v39_list_life_home__d5raw(uuid)', v_def);

  -- 1. regra: quem pode ver esta casa do Lar de Vida
  execute $ddl$
    create function private.v39_lv_pode_ver(p_church_id uuid, p_journey_id uuid) returns boolean
    language sql stable security definer set search_path to 'pg_catalog', 'app', 'auth' as $f$
      select exists (
        select 1 from app.life_home_journeys j
         where j.id = p_journey_id and j.church_id = p_church_id
           and app.v39_has_church_access(p_church_id)
           and (
             private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
             or private.v39_lv_supervisor_can(p_church_id, j.person_id)
             or (j.source_growth_group_id is not null
                 and (private.has_active_gc_membership(j.source_growth_group_id, array['leader', 'co_leader'])
                      or private.v39_gc_supervisor_can(j.source_growth_group_id)))
             or exists (select 1 from app.growth_group_memberships m
                         where m.person_id = j.person_id and m.status = 'active' and m.ended_at is null
                           and private.has_active_gc_membership(m.growth_group_id, array['leader', 'co_leader']))
             or exists (select 1 from app.life_home_assignments x
                         where x.journey_id = j.id and x.responsible_person_id = private.current_person_id())
           ))
    $f$
  $ddl$;
  execute 'revoke all on function private.v39_lv_pode_ver(uuid, uuid) from public, anon, authenticated';
  execute $ddl$ comment on function private.v39_lv_pode_ver(uuid, uuid) is
    'LV_PERM_1: master/pastor todas; supervisor do setor; líder/co-líder do GC; quem visita só as suas casas.' $ddl$;

  -- 2. a leitura passa a filtrar pela regra (depois de pegar a casa mais recente de cada pessoa)
  v_novo := replace(v_def, v_de, v_para);
  execute v_novo;
end $a$;

commit;

-- VERIFICACAO (tudo deve dar true)
select to_regprocedure('private.v39_lv_pode_ver(uuid,uuid)') is not null as regra_criada,
       pg_get_functiondef('private.v39_list_life_home__d5raw(uuid)'::regprocedure) like '%v39_lv_pode_ver%' as leitura_filtrada,
       pg_get_functiondef('app.v39_list_life_home(uuid)'::regprocedure) like '%v39_lgpd_mascarar%' as mascara_lgpd_mantida,
       (select count(*) from private.lvperm1_backup) = 1 as copia_guardada;
