
do $t$
declare
  c uuid; ch2 uuid; um uuid; ul uuid; uv uuid; pm uuid; pl uuid; pv uuid; gc uuid; gc2 uuid; mi uuid;
  pln uuid; obj uuid; met uuid; est uuid; ac1 uuid; rv uuid; rv2 uuid; j jsonb; mes text := to_char(current_date, 'YYYY-MM'); ok text := '';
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
  if um is null or ul is null or uv is null or gc is null then raise exception 'PLAN_4: sem usuarios de teste (um=% ul=% uv=%)', um is not null, ul is not null, uv is not null; end if;

  select id into mi from app.ministries where church_id = c limit 1;
  if mi is null then raise exception 'PLAN_4: igreja de teste sem ministerio'; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  pln := app.v39_sp_save(c, 'plano', null, jsonb_build_object('titulo','TESTE plano4','inicio',current_date - 70,'fim',current_date + 200));
  est := app.v39_sp_save(c, 'estrategia', null, jsonb_build_object('planoId',pln,'titulo','TESTE estrategia'));
  obj := app.v39_sp_save(c, 'objetivo', null, jsonb_build_object('planoId',pln,'estrategiaId',est,'titulo','TESTE objetivo'));
  met := app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','Voluntarios','fonte','ministry_volunteers','areaTipo','ministry','areaId',mi,'meta',20));
  perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','Presencas','fonte','culto_attendance','areaTipo','ministry','areaId',mi,'meta',20,'periodo','monthly'));
  perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','Visitantes','fonte','unique_visitors','areaTipo','ministry','areaId',mi,'meta',20));
  begin perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','x','fonte','gc_participation','areaTipo','ministry','areaId',mi,'meta',1));
    raise exception 'M2 aceitou fonte sem recorte'; exception when check_violation then null; end;
  begin perform app.v39_sp_save(c, 'meta', null, jsonb_build_object('objetivoId',obj,'titulo','x','fonte','ministry_volunteers','meta',1));
    raise exception 'M3 aceitou voluntarios sem ministerio'; exception when check_violation then null; end;
  j := app.v39_sp_panel(c, pln);
  if (select count(*) from jsonb_array_elements(j->'metas') m where m->>'areaTipo' = 'ministry' and m->>'realizado' is not null) <> 3 then
    raise exception 'M1 metas por ministerio sem numero: %', j->'metas'; end if;
  ok := ok || ' M1 M2 M3';

  begin perform app.v39_sp_checkin_save(c, pln, null, jsonb_build_object('mes',mes,'resumo','r')); raise exception 'R9 revisou rascunho';
  exception when others then if sqlerrm not like '%PLAN_CLOSED%' then raise; end if; end;
  perform app.v39_sp_publish(c, pln);
  rv := app.v39_sp_checkin_save(c, pln, null, jsonb_build_object('mes',mes,'resumo','Mes bom','dificuldades','d','decisoes','e'));
  begin perform app.v39_sp_checkin_save(c, pln, null, jsonb_build_object('mes',mes,'resumo','r')); raise exception 'R2 mes repetido';
  exception when others then if sqlerrm not like '%CHECKIN_EXISTS%' then raise; end if; end;
  begin perform app.v39_sp_checkin_save(c, pln, null, jsonb_build_object('mes',to_char(current_date + 40,'YYYY-MM'),'resumo','r')); raise exception 'R3 mes futuro';
  exception when others then if sqlerrm not like '%DATE_INVALID%' then raise; end if; end;
  ac1 := app.v39_sp_save(c, 'acao', null, jsonb_build_object('objetivoId',obj,'titulo','Corretiva','responsavelId',pl,'prazo',current_date + 10));
  perform app.v39_sp_checkin_action(c, rv, ac1);
  perform app.v39_sp_checkin_save(c, pln, rv, jsonb_build_object('resumo','Mes corrigido'));
  j := app.v39_sp_checkins(c, pln);
  if jsonb_array_length(j) <> 1 or j->0->>'resumo' <> 'Mes corrigido' or jsonb_array_length(j->0->'acoes') <> 1 or j->0->'retrato'->'metas' is null then
    raise exception 'R1 revisao errada: %', j; end if;
  ok := ok || ' R1 R2 R3 R4 R9';

  -- meta publicada alterada aparece no histórico com o motivo
  perform app.v39_sp_save(c, 'meta', met, jsonb_build_object('objetivoId',obj,'titulo','Voluntarios','fonte','ministry_volunteers','areaTipo','ministry','areaId',mi,'meta',30,'motivoAlteracao','ajuste do teste'));
  j := app.v39_sp_history_list(c, pln);
  if not exists (select 1 from jsonb_array_elements(j) h, jsonb_array_elements(h->'campos') f
       where h->>'tipo' = 'sp_goals' and f->>'campo' = 'target' and f->>'para' = '30') then raise exception 'H1 historico sem a meta: %', j; end if;
  ok := ok || ' H1';

  -- líder de GC e voluntário não revisam, não leem revisões nem histórico
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', uv, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uv::text, true);
  set local role authenticated;
  begin perform app.v39_sp_checkins(c, pln); raise exception 'R5 voluntario leu'; exception when others then if sqlerrm like 'R5%' then raise; end if; end;
  begin perform app.v39_sp_history_list(c, pln); raise exception 'H2 voluntario leu historico'; exception when others then if sqlerrm like 'H2%' then raise; end if; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ul, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', ul::text, true);
  set local role authenticated;
  begin perform app.v39_sp_checkin_save(c, pln, rv, jsonb_build_object('resumo','x')); raise exception 'R6 lider revisou';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  begin perform app.v39_sp_checkin_action(c, rv, ac1); raise exception 'R6 lider ligou acao';
  exception when others then if sqlerrm not like '%PERMISSION_DENIED%' then raise; end if; end;
  ok := ok || ' R5 R6 H2';

  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', um::text, true);
  set local role authenticated;
  if ch2 is not null then
    begin perform app.v39_sp_checkins(ch2, pln); raise exception 'R7 outra igreja'; exception when others then if sqlerrm like 'R7%' then raise; end if; end;
    ok := ok || ' R7';
  end if;
  begin perform app.v39_sp_checkin_save(c, pln, rv, jsonb_build_object('excluir',true)); raise exception 'R8 excluiu sem motivo';
  exception when others then if sqlerrm not like '%REASON_REQUIRED%' then raise; end if; end;
  perform app.v39_sp_checkin_save(c, pln, rv, jsonb_build_object('excluir',true,'motivo','teste'));
  if jsonb_array_length(app.v39_sp_checkins(c, pln)) <> 0 then raise exception 'R8 revisao continuou'; end if;
  rv2 := app.v39_sp_checkin_save(c, pln, null, jsonb_build_object('mes',mes,'resumo','de novo'));
  reset role;
  if (select checkin_id from app.sp_actions where id = ac1) is not null
     or (select status from app.sp_checkins where id = rv) <> 'cancelled' then raise exception 'R8 exclusao errada'; end if;
  ok := ok || ' R8';

  raise exception 'TESTE PLAN_4 CONCLUIDO (nada foi gravado):%', ok;
end $t$;
rollback;
