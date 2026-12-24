-- TESTE GAB_5A (rollback): nada é gravado.
do $t$
declare c uuid; a uuid; au uuid; cua uuid; a2 uuid; au2 uuid; cua2 uuid; r text; j jsonb; horas jsonb := '{"titulo":"Teste","horarios":[{"dow":1,"ini":"09:00","fim":"10:00"}]}';
begin
  select s.church_id into c from app.pastoral_church_state s order by (select count(*) from app.church_user_access x join app.user_accounts ua on ua.id = x.user_account_id where x.church_id = s.church_id and x.status = 'active' and x.ended_at is null and ua.status = 'active' and ua.person_id is not null) desc limit 1;
  -- duas contas sem agenda nesta igreja
  select ua.id, ua.auth_user_id, x.id into a, au, cua from app.user_accounts ua join app.church_user_access x on x.user_account_id = ua.id and x.church_id = c and x.status = 'active'
   where ua.status = 'active' and x.ended_at is null and ua.person_id is not null and not exists (select 1 from app.pastoral_agendas g where g.church_id = c and g.person_id = ua.person_id) order by ua.id limit 1;
  select ua.id, ua.auth_user_id, x.id into a2, au2, cua2 from app.user_accounts ua join app.church_user_access x on x.user_account_id = ua.id and x.church_id = c and x.status = 'active'
   where ua.status = 'active' and x.ended_at is null and ua.person_id is not null and ua.id <> a and not exists (select 1 from app.pastoral_agendas g where g.church_id = c and g.person_id = ua.person_id) order by ua.id limit 1;
  if a is null or a2 is null then raise exception 'FALHOU sem contas para o teste'; end if;
  update app.user_profile_assignments set valid_from = least(valid_from, now() - interval '2 second'), valid_until = now() - interval '1 second'
   where church_user_access_id in (cua, cua2) and (valid_until is null or valid_until > now());
  update app.user_permission_overrides set revoked_at = now(), revoked_by_user_account_id = a, revocation_reason = 'teste' where church_user_access_id in (cua, cua2) and revoked_at is null;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, valid_from, assignment_reason)
  select v.cua, p.id, now() - interval '1 second', 'teste' from (values (cua, 'master'), (cua2, 'disciple')) v(cua, code) join app.access_profiles p on p.code = v.code and p.church_id is null;

  perform set_config('request.jwt.claim.sub', au::text, true); perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true);
  begin perform app.v39_gab_agenda_save(c, horas); r := 'OK'; exception when others then r := sqlerrm; end;
  if r = 'OK' then raise exception 'FALHOU antes: o Master sem nivel Pastor deveria ser barrado'; end if;

  -- aplica
  execute $apl$do $m$
declare v text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := regexp_replace(v, '-- Master passa em toda permiss.*?GAB_PASTOR_REQUIRED.*?end if;', '');
  if n = v then raise exception 'GAB_5A: trecho do nivel Pastor nao encontrado'; end if;
  execute n;
end $m$$apl$;

  begin perform app.v39_gab_agenda_save(c, horas); r := 'OK'; exception when others then r := sqlerrm; end;
  if r <> 'OK' then raise exception 'FALHOU depois: Master nao criou a agenda: %', r; end if;
  j := app.v39_gab_access(c);
  if j->>'minhaAgendaId' is null then raise exception 'FALHOU agenda do Master nao aparece'; end if;
  perform set_config('request.jwt.claim.sub', au2::text, true); perform set_config('request.jwt.claims', json_build_object('sub', au2, 'role', 'authenticated')::text, true);
  begin perform app.v39_gab_agenda_save(c, horas); r := 'OK'; exception when others then r := sqlerrm; end;
  if r = 'OK' then raise exception 'FALHOU discipulo criou agenda'; end if;
  begin perform app.v39_gab_agenda_save(c, horas || jsonb_build_object('id', (select g.id from app.pastoral_agendas g where g.church_id = c order by g.created_at desc limit 1))); r := 'OK'; exception when others then r := sqlerrm; end;
  if r = 'OK' then raise exception 'FALHOU outro alterou a agenda do Master'; end if;
  raise exception 'TESTE GAB_5A CONCLUIDO (nada foi gravado): antes barrado, depois Master cria, discipulo continua barrado';
end $t$;
