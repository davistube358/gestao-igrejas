-- BLOQ_FUNCOES_1: teste com rollback (aplica dentro da transação; nada é gravado)
do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_ua uuid; v_cua uuid; v_person uuid; v_master uuid; v_cen text; v_out text := ''; v_antes text; v_depois text; v_res text; v_part int; v_prev int;
begin
  execute $z$
-- BLOQ_FUNCOES_1: quem é bloqueado deixa as funções; participação no GC e histórico ficam.
-- (depois de LV_LEITURA_1, LV_BLOQUEIO_1 e LV_DEVOLVE_1)

create table if not exists app.v39_block_releases (
  id bigint generated always as identity primary key,
  church_id uuid not null references app.churches(id),
  person_id uuid not null references app.people(id),
  modulo text not null, area text not null, ref_id uuid, label text,
  resultado text not null check (resultado in ('retirada', 'trocar', 'falhou')),
  motivo text not null, detalhe text,
  actor_user_account_id uuid, created_at timestamptz not null default now()
);
alter table app.v39_block_releases enable row level security;
revoke all on app.v39_block_releases from public, anon, authenticated;
create index if not exists v39_block_releases_pessoa on app.v39_block_releases (church_id, person_id, created_at desc);

/* uma lista só: usada na prévia da tela e na retirada */
create or replace function private.v39_funcoes_da_pessoa(p_church_id uuid, p_person_id uuid)
returns table (modulo text, area text, ref_id uuid, label text, acao text)
language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select 'gcs', 'gc_lider', m.id, case lower(m.role_type) when 'leader' then 'Líder do GC ' when 'co_leader' then 'Co-líder do GC '
           when 'host' then 'Anfitrião do GC ' else 'Supervisor do GC ' end || g.name, 'retirar'
    from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
   where g.church_id = p_church_id and m.person_id = p_person_id and m.status = 'active' and m.ended_at is null
     and lower(m.role_type) <> 'participant'
  union all select 'gcs', 'setor_supervisor', s.id, 'Supervisor do setor ' || se.name, 'retirar'
    from app.growth_group_sector_supervisors s join app.growth_group_sectors se on se.id = s.sector_id
   where se.church_id = p_church_id and s.person_id = p_person_id and s.ended_at is null
  union all select 'gcs', 'setor_pastor', se.id, 'Pastor do setor ' || se.name, 'retirar'
    from app.growth_group_sectors se where se.church_id = p_church_id and se.pastor_person_id = p_person_id and se.status = 'active'
  union all select 'gcs', 'discipulado', r.id, 'Discipulador de ' || coalesce(p.preferred_name, p.full_name), 'retirar'
    from app.leadership_relationships r join app.people p on p.id = r.follower_person_id
   where r.church_id = p_church_id and r.leader_person_id = p_person_id and r.status = 'active' and r.ended_at is null
  union all select 'gcs', 'gc_anfitriao', e.id, 'Anfitrião do encontro de ' || to_char(e.meeting_date, 'DD/MM') || ' (' || g.name || ')', 'retirar'
    from app.growth_group_meetings e join app.growth_groups g on g.id = e.growth_group_id
   where g.church_id = p_church_id and e.host_person_id = p_person_id and e.meeting_date >= current_date and e.status <> 'cancelled' and e.completed_at is null
  union all select 'gcs', 'delegacao', d.override_id, 'Liberação dada pelo líder do GC ' || g.name, 'retirar'
    from app.gc_delegation_grants d join app.growth_groups g on g.id = d.growth_group_id
    join app.user_permission_overrides o on o.id = d.override_id and o.revoked_at is null
   where d.church_id = p_church_id and d.person_id = p_person_id
  union all select 'ministries', 'min_lider', mi.id, case when mi.leader_person_id = p_person_id then 'Líder de ' else 'Auxiliar de ' end || mi.name, 'retirar'
    from app.ministries mi where mi.church_id = p_church_id and mi.status <> 'closed'
     and (mi.leader_person_id = p_person_id or mi.assistant_person_id = p_person_id)
  union all select 'ministries', 'equipe_lider', t.id, 'Líder da equipe ' || t.name, 'retirar'
    from app.ministry_teams t join app.ministries mi on mi.id = t.ministry_id
   where mi.church_id = p_church_id and t.leader_person_id = p_person_id and t.is_active
  union all select 'ministries', 'escala', s.id, 'Escala de ' || to_char(e.starts_at at time zone 'America/Sao_Paulo', 'DD/MM') || ' - ' || e.name, 'retirar'
    from app.ministry_event_staff s join app.church_events e on e.id = s.event_id
   where s.church_id = p_church_id and s.person_id = p_person_id and s.status = 'active' and e.starts_at > now()
  union all select 'ministries', 'min_membro', m.id, 'Equipe do ministério ' || mi.name, 'retirar'
    from app.ministry_memberships m join app.ministries mi on mi.id = m.ministry_id
   where m.church_id = p_church_id and m.person_id = p_person_id and m.status in ('requested', 'active', 'paused')
  union all select 'ministries', 'delegacao', d.override_id, 'Liberação dada pelo líder de ' || mi.name, 'retirar'
    from app.min_delegation_grants d join app.ministries mi on mi.id = d.ministry_id
    join app.user_permission_overrides o on o.id = d.override_id and o.revoked_at is null
   where d.church_id = p_church_id and d.person_id = p_person_id
  union all select 'kids', 'escala_kids', s.id, 'Escala do Kids de ' || to_char(e.starts_at at time zone 'America/Sao_Paulo', 'DD/MM') || ' - ' || r.name, 'retirar'
    from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id join app.church_events e on e.id = r.event_id
   where s.church_id = p_church_id and s.person_id = p_person_id and s.status = 'active' and e.starts_at > now()
  union all select 'worship', 'escala_culto', a.id, 'Escala do culto de ' || to_char(w.service_date, 'DD/MM') || ' - ' || w.title, 'retirar'
    from app.worship_service_assignments a join app.worship_services w on w.id = a.worship_service_id
    join app.church_people cp on cp.person_id = a.person_id and cp.church_id = p_church_id
   where a.person_id = p_person_id and a.status in ('assigned', 'confirmed') and w.service_date >= current_date
  union all select 'events', 'evento', e.id, 'Responsável pelo evento ' || e.name, 'retirar'
    from app.church_events e where e.church_id = p_church_id and e.responsible_person_id = p_person_id and e.starts_at > now() and e.status <> 'cancelled'
  union all select 'general_meetings', 'reuniao', g.id, 'Responsável pela reunião ' || g.title, 'retirar'
    from app.general_meetings g where g.church_id = p_church_id and g.responsible_person_id = p_person_id and g.starts_at > now() and g.status <> 'cancelled'
  union all select 'institute', 'turma', s.id, 'Equipe de uma turma do Instituto', 'retirar'
    from app.institute_offering_staff s join app.church_people cp on cp.person_id = s.person_id and cp.church_id = p_church_id
   where s.person_id = p_person_id and s.status in ('planned', 'active')
  union all select 'institute', 'profissional', h.id, 'Profissional de saúde do Instituto', 'retirar'
    from app.institute_health_professionals h where h.church_id = p_church_id and h.person_id = p_person_id and h.status = 'active'
  union all select 'financial', 'cartao', c.id, 'Responsável pelo cartão ' || c.name, 'trocar'
    from app.financial_cards c where c.church_id = p_church_id and c.responsible_person_id = p_person_id and c.status = 'active'
  union all select 'financial', 'campanha', c.id, 'Responsável pela campanha ' || c.name, 'trocar'
    from app.financial_campaigns c where c.church_id = p_church_id and c.responsible_person_id = p_person_id and c.status in ('draft', 'planned', 'active')
  union all select 'planning', 'acao', a.id, 'Ação do planejamento: ' || a.title, 'retirar'
    from app.sp_actions a where a.church_id = p_church_id and a.responsible_person_id = p_person_id and a.status not in ('done', 'cancelled')
  union all select 'atendimento', 'conversa', c.id, 'Conversa do WhatsApp atribuída', 'retirar'
    from app.atend_conversations c join app.user_accounts ua on ua.id = c.assigned_user_account_id
   where c.church_id = p_church_id and ua.person_id = p_person_id and c.status <> 'closed'
  union all select 'pastoral', 'agenda', a.id, 'Agenda pastoral ' || a.title, 'retirar'
    from app.pastoral_agendas a where a.church_id = p_church_id and a.person_id = p_person_id and a.active
  union all select 'life_home', 'casa', a.id, 'Lar de Vida de ' || coalesce(p.preferred_name, p.full_name), 'retirar'
    from app.life_home_assignments a join app.life_home_journeys j on j.id = a.journey_id join app.people p on p.id = j.person_id
   where j.church_id = p_church_id and a.responsible_person_id = p_person_id and a.ended_at is null and a.status in ('pending', 'active', 'paused')
$f$;
revoke all on function private.v39_funcoes_da_pessoa(uuid, uuid) from public, anon, authenticated;

create or replace function private.v39_devolver_funcoes(p_church_id uuid, p_person_id uuid, p_motivo text, p_modulo text default null)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  r record; v_actor uuid := app.current_user_account_id(); v_n int := 0; v_res text; v_det text; v_lista text := '';
  v_nome text; v_gc uuid; v_min uuid; v_p uuid; v_avisos int; v_st date;
begin
  /* igreja cancelada suspende todos os acessos de uma vez: nada é desfeito */
  if not exists (select 1 from app.churches c where c.id = p_church_id and c.status = 'active') then return 0; end if;
  select coalesce(preferred_name, full_name) into v_nome from app.people where id = p_person_id;

  for r in select * from private.v39_funcoes_da_pessoa(p_church_id, p_person_id) f where p_modulo is null or f.modulo = p_modulo
  loop
    v_res := 'retirada'; v_det := null; v_gc := null; v_min := null;
    begin
      case r.area
        when 'gc_lider' then
          select growth_group_id into v_gc from app.growth_group_memberships where id = r.ref_id;
          update app.growth_group_memberships set status = 'ended', end_reason = p_motivo,
                 ended_at = greatest(current_date, coalesce(started_at, current_date)) where id = r.ref_id;
          if not exists (select 1 from app.growth_group_memberships m where m.growth_group_id = v_gc and m.person_id = p_person_id
                           and m.status = 'active' and m.ended_at is null) then
            insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at)
            values (v_gc, p_person_id, 'participant', 'active', current_date);
          end if;
        when 'setor_supervisor' then
          update app.growth_group_sector_supervisors set end_reason = p_motivo,
                 ended_at = greatest(current_date, started_at::date) where id = r.ref_id;
        when 'setor_pastor' then update app.growth_group_sectors set pastor_person_id = null where id = r.ref_id;
        when 'discipulado' then
          update app.leadership_relationships set status = 'ended', end_reason = p_motivo, ended_by_user_account_id = v_actor,
                 ended_at = greatest(current_date, started_at::date) where id = r.ref_id;
        when 'gc_anfitriao' then update app.growth_group_meetings set host_person_id = null where id = r.ref_id;
        when 'delegacao' then
          update app.user_permission_overrides set revoked_at = now(), revocation_reason = p_motivo,
                 revoked_by_user_account_id = coalesce(v_actor, granted_by_user_account_id) where id = r.ref_id;
        when 'min_lider' then
          update app.ministries set leader_person_id = nullif(leader_person_id, p_person_id),
                 assistant_person_id = nullif(assistant_person_id, p_person_id) where id = r.ref_id;
        when 'equipe_lider' then update app.ministry_teams set leader_person_id = null where id = r.ref_id;
        when 'escala' then
          update app.ministry_event_staff set status = 'removed', removed_at = now(), removed_reason = p_motivo where id = r.ref_id;
        when 'min_membro' then
          select ministry_id into v_min from app.ministry_memberships where id = r.ref_id;
          update app.ministry_memberships set
                 status = case when status = 'requested' then 'cancelled' else 'ended' end,
                 ended_at = case when status <> 'requested' then now() end, end_reason = case when status <> 'requested' then p_motivo end,
                 cancelled_at = case when status = 'requested' then now() end,
                 cancellation_reason = case when status = 'requested' then p_motivo end
           where id = r.ref_id;
        when 'escala_kids' then
          update app.kids_event_room_staff set status = 'removed', removed_at = now(), removed_reason = p_motivo where id = r.ref_id;
        when 'escala_culto' then
          update app.worship_service_assignments set status = 'cancelled', cancellation_reason = p_motivo where id = r.ref_id;
        when 'evento' then update app.church_events set responsible_person_id = null where id = r.ref_id;
        when 'reuniao' then update app.general_meetings set responsible_person_id = null where id = r.ref_id;
        when 'turma' then
          update app.institute_offering_staff set status = 'ended', valid_until = now() where id = r.ref_id;
        when 'profissional' then update app.institute_health_professionals set status = 'inactive' where id = r.ref_id;
        when 'acao' then update app.sp_actions set responsible_person_id = null where id = r.ref_id;
        when 'conversa' then
          update app.atend_conversations set assigned_user_account_id = null,
                 status = case when status = 'human' then 'waiting' else status end where id = r.ref_id;
        when 'agenda' then update app.pastoral_agendas set active = false where id = r.ref_id;
        when 'casa' then perform private.v39_lv_devolver(p_church_id, p_person_id, p_motivo);
        else v_res := 'trocar';   /* cartão e campanha exigem responsável: a tesouraria escolhe */
      end case;
    exception when others then v_res := 'falhou'; v_det := left(sqlerrm, 500);
    end;

    insert into app.v39_block_releases (church_id, person_id, modulo, area, ref_id, label, resultado, motivo, detalhe, actor_user_account_id)
    values (p_church_id, p_person_id, r.modulo, r.area, r.ref_id, r.label, v_res, p_motivo, v_det, v_actor);
    v_n := v_n + 1;
    v_lista := v_lista || '; ' || r.label || case v_res when 'trocar' then ' (trocar o responsável)' when 'falhou' then ' (NÃO retirada: conferir)' else '' end;

    if v_res = 'retirada' and v_gc is not null then
      for v_p in select distinct m.person_id from app.growth_group_memberships m
                  where m.growth_group_id = v_gc and m.status = 'active' and m.ended_at is null
                    and lower(m.role_type) in ('leader', 'co_leader') and m.person_id <> p_person_id
      loop
        perform private.v39_notify(p_church_id, v_p, 'bloqueio_funcoes', 'GC: função retirada', coalesce(v_nome, 'Uma pessoa') || ' deixou de ser: '
                  || r.label || '.', 'growth_group', v_gc, '{}'::jsonb, 'high');
      end loop;
    end if;
    if v_res = 'retirada' and v_min is not null then
      for v_p in select distinct x from app.ministries mi, unnest(array[mi.leader_person_id, mi.assistant_person_id]) x
                  where mi.id = v_min and x is not null and x <> p_person_id
      loop
        perform private.v39_notify(p_church_id, v_p, 'bloqueio_funcoes', 'Ministério: pessoa saiu da equipe', coalesce(v_nome, 'Uma pessoa')
                  || ' saiu: ' || r.label || '. Confira as escalas.', 'ministry', v_min, '{}'::jsonb, 'high');
      end loop;
    end if;
  end loop;

  if v_n > 0 then
    for v_p in select distinct ua.person_id from app.user_profile_assignments upa
                 join app.access_profiles ap on ap.id = upa.profile_id and ap.code in ('master', 'pastor', 'president_pastor') and ap.is_active
                 join app.church_user_access cua on cua.id = upa.church_user_access_id and cua.status = 'active' and cua.church_id = p_church_id
                 join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active'
                where (upa.valid_until is null or upa.valid_until > now()) and ua.person_id is not null and ua.person_id <> p_person_id
    loop
      perform private.v39_notify(p_church_id, v_p, 'bloqueio_funcoes', 'Bloqueio: escolha quem segue',
                coalesce(v_nome, 'Uma pessoa') || ' — ' || substr(v_lista, 3), 'person', p_person_id, '{}'::jsonb, 'high');
    end loop;
  end if;
  return v_n;
end $f$;
revoke all on function private.v39_devolver_funcoes(uuid, uuid, text, text) from public, anon, authenticated;

create or replace function private.v39_lv_tg_bloqueio()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare r record; v_mod text;
begin
  /* o bloqueio nunca pode falhar por causa da retirada das funções */
  begin
    if tg_table_name = 'user_permission_overrides' then
      select p.module_code into v_mod from app.permissions p where p.id = new.permission_id;
      /* Lar de Vida: qualquer bloqueio do módulo. Demais: só quando o módulo inteiro foi bloqueado. */
      if v_mod <> 'life_home' and exists (select 1 from app.permissions p where p.module_code = v_mod and coalesce(p.is_active, true)
            and not exists (select 1 from app.user_permission_overrides o where o.church_user_access_id = new.church_user_access_id
                              and o.permission_id = p.id and o.effect = 'deny' and o.revoked_at is null)) then
        return new;
      end if;
      for r in select cua.church_id, ua.person_id from app.church_user_access cua
                 join app.user_accounts ua on ua.id = cua.user_account_id
                where cua.id = new.church_user_access_id and ua.person_id is not null loop
        perform private.v39_devolver_funcoes(r.church_id, r.person_id, 'Bloqueio do módulo na ficha', v_mod);
      end loop;
    elsif tg_table_name = 'church_user_access' then
      for r in select ua.person_id from app.user_accounts ua where ua.id = new.user_account_id and ua.person_id is not null loop
        perform private.v39_devolver_funcoes(new.church_id, r.person_id, 'Acesso bloqueado');
      end loop;
    else
      for r in select cua.church_id from app.church_user_access cua where cua.user_account_id = new.id loop
        if new.person_id is not null then
          perform private.v39_devolver_funcoes(r.church_id, new.person_id, 'Conta bloqueada');
        end if;
      end loop;
    end if;
  exception when others then
    raise warning '[BLOQ_FUNCOES_1] %: %', tg_table_name, sqlerrm;
  end;
  return new;
end $f$;

/* prévia para a tela, antes de suspender ou bloquear */
create or replace function app.v39_block_preview(p_church_id uuid, p_user_account_id uuid, p_module_code text default null)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_person uuid;
begin
  if app.current_user_account_id() is null or not app.v39_has_church_access(p_church_id)
     or not (private.has_active_profile_in_church(p_church_id, array['master'])
             or app.has_permission('access.user.suspend', p_church_id, 'church', p_church_id)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  select ua.person_id into v_person from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
   where ua.id = p_user_account_id and cua.church_id = p_church_id limit 1;
  return jsonb_build_object('ok', true, 'funcoes', coalesce((select jsonb_agg(jsonb_build_object('modulo', f.modulo, 'texto', f.label, 'acao', f.acao)
            order by f.modulo, f.label) from private.v39_funcoes_da_pessoa(p_church_id, v_person) f
           where p_module_code is null or f.modulo = p_module_code), '[]'::jsonb));
end $f$;
revoke all on function app.v39_block_preview(uuid, uuid, text) from public, anon;
grant execute on function app.v39_block_preview(uuid, uuid, text) to authenticated;

$z$;
  select ua.auth_user_id into v_master from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_demo and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id join app.access_profiles p on p.id = u.profile_id and p.code = 'master' limit 1;
  select ua.id, c.id, ua.person_id into v_ua, v_cua, v_person
    from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.church_id = v_demo and c.status = 'active'
   where ua.status = 'active' and ua.person_id is not null and ua.auth_user_id <> v_master
     and not exists (select 1 from app.user_profile_assignments u join app.access_profiles p on p.id = u.profile_id and p.code = 'master' where u.church_user_access_id = c.id)
   order by (select count(*) from private.v39_funcoes_da_pessoa(v_demo, ua.person_id)) desc limit 1;

  /* dá à pessoa funções extras para exercitar mais ramos */
  update app.ministries set assistant_person_id = v_person where id = (select id from app.ministries where church_id = v_demo and status = 'active' and leader_person_id is distinct from v_person limit 1);
  update app.growth_group_sectors set pastor_person_id = v_person where id = (select id from app.growth_group_sectors where church_id = v_demo and status = 'active' limit 1);
  update app.sp_actions set responsible_person_id = v_person where id = (select id from app.sp_actions where church_id = v_demo and status not in ('done','cancelled') limit 1);
  update app.pastoral_agendas set person_id = v_person, active = true where id = (select id from app.pastoral_agendas where church_id = v_demo limit 1);

  /* líder de GC, escalas, evento e cartão (o que existir na Demo) */
  declare v_gc uuid; begin
    select id into v_gc from app.growth_groups where church_id = v_demo and status = 'active' limit 1;
    update app.growth_group_memberships set status = 'ended', ended_at = current_date, end_reason = 'teste' where person_id = v_person and status = 'active' and ended_at is null;
    insert into app.growth_group_memberships (growth_group_id, person_id, role_type, status, started_at) values (v_gc, v_person, 'co_leader', 'active', current_date);
  exception when others then v_out := v_out || ' [prep gc: ' || sqlerrm || ']';
  end;
  begin update app.church_events set starts_at = now() + interval '5 days', ends_at = now() + interval '5 days 2 hours'
          where id in ((select s.event_id from app.ministry_event_staff s where s.church_id = v_demo and s.status = 'active' limit 1),
                       (select r.event_id from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id where s.church_id = v_demo and s.status = 'active' limit 1));
  exception when others then v_out := v_out || ' [prep data: ' || sqlerrm || ']'; end;
  begin update app.ministry_event_staff set person_id = v_person where id = (select s.id from app.ministry_event_staff s join app.church_events e on e.id = s.event_id
          where s.church_id = v_demo and s.status = 'active' and e.starts_at > now() limit 1);
  exception when others then v_out := v_out || ' [prep escala: ' || sqlerrm || ']'; end;
  begin update app.kids_event_room_staff set person_id = v_person where id = (select s.id from app.kids_event_room_staff s join app.kids_event_rooms r on r.id = s.event_room_id
          join app.church_events e on e.id = r.event_id where s.church_id = v_demo and s.status = 'active' and e.starts_at > now() limit 1);
  exception when others then v_out := v_out || ' [prep kids: ' || sqlerrm || ']'; end;
  begin update app.church_events set responsible_person_id = v_person where id = (select id from app.church_events where church_id = v_demo and starts_at > now() and status <> 'cancelled' limit 1);
  exception when others then v_out := v_out || ' [prep evento: ' || sqlerrm || ']'; end;
  begin update app.financial_cards set responsible_person_id = v_person where id = (select id from app.financial_cards where church_id = v_demo and status = 'active' limit 1);
  exception when others then v_out := v_out || ' [prep cartao: ' || sqlerrm || ']'; end;

  foreach v_cen in array array['suspende acesso', 'bloqueia so GC', 'igreja cancelada'] loop
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', v_master, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_master::text, true);
      select string_agg(area, ',' order by area) into v_antes from private.v39_funcoes_da_pessoa(v_demo, v_person);
      v_prev := jsonb_array_length(app.v39_block_preview(v_demo, v_ua)->'funcoes');
      if v_cen = 'suspende acesso' then
        update app.church_user_access set status = 'suspended' where id = v_cua;
      elsif v_cen = 'bloqueia so GC' then
        perform app.v39_set_user_module_access(v_demo, v_ua, 'gcs', 'bloquear', 'teste');
      else
        update app.churches set status = 'inactive', deactivated_at = now() where id = v_demo;
        update app.church_user_access set status = 'suspended' where id = v_cua;
      end if;
      select string_agg(area, ',' order by area) into v_depois from private.v39_funcoes_da_pessoa(v_demo, v_person);
      select string_agg(x, ' ') into v_res from (select resultado || ':' || area || coalesce(' (' || detalhe || ')', '') x from app.v39_block_releases
        where person_id = v_person order by area) z;
      select count(*) into v_part from app.growth_group_memberships where person_id = v_person and status = 'active' and ended_at is null and role_type = 'participant';
      raise exception using errcode = 'P0099', message = format(E'\n[%s] previa=%s antes=%s | restou=%s | registro=%s | participa_gc=%s', v_cen, v_prev, v_antes, v_depois, v_res, v_part);
    exception when sqlstate 'P0099' then v_out := v_out || sqlerrm;
    end;
  end loop;
  raise exception 'TESTE BLOQ_FUNCOES_1 CONCLUIDO (nada foi gravado):%', v_out;
end $t$;
