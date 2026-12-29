-- AJUSTES_IGREJA_1: teste com rollback (nada é gravado)
do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001'; v_viver uuid; u record; r jsonb; v_out text := ''; v_neg text;
begin
  execute $ddl$
create or replace function app.v39_church_adjustments_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $fx$
declare v_master boolean; v_padrao jsonb; v_pessoas jsonb := null; v_total int;
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master','pastor']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
  end if;
  v_master := private.has_active_profile_in_church(p_church_id, array['master']);

  -- Regras da igreja que diferem do padrão do 2Gather
  with nivel as (select ap.code, ap.name from app.access_profiles ap where ap.church_id is null),
  regras as (
    select 1 ordem, 'Módulos por nível' area, coalesce(n.name, x.level_code) quem, m.name oque, x.enabled agora,
           coalesce(d.enabled, false) padrao, x.updated_at em
      from app.level_modules x
      join app.access_modules m on m.code = x.module_code and m.is_active
      left join nivel n on n.code = x.level_code
      left join app.level_modules d on d.church_id is null and d.level_code = x.level_code and d.module_code = x.module_code
     where x.church_id = p_church_id
    union all
    select 2, 'Funções por nível e adicionais', coalesce(n.name, x.level_code), p.name, x.allowed,
           case when f.module_code is not null or not (x.level_code = any (private.v39_adicionais()))
                then coalesce(d.allowed, false)
                else exists (select 1 from app.profile_permissions pp join app.access_profiles a on a.id = pp.profile_id
                              where a.church_id is null and a.code = x.level_code and pp.permission_id = p.id
                                and pp.effect = 'allow' and pp.requires_additional_authorization = false) end,
           x.updated_at
      from app.level_permission_defaults x
      join app.permissions p on p.id = x.permission_id and p.is_active
      left join app.access_module_functions f on f.permission_id = p.id
      left join nivel n on n.code = x.level_code
      left join app.level_permission_defaults d on d.church_id is null and d.level_code = x.level_code and d.permission_id = x.permission_id
     where x.church_id = p_church_id
    union all
    select 3, 'Funções no GC', case x.role when 'lideranca' then 'Liderança do GC' else 'Participante do GC' end, p.name, x.allowed,
           coalesce(d.allowed, false), x.updated_at
      from app.gc_role_defaults x
      join app.permissions p on p.id = x.permission_id and p.is_active
      left join app.gc_role_defaults d on d.church_id is null and d.role = x.role and d.permission_id = x.permission_id
     where x.church_id = p_church_id
    union all
    select 4, 'Funções no ministério', case x.role when 'lider' then 'Líder do ministério' else 'Voluntário da equipe' end, p.name, x.allowed,
           coalesce(d.allowed, false), x.updated_at
      from app.min_role_defaults x
      join app.permissions p on p.id = x.permission_id and p.is_active
      left join app.min_role_defaults d on d.church_id is null and d.role = x.role and d.permission_id = x.permission_id
     where x.church_id = p_church_id
    union all
    select 5, 'Delegação', 'Líder de GC pode liberar', p.name, s.enabled, false, s.updated_at
      from app.gc_delegation_settings s join app.permissions p on p.id = s.permission_id and p.is_active
     where s.church_id = p_church_id
    union all
    select 6, 'Delegação', 'Líder de ministério pode liberar', p.name, s.enabled, false, s.updated_at
      from app.min_delegation_settings s join app.permissions p on p.id = s.permission_id and p.is_active
     where s.church_id = p_church_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('area', r.area, 'quem', r.quem, 'oque', r.oque, 'agora', r.agora,
                                               'em', r.em::date) order by r.ordem, r.quem, r.oque), '[]'::jsonb)
    into v_padrao from regras r where r.agora is distinct from r.padrao;

  -- Ajustes feitos para pessoas específicas (nomes só para o Master)
  with itens as (
    select c.user_account_id uid,
           case o.effect when 'allow' then 'liberado' else 'bloqueado' end tipo, p.name oque,
           o.justification motivo, o.valid_from desde, o.valid_until ate
      from app.user_permission_overrides o
      join app.church_user_access c on c.id = o.church_user_access_id and c.church_id = p_church_id and c.status = 'active'
                                   and (c.ended_at is null or c.ended_at > now())
      join app.permissions p on p.id = o.permission_id and p.is_active
     where o.revoked_at is null and o.valid_from <= now() and (o.valid_until is null or o.valid_until > now())
    union all
    select c.user_account_id, 'liberado', 'Executar as visitas do Lar de Vida (exceção de líder)', e.reason, e.granted_at, e.valid_until
      from app.lv_leader_exceptions e
      join app.user_accounts ua on ua.person_id = e.person_id and ua.status = 'active'
      join app.church_user_access c on c.user_account_id = ua.id and c.church_id = p_church_id and c.status = 'active'
                                   and (c.ended_at is null or c.ended_at > now())
     where e.church_id = p_church_id and e.ended_at is null and (e.valid_until is null or e.valid_until >= current_date)
    union all
    select c.user_account_id, 'liberado', 'Acesso financeiro e exclusões (Pastor)', u.assignment_reason, u.valid_from, u.valid_until
      from app.user_profile_assignments u
      join app.access_profiles a on a.id = u.profile_id and a.code = 'senior_pastor'
      join app.church_user_access c on c.id = u.church_user_access_id and c.church_id = p_church_id and c.status = 'active'
                                   and (c.ended_at is null or c.ended_at > now())
     where u.valid_from <= now() and (u.valid_until is null or u.valid_until > now())
  ), por as (
    select i.uid, coalesce(pe.preferred_name, pe.full_name) nome,
           jsonb_agg(jsonb_build_object('tipo', i.tipo, 'oque', i.oque, 'motivo', i.motivo, 'desde', i.desde::date, 'ate', i.ate::date)
                     order by i.tipo, i.oque) itens
      from itens i
      join app.user_accounts ua on ua.id = i.uid
      join app.people pe on pe.id = ua.person_id
     group by 1, 2
  )
  select count(*), case when v_master then coalesce(jsonb_agg(jsonb_build_object('nome', nome, 'itens', itens) order by nome), '[]'::jsonb) end
    into v_total, v_pessoas from por;

  return jsonb_build_object('regras', v_padrao, 'totalPessoas', v_total, 'pessoas', v_pessoas);
end $fx$;
$ddl$;
  select id into v_viver from app.churches where name like 'Viver%';
  for u in
    select c.id cid, c.name igreja, x.papel, ua.auth_user_id sub
      from app.churches c
      cross join lateral (values ('master'),('pastor'),('leader')) x(papel)
      cross join lateral (
        select a.user_account_id from app.church_user_access a
          join app.user_profile_assignments upa on upa.church_user_access_id = a.id and upa.valid_from <= now() and (upa.valid_until is null or upa.valid_until > now())
          join app.access_profiles ap on ap.id = upa.profile_id and ap.code = x.papel
         where a.church_id = c.id and a.status = 'active'
           and (x.papel <> 'leader' or not exists (select 1 from app.user_profile_assignments u2 join app.access_profiles p2 on p2.id = u2.profile_id
                  where u2.church_user_access_id = a.id and p2.code in ('master','pastor')))
         limit 1) a
      join app.user_accounts ua on ua.id = a.user_account_id
     where c.id in (v_demo, v_viver)
     order by 2, 3
  loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.sub, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u.sub::text, true);
    begin
      r := app.v39_church_adjustments_get(u.cid);
      v_out := v_out || format(' | %s/%s: regras=%s pessoas=%s nomes=%s', left(u.igreja, 5), u.papel, jsonb_array_length(r->'regras'), r->>'totalPessoas',
                               coalesce(jsonb_array_length(nullif(r->'pessoas', 'null'::jsonb))::text, 'ocultos'));
      if u.papel = 'master' and u.cid = v_viver then v_out := v_out || ' regras=' || (select string_agg((x->>'quem') || ':' || (x->>'oque') || '=' || (x->>'agora'), '; ') from jsonb_array_elements(r->'regras') x); end if;
    exception when others then
      v_out := v_out || format(' | %s/%s: recusado (%s)', left(u.igreja, 5), u.papel, left(sqlerrm, 40));
    end;
    if u.papel = 'master' and u.cid = v_demo then
      begin perform app.v39_church_adjustments_get(v_viver); v_neg := 'FALHA: viu outra igreja'; exception when others then v_neg := 'recusado'; end;
    end if;
  end loop;
  raise exception 'TESTE AJUSTES_IGREJA_1 CONCLUIDO (nada foi gravado):% | outra igreja=%', v_out, v_neg;
end $t$;
