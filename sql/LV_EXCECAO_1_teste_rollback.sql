-- LV_EXCECAO_1 · TESTE COM ROLLBACK (nada é gravado; o erro final é o resultado)

do $g$ begin
  if to_regclass('app.lv_leader_exceptions') is not null then raise exception 'LV_EXCECAO_1 já está aplicado'; end if;
end $g$;

create table app.lv_leader_exceptions (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  person_id uuid not null references app.people(id),
  growth_group_id uuid not null references app.growth_groups(id),
  reason text not null check (length(btrim(reason)) >= 3),
  valid_until date not null,
  granted_at timestamptz not null default now(),
  granted_by_user_account_id uuid not null,
  ended_at timestamptz,
  end_reason text,
  ended_by_user_account_id uuid
);
create unique index lv_leader_exceptions_aberta on app.lv_leader_exceptions (church_id, person_id, growth_group_id) where ended_at is null;
alter table app.lv_leader_exceptions enable row level security;
revoke all on app.lv_leader_exceptions from public, anon, authenticated;

alter table app.life_home_assignments add column exception_id uuid references app.lv_leader_exceptions(id);

-- pessoa apta a visitar (regra atual, por pessoa)
create function private.v39_lv_apto(p_church_id uuid, p_person_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = p_person_id and cua.church_id = p_church_id and coalesce(cua.status, 'active') = 'active'
                    and (cua.ended_at is null or cua.ended_at > now()) and app.v39_lv_elegivel(cua.id));
$f$;

-- exceção que vale agora (dentro da validade, ainda líder/co-líder do GC, com acesso ativo e sem negação no Lar de Vida)
create function private.v39_lv_excecao_id(p_church_id uuid, p_person_id uuid, p_gc_id uuid) returns uuid
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select e.id from app.lv_leader_exceptions e
   where e.church_id = p_church_id and e.person_id = p_person_id and e.growth_group_id = p_gc_id
     and e.ended_at is null and e.valid_until >= private.v39_lv_hoje()
     and exists (select 1 from app.growth_group_memberships m where m.growth_group_id = e.growth_group_id and m.person_id = e.person_id
                    and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader'))
     and exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = e.person_id and ua.status = 'active' and cua.church_id = e.church_id
                    and coalesce(cua.status, 'active') = 'active' and (cua.ended_at is null or cua.ended_at > now())
                    and not exists (select 1 from app.user_permission_overrides o join app.permissions p on p.id = o.permission_id
                                     where o.church_user_access_id = cua.id and p.module_code = 'life_home' and o.effect = 'deny'
                                       and o.revoked_at is null and (o.valid_until is null or o.valid_until > now())))
   limit 1;
$f$;

-- a casa tem (ou teve visita de) responsável por exceção?
create function private.v39_lv_por_excecao(p_journey_id uuid) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select exists (select 1 from app.life_home_assignments a
                  where a.journey_id = p_journey_id and a.exception_id is not null
                    and (a.ended_at is null or exists (select 1 from app.life_home_visits v where v.assignment_id = a.id and v.status <> 'cancelled')));
$f$;

-- avisa o supervisor do setor; sem supervisor, o pastor
create function private.v39_lv_avisar_acima(p_church_id uuid, p_gc_id uuid, p_tipo text, p_titulo text, p_texto text, p_journey_id uuid, p_dados jsonb)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_p uuid; v_n integer := 0;
begin
  for v_p in select distinct ss.person_id from app.growth_groups g
               join app.growth_group_sectors s on s.id = g.sector_id and s.status = 'active'
               join app.growth_group_sector_supervisors ss on ss.sector_id = s.id and ss.ended_at is null
              where g.id = p_gc_id
  loop
    v_n := v_n + private.v39_notify(p_church_id, v_p, p_tipo, p_titulo, p_texto, 'life_home_journey', p_journey_id, p_dados, 'high');
  end loop;
  if v_n = 0 then
    for v_p in select distinct ua.person_id from app.user_accounts ua
                 join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
                      and coalesce(cua.status, 'active') = 'active' and (cua.ended_at is null or cua.ended_at > now())
                 join app.user_profile_assignments upa on upa.church_user_access_id = cua.id and (upa.valid_until is null or upa.valid_until > now())
                 join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'pastor'
                where ua.status = 'active' and ua.person_id is not null
    loop
      v_n := v_n + private.v39_notify(p_church_id, v_p, p_tipo, p_titulo, p_texto, 'life_home_journey', p_journey_id, p_dados, 'high');
    end loop;
  end if;
  return v_n;
end $f$;

revoke all on function private.v39_lv_apto(uuid, uuid), private.v39_lv_excecao_id(uuid, uuid, uuid), private.v39_lv_por_excecao(uuid),
  private.v39_lv_avisar_acima(uuid, uuid, text, text, text, uuid, jsonb) from public, anon, authenticated;

-- 1) quem pode ser responsável (vale para qualquer caminho que grave a liberação pelo app)
create function private.v39_lv_tg_responsavel() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_j app.life_home_journeys%rowtype; v_exc uuid;
begin
  if new.ended_at is not null or app.current_user_account_id() is null then return new; end if;
  select * into v_j from app.life_home_journeys where id = new.journey_id;
  if private.v39_lv_apto(v_j.church_id, new.responsible_person_id) then new.exception_id := null; return new; end if;
  select private.v39_lv_excecao_id(v_j.church_id, new.responsible_person_id, x.gc) into v_exc
    from (select v_j.source_growth_group_id gc
          union select m.growth_group_id from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                 where g.church_id = v_j.church_id and m.person_id = v_j.person_id and m.status = 'active' and m.ended_at is null) x
   where private.v39_lv_excecao_id(v_j.church_id, new.responsible_person_id, x.gc) is not null
   limit 1;
  if v_exc is null then
    perform app.raise_domain_error('LV_NAO_APTO', 'Esta pessoa nao esta liberada para fazer visitas do Lar de Vida');
  end if;
  new.exception_id := v_exc;
  return new;
end $f$;
create trigger life_home_assignments_lv_excecao before insert or update of responsible_person_id on app.life_home_assignments
  for each row execute function private.v39_lv_tg_responsavel();

create function private.v39_lv_tg_liberou_excecao() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_j app.life_home_journeys%rowtype; v_gc uuid; v_casa text; v_resp text;
begin
  select * into v_j from app.life_home_journeys where id = new.journey_id;
  select growth_group_id into v_gc from app.lv_leader_exceptions where id = new.exception_id;
  select coalesce(preferred_name, full_name) into v_casa from app.people where id = v_j.person_id;
  select coalesce(preferred_name, full_name) into v_resp from app.people where id = new.responsible_person_id;
  perform private.v39_lv_avisar_acima(v_j.church_id, v_gc, 'lar_de_vida_excecao', 'Lar de Vida: líder vai visitar',
    coalesce(v_resp, 'O líder') || ' vai fazer as visitas do Lar de Vida a ' || coalesce(v_casa, 'uma casa')
      || ', por exceção. A decisão final sobre esta casa será sua.', v_j.id, '{}'::jsonb);
  return null;
end $f$;
create trigger life_home_assignments_lv_excecao_aviso after insert on app.life_home_assignments
  for each row when (new.exception_id is not null) execute function private.v39_lv_tg_liberou_excecao();

-- 2) casa com visita por exceção: o líder não decide o resultado
create function private.v39_lv_tg_decisao() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  if app.current_user_account_id() is not null and private.v39_lv_por_excecao(new.id)
     and not private.has_active_profile_in_church(new.church_id, array['master', 'pastor'])
     and not private.v39_lv_supervisor_can(new.church_id, new.person_id) then
    perform app.raise_domain_error('LV_DECIDE_SUPERVISOR', 'Esta casa teve visitas por excecao: quem decide e o supervisor ou o pastor');
  end if;
  return new;
end $f$;
create trigger life_home_journeys_lv_excecao before update of status on app.life_home_journeys
  for each row when (new.status in ('completed', 'refused', 'cancelled') and old.status not in ('completed', 'refused', 'cancelled')
                     and new.close_reason in ('Ficou', 'Não ficou', 'Mudou-se', 'Desistiu', 'Encerrado'))
  execute function private.v39_lv_tg_decisao();

revoke all on function private.v39_lv_tg_responsavel(), private.v39_lv_tg_liberou_excecao(), private.v39_lv_tg_decisao() from public, anon, authenticated;

-- 3) Master: ler e gravar a exceção
create function app.v39_lv_excecao_get(p_church_id uuid, p_user_account_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_pid uuid;
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  if app.v39_cua_ativo(p_church_id, p_user_account_id) is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'Usuario sem acesso a esta igreja'); end if;
  select person_id into v_pid from app.user_accounts where id = p_user_account_id;
  return jsonb_build_object('ok', true,
    'apto', private.v39_lv_apto(p_church_id, v_pid),
    'gcs', coalesce((select jsonb_agg(jsonb_build_object('gcId', g.id, 'gc', g.name, 'papel', x.papel,
              'aptos', (select count(*) from app.growth_group_memberships m where m.growth_group_id = g.id and m.role_type = 'participant'
                          and m.status = 'active' and m.ended_at is null and private.v39_lv_apto(p_church_id, m.person_id)),
              'casas', (select count(*) from app.life_home_assignments a join app.lv_leader_exceptions e2 on e2.id = a.exception_id
                         where e2.growth_group_id = g.id and e2.person_id = v_pid and a.ended_at is null),
              'excecao', (select jsonb_build_object('validoAte', e.valid_until, 'motivo', e.reason,
                                   'vencida', e.valid_until < private.v39_lv_hoje())
                            from app.lv_leader_exceptions e where e.church_id = p_church_id and e.person_id = v_pid
                             and e.growth_group_id = g.id and e.ended_at is null)) order by g.name)
            from (select m.growth_group_id gc, min(lower(m.role_type)) papel from app.growth_group_memberships m
                   where m.person_id = v_pid and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')
                   group by 1) x
            join app.growth_groups g on g.id = x.gc and g.church_id = p_church_id and g.status = 'active'), '[]'::jsonb));
end $f$;

create function app.v39_lv_excecao_set(p_church_id uuid, p_user_account_id uuid, p_gc_id uuid, p_ligar boolean, p_valido_ate date, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := app.current_user_account_id(); v_pid uuid; v_motivo text := btrim(coalesce(p_reason, '')); v_n integer;
begin
  if v_me is null or not private.has_active_profile_in_church(p_church_id, array['master']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master');
  end if;
  if p_user_account_id = v_me then perform app.raise_domain_error('SELF_ACTION_FORBIDDEN', 'Use Minhas funcoes para as suas proprias funcoes'); end if;
  if app.v39_cua_ativo(p_church_id, p_user_account_id) is null then perform app.raise_domain_error('USER_NOT_IN_CHURCH', 'Usuario sem acesso a esta igreja'); end if;
  if length(v_motivo) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select person_id into v_pid from app.user_accounts where id = p_user_account_id for update;
  if not exists (select 1 from app.growth_groups g where g.id = p_gc_id and g.church_id = p_church_id) then
    perform app.raise_domain_error('GC_NOT_FOUND', 'GC nao encontrado');
  end if;
  if p_ligar then
    if p_valido_ate is null or p_valido_ate < private.v39_lv_hoje() then
      perform app.raise_domain_error('LV_VALIDADE', 'Informe a validade (de hoje em diante)');
    end if;
    if not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = p_gc_id and m.person_id = v_pid
                      and m.status = 'active' and m.ended_at is null and lower(m.role_type) in ('leader', 'co_leader')) then
      perform app.raise_domain_error('LV_NAO_LIDERA', 'A pessoa nao e lider nem co-lider deste GC');
    end if;
  end if;
  update app.lv_leader_exceptions set ended_at = now(), end_reason = v_motivo, ended_by_user_account_id = v_me
   where church_id = p_church_id and person_id = v_pid and growth_group_id = p_gc_id and ended_at is null;
  get diagnostics v_n = row_count;
  if p_ligar then
    insert into app.lv_leader_exceptions (church_id, person_id, growth_group_id, reason, valid_until, granted_by_user_account_id)
    values (p_church_id, v_pid, p_gc_id, v_motivo, p_valido_ate, v_me);
  end if;
  if p_ligar or v_n > 0 then
    perform private.v39_audit_log(p_church_id, 'authorization',
      case when not p_ligar then 'lv_exception_ended' when v_n > 0 then 'lv_exception_renewed' else 'lv_exception_granted' end,
      'app', 'lv_leader_exceptions', p_gc_id::text, v_pid, 'standard', 'success', v_motivo,
      jsonb_build_object('user_account_id', p_user_account_id, 'growth_group_id', p_gc_id, 'valid_until', p_valido_ate));
  end if;
  return app.v39_lv_excecao_get(p_church_id, p_user_account_id);
end $f$;

revoke all on function app.v39_lv_excecao_get(uuid, uuid), app.v39_lv_excecao_set(uuid, uuid, uuid, boolean, date, text) from public, anon;
grant execute on function app.v39_lv_excecao_get(uuid, uuid), app.v39_lv_excecao_set(uuid, uuid, uuid, boolean, date, text) to authenticated;

-- 4) ajustes pontuais em funções existentes (cópia guardada para reverter)
create table private.lvexc1_backup (fname text primary key, def text not null, saved_at timestamptz not null default now());
revoke all on private.lvexc1_backup from public, anon, authenticated;

create function private.v39_lvexc1_trocar(p_fn text, p_de text[], p_para text[]) returns void language plpgsql as $f$
declare v_def text := pg_get_functiondef(p_fn::regprocedure); i integer;
begin
  insert into private.lvexc1_backup (fname, def) values (p_fn, v_def);
  for i in 1 .. array_length(p_de, 1) loop
    if (length(v_def) - length(replace(v_def, p_de[i], ''))) / length(p_de[i]) <> 1 then
      raise exception 'LV_EXCECAO_1: % mudou (trecho % não encontrado uma única vez)', p_fn, i;
    end if;
    v_def := replace(v_def, p_de[i], p_para[i]);
  end loop;
  execute v_def;
end $f$;

select private.v39_lvexc1_trocar('private.v39_lv_avisar_decisao(uuid)',
  array[$a$lower(m.role_type) in ('leader', 'co_leader')$a$,
        $a$v_txt || ' O GC não tem líder ativo no app.'$a$,
        $a$update app.life_home_journeys set decision_notified_at$a$],
  array[$b$lower(m.role_type) in ('leader', 'co_leader') and not private.v39_lv_por_excecao(v_j.id) /* LV_EXCECAO_1 */$b$,
        $b$v_txt || case when private.v39_lv_por_excecao(v_j.id) then ' As visitas foram feitas por líder, por exceção: a decisão é sua.' else ' O GC não tem líder ativo no app.' end$b$,
        $b$if v_n = 0 and private.v39_lv_por_excecao(v_j.id) then
      v_n := private.v39_lv_avisar_acima(v_j.church_id, v_gc, 'lar_de_vida_decisao', 'Lar de Vida concluído: decida o próximo passo', v_txt, v_j.id, '{}'::jsonb);
    end if;
    update app.life_home_journeys set decision_notified_at$b$]);

select private.v39_lvexc1_trocar('private.v39_lv_avisar()',
  array[$a$if v_hoje - v_fim >= r.dsup then$a$, $a$v_l2 := v_l2 + 1;$a$],
  array[$b$if v_hoje - v_fim >= r.dsup or private.v39_lv_por_excecao(r.id) then /* LV_EXCECAO_1: no primeiro atraso */$b$,
        $b$if v_n = 0 and private.v39_lv_por_excecao(r.id) then   -- sem supervisor: pastor
              v_n := private.v39_lv_avisar_acima(r.church_id, v_gc, 'lar_de_vida_atraso', 'Lar de Vida: visita atrasada', v_txt, r.id, jsonb_build_object('semana', v_sem, 'nivel', 2));
              update app.life_home_visit_alerts set notified_count = v_n where id = v_id;
            end if;
            v_l2 := v_l2 + 1;$b$]);

select private.v39_lvexc1_trocar('private.v39_gc_discipulos__d5raw(uuid)',
  array[$a$'voluntariosLV', coalesce(($a$],
  array[$b$-- LV_EXCECAO_1: líderes com exceção ativa, por GC, e casas visitadas por exceção (só as que a pessoa já pode ver)
      'excecoes', coalesce((select jsonb_object_agg(x.gc, x.l) from (
          select e.growth_group_id::text gc, jsonb_agg(distinct jsonb_build_object('id', u.uid, 'nome', coalesce(p.preferred_name, p.full_name))) l
            from app.lv_leader_exceptions e join u on u.pid = e.person_id join app.people p on p.id = e.person_id
           where e.church_id = p_church_id and private.v39_lv_excecao_id(p_church_id, e.person_id, e.growth_group_id) = e.id
           group by 1) x), '{}'::jsonb),
      'casasExcecao', coalesce((select jsonb_agg(distinct j.person_id) from app.life_home_journeys j
           where j.church_id = p_church_id and j.status in ('assigned', 'in_progress', 'paused')
             and private.v39_lv_por_excecao(j.id) and private.v39_lv_pode_ver(p_church_id, j.id)), '[]'::jsonb),
      'voluntariosLV', coalesce(($b$]);

drop function private.v39_lvexc1_trocar(text, text[], text[]);

do $t$
declare
  ch uuid; um uuid; am text; ul uuid; al text; pl uuid; gc uuid; alvo uuid; alvo2 uuid; j uuid; j2 uuid; r jsonb; ok text := ''; n int; hoje date;
  ap record;
begin
  select id into ch from app.churches where name = 'Igreja Demonstração 2Gather';
  hoje := private.v39_lv_hoje();
  select ua.id, ua.auth_user_id::text into um, am from app.user_accounts ua
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id and (u.valid_until is null or u.valid_until > now())
    join app.access_profiles a on a.id = u.profile_id and a.code = 'master' where ua.auth_user_id is not null limit 1;
  select ua.id, ua.auth_user_id::text, ua.person_id, m.growth_group_id into ul, al, pl, gc
    from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id and g.church_id = ch and g.status = 'active'
    join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active' and ua.auth_user_id is not null
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = ch and c.status = 'active'
   where m.role_type = 'leader' and m.status = 'active' and m.ended_at is null and not private.v39_lv_apto(ch, ua.person_id) and ua.id <> um limit 1;
  if um is null or ul is null then raise exception 'sem master/lider para testar'; end if;
  -- duas casas de teste no GC (desfeitas no fim)
  select x.ids[1], x.ids[2] into alvo, alvo2 from (select array_agg(person_id) ids from (select cp.person_id from app.church_people cp
     where cp.church_id = ch and cp.ended_at is null and cp.person_id <> pl
       and not exists (select 1 from app.life_home_journeys j0 where j0.person_id = cp.person_id)
       and not exists (select 1 from app.user_accounts u where u.person_id = cp.person_id)
       and not exists (select 1 from app.growth_group_memberships m where m.person_id = cp.person_id and m.ended_at is null) limit 2) s) x;
  if alvo is null or alvo2 is null then raise exception 'sem duas pessoas sem GC para testar'; end if;
  insert into app.growth_group_memberships (growth_group_id, person_id, role_type) values (gc, alvo, 'participant'), (gc, alvo2, 'participant');
  insert into app.life_home_journeys (church_id, person_id, source_type, source_growth_group_id, accepts_home_visit, status)
    values (ch, alvo, 'gc_absence', gc, true, 'waiting_assignment') returning id into j;
  insert into app.life_home_journeys (church_id, person_id, source_type, source_growth_group_id, accepts_home_visit, status)
    values (ch, alvo2, 'gc_absence', gc, true, 'waiting_assignment') returning id into j2;

  perform set_config('request.jwt.claims', json_build_object('sub', al, 'role', 'authenticated')::text, true);
  begin perform app.v39_lv_excecao_set(ch, ul, gc, true, hoje + 30, 'teste'); raise exception 'FALHA T1';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; ok := ok || 'T1 lider nao concede; '; end;
  begin perform app.v39_save_life_home(ch, jsonb_build_object('id', alvo, 'gcId', gc, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando')); raise exception 'FALHA T2';
  exception when others then if sqlerrm not like '%LV_NAO_APTO%' then raise; end if; ok := ok || 'T2 sem excecao recusa [' || sqlerrm || ']; '; end;

  perform set_config('request.jwt.claims', json_build_object('sub', am, 'role', 'authenticated')::text, true);
  begin perform app.v39_lv_excecao_set(ch, um, gc, true, hoje + 30, 'teste'); raise exception 'FALHA T3a';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  begin perform app.v39_lv_excecao_set(ch, ul, gc, true, hoje - 1, 'teste'); raise exception 'FALHA T3b';
  exception when others then if sqlerrm like 'FALHA%' then raise; end if; end;
  ok := ok || 'T3 sem autoconcessao e sem validade passada; ';
  r := app.v39_lv_excecao_set(ch, ul, gc, true, hoje + 400, 'GC sem discipulo');
  if not exists (select 1 from jsonb_array_elements(r->'gcs') x where x->>'gcId' = gc::text and x->'excecao'->>'validoAte' is not null) then raise exception 'FALHA T4 %', r; end if;
  ok := ok || 'T4 Master concede (validade livre); ';

  perform set_config('request.jwt.claims', json_build_object('sub', al, 'role', 'authenticated')::text, true);
  perform app.v39_save_life_home(ch, jsonb_build_object('id', alvo, 'gcId', gc, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando'));
  select count(*) into n from app.life_home_assignments where journey_id = j and exception_id is not null and ended_at is null;
  if n <> 1 then raise exception 'FALHA T5 liberacao %', n; end if;
  select count(*) into n from app.notifications where source_id = j and notification_type = 'lar_de_vida_excecao';
  if n < 1 then raise exception 'FALHA T5 aviso'; end if;
  ok := ok || 'T5 lider libera para si, ' || n || ' aviso(s) acima; ';
  r := app.v39_gc_discipulos(ch);
  if not coalesce(r->'excecoes'->(gc::text), '[]') @> jsonb_build_array(jsonb_build_object('id', ul)) or not (r->'casasExcecao') ? alvo::text then raise exception 'FALHA T6 %', r->'excecoes'; end if;
  ok := ok || 'T6 lista traz excecao; ';
  r := app.v39_lv_registrar_visita(ch, alvo, jsonb_build_object('realizada', 'Sim', 'estava', 'Sim', 'motivoData', 'teste', 'dispositivo', 'computador', 'motivoLocal', 'teste'));
  ok := ok || 'T7 lider registra visita; ';
  begin perform app.v39_lv_decidir(ch, alvo, jsonb_build_object('resultado', 'Não ficou', 'obs', 'teste')); raise exception 'FALHA T8';
  exception when others then if sqlerrm not like '%LV_DECIDE_SUPERVISOR%' then raise; end if; ok := ok || 'T8 lider nao decide [' || sqlerrm || ']; '; end;
  perform app.v39_lv_concluir(ch, alvo, jsonb_build_object('sugestao', 'Ficou'));
  perform private.v39_lv_avisar_decisao(j);
  select count(*) into n from app.notifications where source_id = j and notification_type = 'lar_de_vida_decisao' and user_account_id = ul;
  if n <> 0 then raise exception 'FALHA T9 avisou o lider'; end if;
  select count(*) into n from app.notifications where source_id = j and notification_type = 'lar_de_vida_decisao';
  if n < 1 then raise exception 'FALHA T9 ninguem avisado'; end if;
  ok := ok || 'T9 conclui e avisa acima (' || n || '); ';

  perform set_config('request.jwt.claims', json_build_object('sub', am, 'role', 'authenticated')::text, true);
  perform app.v39_lv_decidir(ch, alvo, jsonb_build_object('resultado', 'Não ficou', 'obs', 'teste'));
  ok := ok || 'T10 Master decide; ';
  perform app.v39_lv_excecao_set(ch, ul, gc, false, null, 'encerrando teste');
  select count(*) into n from app.lv_leader_exceptions where growth_group_id = gc and person_id = pl and ended_at is not null;
  if n < 1 then raise exception 'FALHA T11 historico'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', al, 'role', 'authenticated')::text, true);
  begin perform app.v39_save_life_home(ch, jsonb_build_object('id', alvo2, 'gcId', gc, 'lvDiscipuloId', ul, 'lvStatus', 'acompanhando')); raise exception 'FALHA T11';
  exception when others then if sqlerrm not like '%LV_NAO_APTO%' then raise; end if; ok := ok || 'T11 encerrada nao libera casa nova; '; end;

  -- regressao: pessoa apta continua sendo liberada, sem marca de excecao
  select ua.id into ap from app.user_accounts ua where ua.status = 'active' and private.v39_lv_apto(ch, ua.person_id) limit 1;
  if ap.id is null then ok := ok || 'T12 SEM PESSOA APTA NA DEMO; ';
  else
    perform app.v39_save_life_home(ch, jsonb_build_object('id', alvo2, 'gcId', gc, 'lvDiscipuloId', ap.id, 'lvStatus', 'acompanhando'));
    select count(*) into n from app.life_home_assignments where journey_id = j2 and exception_id is null and ended_at is null;
    if n <> 1 then raise exception 'FALHA T12'; end if;
    perform app.v39_lv_decidir(ch, alvo2, jsonb_build_object('resultado', 'Não ficou', 'obs', 'teste'));
    ok := ok || 'T12 fluxo normal igual (apto libera, lider decide); ';
  end if;
  perform set_config('request.jwt.claims', '', true);
  r := private.v39_lv_avisar();
  if (r->>'erros')::int <> 0 then raise exception 'FALHA T13 %', r; end if;
  ok := ok || 'T13 rotina de avisos sem erro';
  raise exception 'TESTE LV_EXCECAO_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
