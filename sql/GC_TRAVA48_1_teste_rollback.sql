-- GC_TRAVA48_1 · encontro do GC trava em 48h; reabrem também o pastor e o supervisor do setor (Diogo, 28/12/2026).
-- Culto/evento não muda (24h; só Master ou Pastor Presidente). Cada trecho é conferido antes de trocar.
-- TESTE COM ROLLBACK: nada é gravado (o raise final desfaz tudo).
-- ULTIMA EXECUCAO (28/12/2026, conector Supabase, pelo Claude):
--   TESTE GC_TRAVA48_1 CONCLUIDO (nada foi gravado): T1 ok; T2 ok; T3 ok; T4 ok; T5 ok; T6 ok; T7 ok; T8 ok; T9 ok
--   T1  encontro encerrado há 30h continua aberto para correção (48h)
--   T2  encontro encerrado há 49h trava (encontro e presença)
--   T3  encontro nunca encerrado trava 48h depois do fim do dia
--   T4  culto encerrado há 30h continua travado (24h, sem mudança)
--   T5  reabrir GC: master, presidente, pastor e supervisor do setor sim; supervisor de outro setor e líder não
--   T6  reabrir culto: só master e presidente
--   T7  podeReabrir (botão da tela) segue a mesma regra
--   T8  reaberto e encerrado de novo trava na hora
--   T9  REVERTER devolve as funções idênticas
do $t$
declare
  v_ch uuid := gen_random_uuid(); v_sfx text; v_au uuid; v_p uuid; v_ua uuid; v_cua uuid; v_gg uuid; v_s1 uuid; v_s2 uuid;
  u jsonb := '{}'; k text; prof text[]; i int; v_id uuid; m1 uuid; m2 uuid; m3 uuid; m8 uuid; e1 uuid; e2 uuid;
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; r jsonb; v_res text := ''; v_antes text; v_depois text;
  mm app.growth_group_meetings; v_err text;
  c_fns constant text[] := array['private.v39_trava_gc(app.growth_group_meetings)','app.v39_registro_reabrir(uuid,text,uuid,text)',
    'app.v39_registro_travas(uuid,text,uuid[])','private.v39_trava_guard_gc_meeting()','private.v39_trava_guard_gc_child()'];
begin
  select string_agg(md5(pg_get_functiondef(f::regprocedure)), ',' order by f) into v_antes from unnest(c_fns) f;

create or replace function private.v39_pode_reabrir(p_church_id uuid, p_tipo text, p_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select private.has_active_profile_in_church(p_church_id, array['master'])
      or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)
      or (p_tipo = 'gc' and exists (
            select 1 from app.growth_group_meetings m
             where m.id = p_id and m.church_id = p_church_id
               and (private.has_active_profile_in_church(p_church_id, array['pastor'])
                    or private.v39_gc_supervisor_can(m.growth_group_id))))
$f$;
revoke all on function private.v39_pode_reabrir(uuid, text, uuid) from public;
  declare x record; d text;
  begin
    for x in select * from (values
      ('private.v39_trava_gc(app.growth_group_meetings)', 'interval ''24 hours''', 'interval ''48 hours'''),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', 'if not private.has_active_profile_in_church(p_church_id, array[''master'']) and not private.v39_pastor_presidente(v_me, p_church_id) then', 'if not private.v39_pode_reabrir(p_church_id, p_tipo, p_id) then'),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', '''So master ou pastor presidente reabre''', '''Sem permissao para reabrir este registro'''),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', m.reopened_at))', '''reabertoEm'', m.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''gc'', m.id)))'),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', e.reopened_at))', '''reabertoEm'', e.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''evento'', e.id)))'),
      ('private.v39_trava_guard_gc_meeting()', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.''', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.''', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 24h: edicao travada.''', '''Encontro encerrado ha mais de 48h: edicao travada.''')) v(fn, antes, depois)
    loop
      d := pg_get_functiondef(x.fn::regprocedure);
      if (length(d) - length(replace(d, x.antes, ''))) <> length(x.antes) then
        raise exception 'Trecho nao encontrado (ou repetido) em %: %', x.fn, x.antes;
      end if;
      execute replace(d, x.antes, x.depois);
    end loop;
  end;


  v_sfx := left(v_ch::text, 8);
  insert into app.churches (id, name, slug, timezone) values (v_ch, 'Igreja Teste TRAVA48', 'teste-trava48-' || v_sfx, 'America/Sao_Paulo');
  insert into app.growth_group_sectors (church_id, name) values (v_ch, 'Setor 1') returning id into v_s1;
  insert into app.growth_group_sectors (church_id, name) values (v_ch, 'Setor 2') returning id into v_s2;
  insert into app.growth_groups (church_id, name, sector_id) values (v_ch, 'GC T48', v_s1) returning id into v_gg;
  foreach k in array array['master','presidente','pastor','sup','outro','lider'] loop
    v_au := gen_random_uuid();
    prof := case k when 'master' then array['master'] when 'presidente' then array['pastor','senior_pastor']
                   when 'pastor' then array['pastor'] when 'lider' then array[]::text[] else array['supervisor'] end;
    insert into auth.users (id, email) values (v_au, 't48' || k || v_sfx || '@teste.invalid');
    insert into app.people (full_name) values ('T48 ' || k) returning id into v_p;
    insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 't48' || k || v_sfx) returning id into v_ua;
    insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id)
      values (v_ch, v_ua, 'active', now() - interval '1 day', now() - interval '1 day', v_ua) returning id into v_cua;
    for i in 1 .. coalesce(array_length(prof, 1), 0) loop
      insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from)
        select v_cua, id, i = 1, now() - interval '1 day' from app.access_profiles where code = prof[i] and is_active;
    end loop;
    insert into app.church_people (church_id, person_id, status) values (v_ch, v_p, 'active');
    if k = 'sup' then insert into app.growth_group_sector_supervisors (sector_id, person_id, started_at) values (v_s1, v_p, current_date - 1); end if;
    if k = 'outro' then insert into app.growth_group_sector_supervisors (sector_id, person_id, started_at) values (v_s2, v_p, current_date - 1); end if;
    if k = 'lider' then insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gg, v_p, 'leader', 'active', now() - interval '30 days'); end if;
    u := u || jsonb_build_object(k, v_au);
  end loop;

  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
    values (v_ch, v_gg, v_hoje - 2, 'completed', now() - interval '30 hours', now() - interval '3 days') returning id into m1;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
    values (v_ch, v_gg, v_hoje - 3, 'completed', now() - interval '49 hours', now() - interval '4 days') returning id into m2;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, created_at)
    values (v_ch, v_gg, v_hoje - 1, 'open', now() - interval '5 days') returning id into m3;
  insert into app.church_events (church_id, name, event_type, starts_at, status, completed_at, created_at)
    values (v_ch, 'Culto T48 a', 'Culto', now() - interval '2 days', 'completed', now() - interval '30 hours', now() - interval '3 days') returning id into e1;

  select * into mm from app.growth_group_meetings where id = m1;
  if private.v39_trava_gc(mm) is distinct from mm.completed_at + interval '48 hours' then raise exception 'FALHOU T1a'; end if;
  update app.growth_group_meetings set theme = 'ajuste' where id = m1;
  v_res := v_res || 'T1 ok; ';

  v_err := null;
  begin update app.growth_group_meetings set theme = 'x' where id = m2; exception when others then v_err := sqlerrm; end;
  if v_err is distinct from 'REGISTRO_TRAVADO' then raise exception 'FALHOU T2a: %', v_err; end if;
  v_err := null;
  begin insert into app.growth_group_attendance (meeting_id, person_id, attendance_status) values (m2, v_p, 'present'); exception when others then v_err := sqlerrm; end;
  if v_err is distinct from 'REGISTRO_TRAVADO' then raise exception 'FALHOU T2b: %', v_err; end if;
  v_res := v_res || 'T2 ok; ';

  select * into mm from app.growth_group_meetings where id = m3;
  if private.v39_trava_gc(mm) is distinct from private.v39_trava_fim_dia(v_ch, v_hoje - 1) + interval '48 hours' then raise exception 'FALHOU T3'; end if;
  v_res := v_res || 'T3 ok; ';

  v_err := null;
  begin update app.church_events set description = 'x' where id = e1; exception when others then v_err := sqlerrm; end;
  if v_err is distinct from 'REGISTRO_TRAVADO' then raise exception 'FALHOU T4: %', v_err; end if;
  v_res := v_res || 'T4 ok; ';

  -- T5 / T6 / T7
  i := 10;
  foreach k in array array['master','presidente','pastor','sup','outro','lider'] loop
    i := i + 1;
    insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, status, completed_at, created_at)
      values (v_ch, v_gg, v_hoje - i, 'completed', now() - interval '5 days', now() - interval '30 days') returning id into v_id;
    insert into app.church_events (church_id, name, event_type, starts_at, status, completed_at, created_at)
      values (v_ch, 'Culto T48 ' || k, 'Culto', now() - make_interval(days => i), 'completed', now() - interval '5 days', now() - interval '30 days') returning id into e2;
    perform set_config('request.jwt.claims', json_build_object('sub', u->>k, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u->>k, true);
    set local role authenticated;
    r := app.v39_registro_travas(v_ch, 'gc', array[v_id]);
    if (r->(v_id::text)->>'podeReabrir')::boolean is distinct from (k in ('master','presidente','pastor','sup')) then reset role; raise exception 'FALHOU T7 gc %: %', k, r; end if;
    r := app.v39_registro_travas(v_ch, 'evento', array[e2]);
    if (r->(e2::text)->>'podeReabrir')::boolean is distinct from (k in ('master','presidente')) then reset role; raise exception 'FALHOU T7 culto %: %', k, r; end if;
    v_err := null;
    begin r := app.v39_registro_reabrir(v_ch, 'gc', v_id, 'Teste TRAVA48 reabrir'); exception when others then v_err := sqlerrm; end;
    if k in ('master','presidente','pastor','sup') then
      if v_err is not null or r->>'status' <> 'open' then reset role; raise exception 'FALHOU T5 %: %', k, v_err; end if;
      if k = 'pastor' then
        r := app.v39_registro_encerrar(v_ch, 'gc', v_id);
      end if;
    elsif v_err is distinct from 'PERMISSION_DENIED' then reset role; raise exception 'FALHOU T5 %: %', k, coalesce(v_err, 'reabriu');
    end if;
    if k = 'pastor' then m8 := v_id; end if;
    v_err := null;
    begin perform app.v39_registro_reabrir(v_ch, 'evento', e2, 'Teste TRAVA48 reabrir'); exception when others then v_err := sqlerrm; end;
    if k in ('master','presidente') then
      if v_err is not null then reset role; raise exception 'FALHOU T6 %: %', k, v_err; end if;
    elsif v_err is distinct from 'PERMISSION_DENIED' then reset role; raise exception 'FALHOU T6 %: %', k, coalesce(v_err, 'reabriu');
    end if;
    reset role;
  end loop;
  v_res := v_res || 'T5 ok; T6 ok; T7 ok; ';

  -- T8 (o pastor encerrou de novo acima)
  select * into mm from app.growth_group_meetings where id = m8;
  if mm.status <> 'completed' or private.v39_trava_gc(mm) is distinct from mm.completed_at then raise exception 'FALHOU T8: %', mm.status; end if;
  v_res := v_res || 'T8 ok; ';

  declare x record; d text;
  begin
    for x in select * from (values
      ('private.v39_trava_gc(app.growth_group_meetings)', 'interval ''48 hours''', 'interval ''24 hours'''),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', 'if not private.v39_pode_reabrir(p_church_id, p_tipo, p_id) then', 'if not private.has_active_profile_in_church(p_church_id, array[''master'']) and not private.v39_pastor_presidente(v_me, p_church_id) then'),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', '''Sem permissao para reabrir este registro''', '''So master ou pastor presidente reabre'''),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', m.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''gc'', m.id)))', '''reabertoEm'', m.reopened_at))'),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', e.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''evento'', e.id)))', '''reabertoEm'', e.reopened_at))'),
      ('private.v39_trava_guard_gc_meeting()', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.''', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.''', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 48h: edicao travada.''', '''Encontro encerrado ha mais de 24h: edicao travada.''')) v(fn, antes, depois)
    loop
      d := pg_get_functiondef(x.fn::regprocedure);
      if (length(d) - length(replace(d, x.antes, ''))) <> length(x.antes) then
        raise exception 'Trecho nao encontrado (ou repetido) em %: %', x.fn, x.antes;
      end if;
      execute replace(d, x.antes, x.depois);
    end loop;
  end;
  drop function private.v39_pode_reabrir(uuid, text, uuid);

  select string_agg(md5(pg_get_functiondef(f::regprocedure)), ',' order by f) into v_depois from unnest(c_fns) f;
  if v_depois is distinct from v_antes or to_regprocedure('private.v39_pode_reabrir(uuid,text,uuid)') is not null then raise exception 'FALHOU T9'; end if;
  v_res := v_res || 'T9 ok';

  raise exception 'TESTE GC_TRAVA48_1 CONCLUIDO (nada foi gravado): %', v_res;
end
$t$;
