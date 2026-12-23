do $t$
declare
  c uuid; ch2 uuid; um uuid; ul uuid; uv uuid; pm uuid; pl uuid; pv uuid; gc uuid; gc2 uuid; j jsonb; g jsonb; ok text := '';
  pln uuid; cyc uuid; obj uuid; est uuid; met uuid; acl uuid; acg uuid; enc uuid; mat uuid;
begin
  -- contas reais (só ids): líder de GC sem perfil pastor/master, master da mesma igreja e um voluntário sem liderança
  select cua.church_id, ua.auth_user_id, ua.person_id, gm.growth_group_id into c, ul, pl, gc
    from app.growth_group_memberships gm join app.growth_groups g on g.id = gm.growth_group_id and g.status = 'active'
    join app.user_accounts ua on ua.person_id = gm.person_id and ua.status = 'active'
    join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = g.church_id and cua.status = 'active'
   where gm.role_type = 'leader' and gm.status = 'active' and gm.ended_at is null
     and not exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                      where a.church_user_access_id = cua.id and p.code in ('master','pastor','supervisor'))
     and exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                  join app.church_user_access x on x.id = a.church_user_access_id and x.church_id = cua.church_id and x.status = 'active'
                  where p.code = 'master') limit 1;
  select ua.auth_user_id, ua.person_id into um, pm from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
    join app.user_profile_assignments a on a.church_user_access_id = cua.id join app.access_profiles p on p.id = a.profile_id and p.code = 'master'
   where cua.church_id = c and cua.status = 'active' limit 1;
  select ua.auth_user_id, ua.person_id into uv, pv from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
   where cua.church_id = c and cua.status = 'active' and ua.person_id is not null
     and not exists (select 1 from app.user_profile_assignments a join app.access_profiles p on p.id = a.profile_id
                      where a.church_user_access_id = cua.id and p.code in ('master','pastor','supervisor','leader'))
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = ua.person_id and m.status = 'active' and m.role_type <> 'participant')
     and not exists (select 1 from app.ministries m where ua.person_id in (m.leader_person_id, m.assistant_person_id))
     and not exists (select 1 from app.ministry_memberships m where m.person_id = ua.person_id and m.status = 'active' and m.membership_type <> 'volunteer')
     and not exists (select 1 from app.growth_group_sectors s where s.pastor_person_id = ua.person_id)
     and not exists (select 1 from app.growth_group_sector_supervisors s where s.person_id = ua.person_id and s.ended_at is null) limit 1;
  select id into gc2 from app.growth_groups g where g.church_id = c and g.status = 'active' and g.id <> gc
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = g.id and m.person_id in (pl, pv) and m.status = 'active') limit 1;
  select id into ch2 from app.churches where id <> c limit 1;
  if um is null or ul is null or uv is null or gc is null or gc2 is null then
    raise exception 'PLAN_5: sem usuarios de teste (um=% ul=% uv=% gc2=%)', um is not null, ul is not null, uv is not null, gc2 is not null; end if;

  -- dados antigos migrados: nada fica sem estratégia
  if exists (select 1 from app.sp_actions where strategy_id is null) or exists (select 1 from app.sp_goals where strategy_id is null)
     or exists (select 1 from app.sp_objectives where strategy_id is not null)
     or exists (select 1 from app.sp_strategies where status = 'active' and objective_id is null and id in (select strategy_id from app.sp_actions)) then
    raise exception 'B1 migracao incompleta'; end if;
  ok := ok || ' B1';

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  pln := app.v39_sp_save(c, 'plano', null, jsonb_build_object('titulo','TESTE plano5','inicio',current_date - 70,'fim',current_date + 200));
  cyc := app.v39_sp_ciclo_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque','rascunho',true));
  cyc := app.v39_sp_ciclo_save(c, 'ciclo', cyc, jsonb_build_object('titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque 2'));
  obj := app.v39_sp_ciclo_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'titulo','TESTE objetivo'));
  est := app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','TESTE estrategia','pedido','Formar duplas','areas',jsonb_build_array(jsonb_build_object('tipo','church'))));
  met := app.v39_sp_ciclo_save(c, 'meta', null, jsonb_build_object('estrategiaId',est,'titulo','Duplas','fonte','manual','meta',60,'periodo','cycle'));
  acl := app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','Treinar','responsavelId',pm,'prazo',current_date + 5));
  mat := app.v39_sp_ciclo_save(c, 'material', null, jsonb_build_object('cicloId',cyc,'titulo','Livro','tipo','book','semana',1));
  j := app.v39_sp_ciclo(c, pln, cyc);
  g := j->'estrategias'->0;
  if j->'ciclos'->0->>'situacao' <> 'draft' or j->'ciclos'->0->>'orientacoes' <> 'porque 2' or g->>'pedido' <> 'Formar duplas'
     or jsonb_array_length(g->'metas') <> 1 or jsonb_array_length(g->'acoes') <> 1 or j->'materiais'->0->>'tipo' <> 'book'
     or j->'objetivos'->0->'estrategias'->0->>'id' <> est::text then raise exception 'M1 leitura do gestor: %', j; end if;
  perform app.v39_sp_save(c, 'acao', acl, jsonb_build_object('objetivoId',obj,'estrategiaId',est,'titulo','Treinar 2','responsavelId',pm,'prazo',current_date + 5));
  if app.v39_sp_ciclo(c, pln, cyc)->'estrategias'->0->'acoes'->0->>'titulo' <> 'Treinar 2' then raise exception 'M2 edicao antiga perdeu o vinculo'; end if;
  j := app.v39_sp_plan(c, pln);
  select x into g from jsonb_array_elements(j->'estrategias') x where x->>'id' = est::text;
  if g->>'cicloId' <> cyc::text or g->'objetivos'->0->>'id' <> obj::text or jsonb_array_length(g->'objetivos'->0->'metas') <> 1
     or jsonb_array_length(g->'objetivos'->0->'acoes') <> 1 or g->'objetivos'->0->'metas'->0->>'estrategiaId' <> est::text
     or jsonb_array_length(j->'objetivos') < 1 then raise exception 'M3 tela atual: %', g; end if;
  ok := ok || ' M1 M2 M3';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  set local role authenticated;
  begin perform app.v39_sp_ciclo(c, pln); raise exception 'L1 lider leu plano nao publicado';
  exception when others then if sqlerrm like 'L1%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','x')); raise exception 'L2 lider gravou em rascunho';
  exception when others then if sqlerrm like 'L2%' then raise; end if; end;

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  if (app.v39_sp_preview(c, pln)->>'entregas')::int <> 1 then raise exception 'P1 previa sem a acao'; end if;
  perform app.v39_sp_publish(c, pln);
  perform app.v39_sp_ciclo_save(c, 'ciclo', cyc, jsonb_build_object('titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 100,'orientacoes','porque 2','rascunho',false));
  enc := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'titulo','Acompanhamento','tipo','meeting','data',current_date + 7,'veIgreja',true));
  ok := ok || ' L1 L2 P1';

  -- líder do GC: combinado, ação do grupo, concluir, registro da reunião
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  set local role authenticated;
  perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','a','compromete','b','precisa','c'));
  perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','a2','compromete','b','precisa','c'));
  acg := app.v39_sp_ciclo_save(c, 'acao_grupo', null, jsonb_build_object('grupoId',gc,'estrategiaId',est,'titulo','Formar 2 duplas','semanal',true));
  perform app.v39_sp_status(c, 'acao', acg, 'done');
  perform app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','Do formulario completo','responsavelId',pl,
    'areas', jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_ciclo_save(c, 'acao', null, jsonb_build_object('estrategiaId',est,'titulo','x','responsavelId',pl,
    'areas', jsonb_build_array(jsonb_build_object('tipo','gc','id',gc2)))); raise exception 'G7 lider criou acao de outro GC';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  perform app.v39_sp_ciclo_save(c, 'reuniao_grupo', null, jsonb_build_object('grupoId',gc,'eventoId',enc,'obs','foi bem'));
  j := app.v39_sp_ciclo(c, pln);
  select x into g from jsonb_array_elements(j->'grupos') x where x->>'id' = gc::text;
  if g->'combinado'->>'espera' <> 'a2' or g->'acoes'->0->>'situacao' <> 'done' or g->'acoes'->0->>'responsavelId' <> pl::text
     or g->'registros'->0->>'obs' <> 'foi bem' or (g->'registros'->0->'retrato'->>'concluidas')::int <> 1 or not (g->>'lidero')::boolean
     or jsonb_array_length(j->'encontros') <> 1 then raise exception 'G1 grupo do lider: %', j; end if;
  if exists (select 1 from jsonb_array_elements(j->'grupos') x where x->>'id' = gc2::text) then raise exception 'G2 lider viu outro GC'; end if;
  begin perform app.v39_sp_ciclo_save(c, 'acao_grupo', null, jsonb_build_object('grupoId',gc2,'estrategiaId',est,'titulo','x')); raise exception 'G3 lider gravou em outro GC';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'titulo','x')); raise exception 'G4 lider criou objetivo';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','x')); raise exception 'G5 lider criou estrategia';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform 1 from app.sp_group_agreements; raise exception 'G6 leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || ' G1 G2 G3 G4 G5 G6 G7';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', uv, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uv::text, true);
  set local role authenticated;
  begin perform app.v39_sp_ciclo_save(c, 'combinado', null, jsonb_build_object('grupoId',gc,'cicloId',cyc,'espera','x')); raise exception 'V1 voluntario gravou';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_ciclo_save(c, 'acao_grupo', acg, jsonb_build_object('titulo','x')); raise exception 'V2 voluntario editou';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  j := app.v39_sp_ciclo(c, pln);
  if exists (select 1 from jsonb_array_elements(j->'grupos') x where jsonb_array_length(x->'registros') > 0 or (x->>'lidero')::boolean) then
    raise exception 'V3 voluntario viu registro de reuniao: %', j->'grupos'; end if;
  ok := ok || ' V1 V2 V3';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  if ch2 is not null then
    begin perform app.v39_sp_ciclo(ch2, pln); raise exception 'X1 leu por outra igreja';
    exception when others then if sqlerrm like 'X1%' then raise; end if; end;
    ok := ok || ' X1';
  end if;
  j := app.v39_sp_panel(c, pln, cyc);
  if (j->'acoes'->>'total')::int <> 3 or (j->'acoes'->>'concluidas')::int <> 1 or jsonb_array_length(j->'metas') <> 1 then
    raise exception 'N1 painel: %', j; end if;
  ok := ok || ' N1';

  perform app.v39_sp_status(c, 'estrategia', est, 'cancelled', 'teste');
  reset role;
  if exists (select 1 from app.sp_actions where strategy_id = est and status <> 'cancelled')
     or exists (select 1 from app.sp_goals where strategy_id = est and status <> 'cancelled')
     or (select status from app.sp_objectives where id = obj) <> 'active' then raise exception 'C1 exclusao da estrategia'; end if;
  set local role authenticated;
  est := app.v39_sp_ciclo_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'cicloId',cyc,'objetivoId',obj,'titulo','Outra'));
  perform app.v39_sp_status(c, 'objetivo', obj, 'cancelled', 'teste');
  reset role;
  if (select status from app.sp_strategies where id = est) <> 'cancelled' then raise exception 'C2 exclusao do objetivo'; end if;
  ok := ok || ' C1 C2';

  raise exception 'TESTE PLAN_5 CONCLUIDO (nada foi gravado):%', ok;
end $t$;
