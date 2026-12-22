-- PLAN_3: teste com rollback (gerado: aplicar + casos). Termina em exceção; nada é gravado.
begin;
-- PLAN_3: excluir estratégia ou objetivo leva junto objetivos, metas e ações abaixo (antes continuavam ativos e gerando lembrete).
-- Troca só app.v39_sp_status.
create or replace function app.v39_sp_status(p_church_id uuid, p_entidade text, p_id uuid, p_status text, p_motivo text default null, p_resultado text default null)
returns void language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_ger boolean; v_acc uuid := app.current_user_account_id(); v_me uuid; a app.sp_actions; v_tab text; v_motivo text := nullif(btrim(p_motivo), '');
begin
  perform private.v39_sp_gate(p_church_id);
  v_ger := private.v39_sp_manage(p_church_id); v_me := private.v39_sp_person();
  if p_status in ('cancelled','blocked') and v_motivo is null then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  perform set_config('app.sp_reason', coalesce(v_motivo, ''), true);
  if p_entidade = 'acao' then
    select * into a from app.sp_actions where id = p_id and church_id = p_church_id;
    if a.id is null then perform app.raise_domain_error('NOT_FOUND', 'Acao nao encontrada'); end if;
    if not (v_ger or private.v39_sp_leads(p_church_id, 'action', p_id)
        or (p_status <> 'cancelled' and coalesce(a.responsible_person_id = v_me or v_me = any (a.participant_ids), false))) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao nesta acao'); end if;
    if exists (select 1 from app.sp_objectives o join app.sp_plans p on p.id = o.plan_id
          where o.id = a.objective_id and p.status in ('closed','cancelled')) then perform app.raise_domain_error('PLAN_CLOSED', 'Planejamento encerrado'); end if;
    if p_status = 'done' and exists (select 1 from app.sp_actions d where d.id = any (a.depends_on) and d.status not in ('done','cancelled')) then
      perform app.raise_domain_error('DEPENDENCY_PENDING', 'Conclua antes as acoes das quais esta depende'); end if;
    update app.sp_actions set status = p_status, status_reason = v_motivo, actual_result = coalesce(nullif(btrim(p_resultado), ''), actual_result),
      done_at = case when p_status = 'done' then now() end, updated_at = now(), updated_by = v_acc where id = p_id;
    return;
  end if;
  if p_entidade = 'compromisso' then
    if p_status not in ('planned','cancelled') then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
    update app.sp_events set status = p_status, status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where id = p_id and church_id = p_church_id and (v_ger or created_by = v_acc);
    if not found then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao neste compromisso'); end if;
    return;
  end if;
  if not v_ger then perform app.raise_domain_error('PERMISSION_DENIED', 'Somente quem define o planejamento'); end if;
  v_tab := case p_entidade when 'plano' then 'sp_plans' when 'ciclo' then 'sp_cycles' when 'material' then 'sp_materials'
    when 'objetivo' then 'sp_objectives' when 'meta' then 'sp_goals' when 'estrategia' then 'sp_strategies' end;
  -- publicar e encerrar têm função própria: aqui só cancelar
  if v_tab is null or p_status <> 'cancelled' then perform app.raise_domain_error('STATUS_INVALID', 'Situacao invalida'); end if;
  execute format('update app.%I set status = $1, status_reason = $2, updated_at = now(), updated_by = $3 where id = $4 and church_id = $5 and status <> ''closed''', v_tab)
    using p_status, v_motivo, v_acc, p_id, p_church_id;
  if not found then perform app.raise_domain_error('NOT_FOUND', 'Item nao encontrado ou encerrado'); end if;
  -- excluir um nível leva junto o que está abaixo dele (nada é apagado; o histórico registra cada item)
  if p_entidade = 'estrategia' then
    update app.sp_objectives set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where strategy_id = p_id and church_id = p_church_id and status = 'active';
  end if;
  if p_entidade in ('estrategia','objetivo') then
    update app.sp_goals set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status = 'active' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
    update app.sp_actions set status = 'cancelled', status_reason = v_motivo, updated_at = now(), updated_by = v_acc
     where church_id = p_church_id and status <> 'cancelled' and objective_id in (select id from app.sp_objectives
       where church_id = p_church_id and case when p_entidade = 'estrategia' then strategy_id = p_id else id = p_id end);
  end if;
end $f$;

notify pgrst, 'reload schema';

do $t$
declare
  c uuid; ch2 uuid; um uuid; ul uuid; uv uuid; pm uuid; pl uuid; pv uuid; gc uuid; gc2 uuid;
  pln uuid; cic uuid; obj uuid; met uuid; est uuid; ac1 uuid; ac2 uuid; acl uuid; ev1 uuid; evr uuid; mat uuid; rep uuid;
  j jsonb; n int; ok text := '';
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
  if um is null or ul is null or uv is null or gc is null then raise exception 'PLAN_3: sem usuarios de teste (um=% ul=% uv=%)', um is not null, ul is not null, uv is not null; end if;

  -- o que já existia continua ligado
  if exists (select 1 from app.sp_strategies where plan_id is null) or exists (select 1 from app.sp_objectives where strategy_id is null)
     or exists (select 1 from app.sp_actions where objective_id is null)
     or exists (select 1 from app.sp_objectives o join app.sp_strategies s on s.id = o.strategy_id where s.plan_id <> o.plan_id) then
    raise exception 'T15 migracao deixou item solto'; end if;
  ok := ok || ' T15';

  -- como master
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  pln := app.v39_sp_save(c, 'plano', null, jsonb_build_object('titulo','TESTE plano','inicio',current_date - 40,'fim',current_date + 200,'proposito','p'));
  cic := app.v39_sp_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','TESTE ciclo','inicio',current_date - 10,'fim',current_date + 60));
  mat := app.v39_sp_save(c, 'material', null, jsonb_build_object('cicloId',cic,'titulo','TESTE material','obrigatorio',true,'url','https://exemplo.test'));
  est := app.v39_sp_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'titulo','TESTE estrategia','areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'titulo','sem estrategia')); raise exception 'T0 objetivo sem estrategia';
  exception when others then if sqlerrm not like '%STRATEGY_INVALID%' then raise; end if; end;
  obj := app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'cicloId',cic,'titulo','TESTE objetivo'));
  met := app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','Participacao em GC','fonte','gc_participation','meta',500,'linhaBase',0));
  foreach j in array array['"active_members"','"net_growth"','"unique_visitors"','"culto_attendance"','"gc_attendance"','"leaders_formed"','"manual"']::jsonb[] loop
    perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','m','fonte',j#>>'{}','meta',10,'periodo','monthly'));
  end loop;
  ac1 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',obj,'titulo','A1','responsavelId',pl,'prazo',current_date - 9,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  ac2 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',obj,'titulo','A2','responsavelId',pm,'prazo',current_date + 1,'dependeDe',jsonb_build_array(ac1)));
  ev1 := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'cicloId',cic,'titulo','TESTE reuniao','tipo','meeting','modoData','relative','dias',15,'inicio','19:00','veLideres',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  evr := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'titulo','TESTE restrito','data',current_date + 5));
  j := app.v39_sp_preview(c, pln);
  if (j->>'compromissos')::int <> 2 or (j->>'entregas')::int <> 2 or (j->>'restritos')::int <> 1 then raise exception 'T1 previa: %', j; end if;
  ok := ok || ' T1';

  -- rascunho invisível ao líder
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  if jsonb_array_length(app.v39_sp_calendar(c, current_date - 30, current_date + 90)) <> 0 or jsonb_array_length(app.v39_sp_plans(c)) <> 0 then raise exception 'T2 rascunho vazou'; end if;
  ok := ok || ' T2';

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  j := app.v39_sp_publish(c, pln);
  if (app.v39_sp_publish(c, pln)->>'avisos')::int <> 0 then raise exception 'T3 publicacao nao idempotente'; end if;
  ok := ok || ' T3(avisos=' || (j->>'avisos') || ')';
  begin perform app.v39_sp_save(c, 'meta', met, jsonb_build_object('titulo','Participacao em GC','fonte','gc_participation','meta',600,'linhaBase',0)); raise exception 'T4 meta mudou sem motivo';
  exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
  perform app.v39_sp_save(c, 'meta', met, jsonb_build_object('titulo','Participacao em GC','fonte','gc_participation','meta',600,'linhaBase',0,'motivoAlteracao','revisao'));
  ok := ok || ' T4';

  -- líder: vê só o que é dele, cria dentro da sua área, não mexe em meta
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  j := app.v39_sp_calendar(c, current_date - 30, current_date + 90);
  if not exists (select 1 from jsonb_array_elements(j) x where x->>'id' = ev1::text) or exists (select 1 from jsonb_array_elements(j) x where x->>'id' = evr::text) then raise exception 'T5 visibilidade lider: %', j; end if;
  ok := ok || ' T5';
  j := app.v39_sp_plan(c, pln);
  if (j->>'gerencia')::boolean then raise exception 'T6 lider gerencia'; end if;
  acl := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',obj,'titulo','do lider','responsavelId',pl,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_save(c, 'meta', met, '{"titulo":"x","meta":1}'); raise exception 'T6 lider alterou meta';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  if gc2 is not null then
    begin perform app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',obj,'titulo','fora','responsavelId',pl,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc2)))); raise exception 'T6 lider criou em outro GC';
    exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  end if;
  begin perform app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','igreja','data',current_date,'veIgreja',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc)))); raise exception 'T6 lider publicou para a igreja';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  perform app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','do lider','data',current_date + 3,'veAreas',true,'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc))));
  begin perform app.v39_sp_panel(c, pln); raise exception 'T6 lider viu o painel';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  ok := ok || ' T6';
  perform app.v39_sp_read_material(c, mat);
  begin perform app.v39_sp_status(c, 'acao', ac1, 'cancelled'); raise exception 'T7 cancelou sem motivo';
  exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
  rep := app.v39_sp_report(c, ac1, '{"progresso":"50","resultados":"andando"}');
  begin perform app.v39_sp_review(c, rep, 'approved'); raise exception 'T7 aprovou a propria';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  ok := ok || ' T7';

  -- voluntário sem vínculo de liderança: nada restrito, nada de líderes, nada de escrita
  perform set_config('request.jwt.claims', json_build_object('sub', uv, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uv::text, true);
  j := app.v39_sp_calendar(c, current_date - 30, current_date + 90);
  if exists (select 1 from jsonb_array_elements(j) x where x->>'id' in (evr::text, ev1::text)) then raise exception 'T8 voluntario ve restrito: %', j; end if;
  begin perform app.v39_sp_save(c, 'plano', null, '{"titulo":"x","inicio":"2027-01-01","fim":"2027-12-31"}'); raise exception 'T8 voluntario criou plano';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin execute 'select count(*) from app.sp_events' into n; raise exception 'T8 leu a tabela direto';
  exception when insufficient_privilege then null; end;
  ok := ok || ' T8';
  if ch2 is not null then
    begin perform app.v39_sp_save(ch2, 'plano', null, '{"titulo":"x","inicio":"2027-01-01","fim":"2027-12-31"}'); raise exception 'T9 outra igreja';
    exception when others then if sqlerrm not like '%ACCESS_DENIED%' and sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  if ch2 is not null then
    begin perform app.v39_sp_plan(ch2, pln); raise exception 'T9 plano de outra igreja';
    exception when others then if sqlerrm not like '%ACCESS_DENIED%' and sqlerrm not like '%NOT_FOUND%' then raise; end if; end;
  end if;
  ok := ok || ' T9';
  begin perform app.v39_sp_status(c, 'acao', ac2, 'done'); raise exception 'T10 dependencia ignorada';
  exception when others then if sqlerrm not like '%DEPENDENCY_PENDING%' then raise; end if; end;
  perform app.v39_sp_review(c, rep, 'adjust', 'detalhar');
  perform app.v39_sp_status(c, 'acao', ac1, 'done', null, 'feito');
  perform app.v39_sp_status(c, 'acao', ac2, 'done');
  perform app.v39_sp_status(c, 'compromisso', ev1, 'cancelled', 'chuva');
  perform app.v39_sp_goal_value(c, (select (x->>'id')::uuid from jsonb_array_elements(app.v39_sp_plan(c, pln)->'estrategias'->0->'objetivos'->0->'metas') x where x->>'fonte' = 'manual'), current_date, 7);
  begin perform app.v39_sp_save(c, 'acao', ac1, jsonb_build_object('titulo','A1','responsavelId',pl,'dependeDe',jsonb_build_array(ac2),'areas',jsonb_build_array(jsonb_build_object('tipo','gc','id',gc)))); raise exception 'T10 ciclo aceito';
  exception when others then if sqlerrm not like '%DEPENDENCY_CYCLE%' then raise; end if; end;
  begin perform app.v39_sp_save(c, 'estrategia', gen_random_uuid(), jsonb_build_object('planoId',pln,'titulo','x')); raise exception 'T10 editou inexistente';
  exception when others then if sqlerrm not like '%NOT_FOUND%' then raise; end if; end;
  ev1 := app.v39_sp_save(c, 'compromisso', null, jsonb_build_object('planoId',pln,'titulo','TESTE lembrete','data',(now() at time zone 'America/Sao_Paulo')::date,
      'inicio',to_char((now() at time zone 'America/Sao_Paulo') - interval '1 minute','HH24:MI'),'lembretes',jsonb_build_array(0)));
  ok := ok || ' T10';
  j := app.v39_sp_panel(c, pln);
  if (j->'acoes'->>'total')::int <> 3 or (j->'acoes'->>'concluidas')::int <> 2 then raise exception 'T11 painel: %', j->'acoes'; end if;
  ok := ok || ' T11 metas=' || (select string_agg((x->>'fonte') || ':' || coalesce(x->>'realizado','-'), ',') from jsonb_array_elements(j->'metas') x);
  n := jsonb_array_length(app.v39_sp_options(c)->'areas');
  j := app.v39_sp_preview(c, pln);
  reset role;
  perform private.v39_sp_lembretes();
  select count(*) into n from app.sp_notified where ref_id = ev1 and kind like 'lembrete:%';
  if n < 1 then raise exception 'T14 lembrete do compromisso nao saiu'; end if;
  if exists (select 1 from app.notifications where notification_type = 'planning' and priority <> 'normal') then raise exception 'T14 prioridade'; end if;
  ok := ok || ' T14';
  -- T16: excluir leva junto o que está abaixo
  set local role authenticated;
  declare e2 uuid; o2 uuid; o3 uuid; m2 uuid; a3 uuid; a4 uuid; a5 uuid;
  begin
    e2 := app.v39_sp_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'titulo','TESTE estrategia 2'));
    o2 := app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'estrategiaId',e2,'titulo','TESTE objetivo 2'));
    o3 := app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','TESTE objetivo 3'));
    m2 := app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',o2,'titulo','m2','fonte','manual','meta',10));
    a3 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',o2,'titulo','A3','responsavelId',pm,'prazo',current_date - 1));
    a4 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',o3,'titulo','A4','responsavelId',pm,'prazo',current_date - 1));
    begin perform app.v39_sp_status(c, 'estrategia', e2, 'cancelled', null); raise exception 'T16 sem motivo';
    exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
    perform app.v39_sp_status(c, 'estrategia', e2, 'cancelled', 'engano');
    perform app.v39_sp_status(c, 'objetivo', o3, 'cancelled', 'engano');
    reset role;
    if (select status from app.sp_objectives where id = o2) <> 'cancelled' or (select status from app.sp_goals where id = m2) <> 'cancelled'
       or (select count(*) from app.sp_actions where id in (a3, a4) and status = 'cancelled') <> 2 then raise exception 'T16 cascata'; end if;
    if (select status from app.sp_objectives where id = obj) <> 'active' or (select status from app.sp_strategies where id = est) <> 'active'
       or exists (select 1 from app.sp_actions where id in (ac1, ac2) and status = 'cancelled') then raise exception 'T16 levou item de fora'; end if;
    -- ação excluída pode ser restaurada
    set local role authenticated;
    perform app.v39_sp_status(c, 'acao', ac2, 'cancelled', 'engano');
    perform app.v39_sp_status(c, 'acao', ac2, 'pending');
    reset role;
    if (select status from app.sp_actions where id = ac2) <> 'pending' then raise exception 'T16 restaurar'; end if;
  end;
  ok := ok || ' T16';
  set local role authenticated;
  perform app.v39_sp_close(c, 'ciclo', cic, 'fim do ciclo', 'aprendi');
  perform app.v39_sp_close(c, 'plano', pln, 'fim do plano');
  begin perform app.v39_sp_save(c, 'ciclo', null, jsonb_build_object('planoId',pln,'titulo','x','inicio',current_date,'fim',current_date)); raise exception 'T12 alterou encerrado';
  exception when others then if sqlerrm not like '%PLAN_CLOSED%' then raise; end if; end;
  if app.v39_sp_panel(c, pln)->>'retratoDe' is null or app.v39_sp_plan(c, pln)->'plano'->'retrato' is null then raise exception 'T12 sem retrato'; end if;
  if not (app.v39_my_menu(c)->'chaves'->>'planejamento')::boolean then raise exception 'T12 menu'; end if;
  ok := ok || ' T12';

  reset role;
  select count(*) into n from app.sp_history; if n = 0 then raise exception 'T13 sem historico'; end if;
  perform private.v39_sp_lembretes();
  if private.v39_sp_lembretes() <> 0 then raise exception 'T13 lembrete repetido'; end if;
  ok := ok || ' T13 hist=' || n;

  raise exception 'TESTE PLAN_3 CONCLUIDO (nada foi gravado):%', ok;
end $t$;
rollback;
