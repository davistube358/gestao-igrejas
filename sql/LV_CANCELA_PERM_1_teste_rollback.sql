-- LV_CANCELA_PERM_1: teste com rollback (termina em erro de proposito; nada fica gravado)
insert into private.lvgc1_backup (nome, def)
select 'v39_save_life_home_antes_cancela', pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure)
on conflict (nome) do nothing;

do $m$
declare
  d text := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  a text := $a$if v_st = '' then$a$;
begin
  if position('LV_CANCELA_PERM_1' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) <> length(a) then raise exception 'v39_save_life_home mudou: trecho esperado nao encontrado'; end if;
  d := replace(d, a, a || $b$
      /* LV_CANCELA_PERM_1: tirar da fila exige quem pode editar o cadastro, mudar a situacao no GC, o lider da casa, supervisor, pastor ou master.
         Sem permissao, nada muda (sem erro, para o app nao ficar reenviando). */
      if v_j.id is not null and v_j.status in ('waiting_assignment','assigned')
         and not (v_admin or v_lider or app.v39_pode_editar_pessoa(p_church_id, v_pid)
                  or exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                              where g.church_id = p_church_id and m.person_id = v_pid and m.role_type = 'participant' and m.status = 'active'
                                and m.ended_at is null and private.v39_gc_pode(g.id, 'gcs.manage_memberships'))) then
        return jsonb_build_object('ok', true, 'lvStatus', 'pendente', 'journeyId', v_j.id, 'ignorado', true);
      end if;$b$);
  execute d;
end $m$;

do $t$
declare
  ch uuid; um uuid; am text; ul uuid; al text; pl uuid; gca uuid; gcb uuid; p uuid[]; s text; r jsonb; ok text := '';
begin
  select id into ch from app.churches where name = 'Igreja Demonstração 2Gather';
  select ua.id, ua.auth_user_id::text into um, am from app.user_accounts ua
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id and (u.valid_until is null or u.valid_until > now())
    join app.access_profiles a on a.id = u.profile_id and a.code = 'master' where ua.auth_user_id is not null and ua.status = 'active' limit 1;
  select ua.id, ua.auth_user_id::text, ua.person_id, m.growth_group_id into ul, al, pl, gca
    from app.growth_group_memberships m join app.growth_groups gg on gg.id = m.growth_group_id and gg.church_id = ch and gg.status = 'active'
    join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active' and ua.auth_user_id is not null
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
   where m.role_type = 'leader' and m.status = 'active' and m.ended_at is null
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles a on a.id = u.profile_id
                      where u.church_user_access_id = c.id and a.code in ('master','pastor')) limit 1;
  select gg.id into gcb from app.growth_groups gg where gg.church_id = ch and gg.status = 'active' and gg.id <> gca
     and not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = gg.id and m.person_id = pl and m.ended_at is null) limit 1;
  select array_agg(person_id) into p from (select cp.person_id from app.church_people cp where cp.church_id = ch and cp.ended_at is null
     and cp.created_at < now() - interval '3 days'
     and not exists (select 1 from app.life_home_journeys x where x.person_id = cp.person_id)
     and not exists (select 1 from app.user_accounts u where u.person_id = cp.person_id)
     and not exists (select 1 from app.growth_group_memberships m where m.person_id = cp.person_id and m.ended_at is null) limit 3) x;
  if um is null or ul is null or gcb is null or coalesce(array_length(p, 1), 0) < 3 then raise exception 'sem dados para testar'; end if;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type) values (gca, p[1], 'participant'), (gcb, p[2], 'participant');
  insert into app.life_home_journeys (church_id, person_id, source_type, accepts_home_visit, status)
    select ch, x, 'direct', true, 'waiting_assignment' from unnest(p) x;

  perform set_config('request.jwt.claims', json_build_object('sub', al, 'role', 'authenticated')::text, true);
  r := app.v39_save_life_home(ch, jsonb_build_object('id', p[2], 'gcId', gca, 'lvStatus', ''));
  select status into s from app.life_home_journeys where person_id = p[2];
  if s <> 'waiting_assignment' or not (r ? 'ignorado') then raise exception 'FALHA T1 % %', s, r; end if;
  ok := ok || 'T1 outro GC nao tira da fila; ';
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[1], 'lvStatus', ''));
  select status into s from app.life_home_journeys where person_id = p[1];
  if s <> 'cancelled' then raise exception 'FALHA T2 %', s; end if;
  ok := ok || 'T2 lider da casa tira; ';
  perform set_config('request.jwt.claims', json_build_object('sub', am, 'role', 'authenticated')::text, true);
  perform app.v39_save_life_home(ch, jsonb_build_object('id', p[3], 'lvStatus', ''));
  select status into s from app.life_home_journeys where person_id = p[3];
  if s <> 'cancelled' then raise exception 'FALHA T3 %', s; end if;
  ok := ok || 'T3 Master tira; ';

  perform set_config('request.jwt.claims', '', true);
  raise exception 'TESTE LV_CANCELA_PERM_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
