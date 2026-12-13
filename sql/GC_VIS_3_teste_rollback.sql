-- =====================================================================
-- GC_VIS_3 · TESTE COM ROLLBACK — aplica o GC_VIS_3 e testa na Viver Church; termina com erro de propósito
-- ("TESTE GC_VIS_3 CONCLUIDO (nada foi gravado)") e nada fica gravado.
--   T1 participante (Isadora, GC São Judas - Mulheres) cadastra visitante do GC fora do encontro -> ok, participante ativo, origem visita GC
--   T2 participante, visitante do culto fora da janela -> continua VISITOR_REGISTRATION_CLOSED (só se a janela estiver fechada agora)
--   T3 participante tenta visitante em OUTRO GC -> recusado (como antes)
--   T4 participante cadastra "membro GC" (quem já participa) -> continua recusado (só a liderança)
--   T5 líder do GC cadastra visitante do GC -> ok pelo caminho de sempre (sem a nota GC_VIS_3)
--   T6 função nova fora do alcance de authenticated
-- =====================================================================
begin;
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

do $t$
declare
  v_ch  uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc  uuid := '30b7872c-72ba-46a3-9141-0cfc0d02dab8';   -- GC São Judas - Mulheres
  v_out uuid := '1f9227fb-545c-4e14-b5f2-d8bbadbc2e6b';   -- outro GC
  v_isa uuid := 'd80c8a76-6bc4-42f7-a976-a47f1f3cd02c';   -- Isadora (participante)
  v_lid uuid := '368b1836-70c2-41e0-8484-461671164e4b';   -- líder do GC
  r jsonb; v_pid uuid; v_txt text; v_res text := '';
  base jsonb := jsonb_build_object('tipo','Visitante','status','Em visita','sexo','Feminino','aceitaVisita','Sim',
                                   'endereco','Rua Teste','numero','10','bairro','Centro','cidade','Matão/SP','soGC',true);
begin
  -- T1
  perform set_config('request.jwt.claims', json_build_object('sub',(select auth_user_id from app.user_accounts where id=v_isa),'role','authenticated')::text, true);
  r := app.v39_save_person(v_ch, base || jsonb_build_object('id','pT1','nome','Teste Gcvis Tres Um','fone','16990000001','gcId',v_gc,'origem','visita GC'));
  select p.id into v_pid from app.people p where p.full_name = 'Teste Gcvis Tres Um';
  if not exists (select 1 from app.growth_group_memberships m where m.person_id=v_pid and m.growth_group_id=v_gc and m.role_type='participant'
                  and m.status='active' and m.ended_at is null and m.notes like 'GC_VIS_3%') then raise exception 'T1 FALHOU: sem vínculo GC_VIS_3'; end if;
  select coalesce(registration_origin,'')||'/'||coalesce(registration_growth_group_id::text,'') into v_txt from app.church_people where person_id=v_pid and church_id=v_ch;
  v_res := v_res || 'T1 ok (' || v_txt || '); ';

  -- T2
  if private.v39_visita_janela_aberta(v_ch) then
    v_res := v_res || 'T2 pulado (janela aberta agora); ';
  else
    begin
      r := app.v39_save_person(v_ch, base || jsonb_build_object('id','pT2','nome','Teste Gcvis Tres Dois','fone','16990000002','origem','visita igreja'));
      raise exception 'T2 FALHOU: gravou visitante do culto fora da janela';
    exception when others then
      if sqlerrm like 'T2 FALHOU%' then raise; end if;
      if sqlerrm not like '%VISITOR_REGISTRATION_CLOSED%' then raise exception 'T2 FALHOU: erro inesperado %', sqlerrm; end if;
      v_res := v_res || 'T2 ok (bloqueado); ';
    end;
  end if;

  -- T3
  begin
    r := app.v39_save_person(v_ch, base || jsonb_build_object('id','pT3','nome','Teste Gcvis Tres Tres','fone','16990000003','gcId',v_out,'origem','visita GC'));
    raise exception 'T3 FALHOU: gravou visitante em outro GC';
  exception when others then
    if sqlerrm like 'T3 FALHOU%' then raise; end if;
    v_res := v_res || 'T3 ok (' || left(sqlerrm, 40) || '); ';
  end;

  -- T4
  begin
    r := app.v39_save_person(v_ch, base || jsonb_build_object('id','pT4','nome','Teste Gcvis Tres Quatro','fone','16990000004','gcId',v_gc,
                                                        'tipo','Membro','status','Ativo','origem','membro GC'));
    raise exception 'T4 FALHOU: participante incluiu membro no GC';
  exception when others then
    if sqlerrm like 'T4 FALHOU%' then raise; end if;
    v_res := v_res || 'T4 ok (' || left(sqlerrm, 40) || '); ';
  end;

  -- T5
  perform set_config('request.jwt.claims', json_build_object('sub',(select auth_user_id from app.user_accounts where id=v_lid),'role','authenticated')::text, true);
  r := app.v39_save_person(v_ch, base || jsonb_build_object('id','pT5','nome','Teste Gcvis Tres Cinco','fone','16990000005','gcId',v_gc,'origem','visita GC'));
  select p.id into v_pid from app.people p where p.full_name = 'Teste Gcvis Tres Cinco';
  if not exists (select 1 from app.growth_group_memberships m where m.person_id=v_pid and m.growth_group_id=v_gc and m.status='active'
                  and m.ended_at is null and coalesce(m.notes,'') not like 'GC_VIS_3%') then raise exception 'T5 FALHOU: líder sem vínculo pelo caminho de sempre'; end if;
  v_res := v_res || 'T5 ok; ';

  -- T6
  if has_function_privilege('authenticated', 'private.v39_gc_vis_vinculo(uuid, uuid, uuid, text, text)', 'execute') then raise exception 'T6 FALHOU'; end if;
  v_res := v_res || 'T6 ok';

  raise exception 'TESTE GC_VIS_3 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
