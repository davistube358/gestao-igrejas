-- =====================================================================
-- GC_VIS_3 · APLICAR — visitante do GC cadastrado por quem faz a chamada, sem horário (evangelismo do GC)
-- Pedido do Diogo (12/12/2026): atalho "Visitante do GC" na tela do GC, sem horário, para o discípulo
-- (ex.: Isadora, participante do GC São Judas - Mulheres) cadastrar quem conheceu no evangelismo.
--
-- Hoje: app.v39_save_person cria a pessoa e chama app.set_growth_group_membership, que exige
-- gcs.manage_memberships (líder). Para a participante o banco devolvia PERMISSION_DENIED
-- ("Sem permissao para gerir este papel") em QUALQUER horário, até pela chamada no dia do encontro.
--
-- Agora: pessoa NOVA, origem "visita GC", situação ativa, no GC ativo em que quem cadastra tem
-- gcs.attendance.manage (faz a chamada) e não gerencia participantes → entra como participante do GC
-- por private.v39_gc_vis_vinculo. Todos os outros casos seguem exatamente como antes.
-- Não muda: visitante do culto (janela VISITA_JANELA_1), "membro GC" (quem já participa: só a
-- liderança), transferência, encerramento, outro GC (recusado), pessoa que já tem GC.
-- Nada é apagado. Rodar ANTES o GC_VIS_3_teste_rollback.sql. Não aplicar sem aprovação do Diogo.
-- Reverter: GC_VIS_3_reverter.sql
-- =====================================================================
do $g3$
declare
  d text; n int;
  anc text := 'perform app.set_growth_group_membership(v_gc, v_id, ''participant'', v_mst, ''Atualizado no app'');';
  novo text := 'if not (v_novo and private.v39_gc_vis_vinculo(p_church_id, v_gc, v_id, p_person->>''origem'', v_mst)) then perform app.set_growth_group_membership(v_gc, v_id, ''participant'', v_mst, ''Atualizado no app''); end if; /* GC_VIS_3 */';
begin
  -- 1) função nova --------------------------------------------------------------------------------
  execute $f$
  create or replace function private.v39_gc_vis_vinculo(p_church_id uuid, p_gc uuid, p_person uuid, p_origem text, p_status text)
   returns boolean
   language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id();
  begin
    /* GC_VIS_3: visitante NOVO cadastrado no GC (origem visita GC) por quem faz a chamada do GC entra como
       participante, sem horário. Devolve false quando não se aplica: aí segue app.set_growth_group_membership. */
    if v_actor is null or p_church_id is null or p_gc is null or p_person is null then return false; end if;
    if lower(btrim(coalesce(p_origem, ''))) <> 'visita gc' or coalesce(p_status, '') <> 'active' then return false; end if;
    if private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])
       or private.v39_gc_pode(p_gc, 'gcs.manage_memberships') then return false; end if;   -- liderança: caminho de sempre
    if not exists (select 1 from app.growth_groups g where g.id = p_gc and g.church_id = p_church_id and g.status = 'active') then return false; end if;
    if not private.v39_gc_pode(p_gc, 'gcs.attendance.manage') then return false; end if;   -- só quem faz a chamada deste GC
    if exists (select 1 from app.growth_group_memberships m where m.person_id = p_person and m.ended_at is null) then return false; end if;
    if not exists (select 1 from app.church_people cp
                    where cp.church_id = p_church_id and cp.person_id = p_person and cp.ended_at is null
                      and cp.created_by = v_actor and cp.created_at >= now() - interval '10 minutes') then return false; end if;   -- só o cadastro que esta pessoa acabou de criar
    insert into app.growth_group_memberships(growth_group_id, person_id, role_type, status, started_at, notes, created_by, updated_by)
    values (p_gc, p_person, 'participant', 'active', current_date, 'GC_VIS_3: visitante cadastrado no GC', v_actor, v_actor);
    return true;
  end $q$;
  $f$;
  revoke all on function private.v39_gc_vis_vinculo(uuid, uuid, uuid, text, text) from public, anon, authenticated;

  -- 2) v39_save_person: troca por âncora ----------------------------------------------------------------
  d := pg_get_functiondef('app.v39_save_person(uuid, jsonb)'::regprocedure);
  if position('GC_VIS_3' in d) > 0 then
    raise notice 'GC_VIS_3: v39_save_person já tinha GC_VIS_3';
  else
    n := (length(d) - length(replace(d, anc, ''))) / length(anc);
    if n <> 1 then raise exception 'GC_VIS_3: âncora encontrada % vez(es) em v39_save_person', n; end if;
    execute replace(d, anc, novo);
  end if;

  -- 3) verificação ------------------------------------------------------------------------------------
  if position('GC_VIS_3' in pg_get_functiondef('app.v39_save_person(uuid, jsonb)'::regprocedure)) = 0 then
    raise exception 'GC_VIS_3: v39_save_person sem a marca';
  end if;
  if has_function_privilege('authenticated', 'private.v39_gc_vis_vinculo(uuid, uuid, uuid, text, text)', 'execute') then
    raise exception 'GC_VIS_3: authenticated não pode executar private.v39_gc_vis_vinculo';
  end if;
  raise notice 'GC_VIS_3 aplicado: private.v39_gc_vis_vinculo criada; v39_save_person com GC_VIS_3';
end $g3$;
