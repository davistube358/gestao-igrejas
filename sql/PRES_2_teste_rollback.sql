-- PRES_2: teste com rollback (nada é gravado)
do $x$
declare
  u record; v_antes jsonb := '{}'; v_dep jsonb; v_cua uuid; v_err text;
begin
  create function pg_temp.como(p_conta uuid) returns void language plpgsql as $c$
  declare a uuid; begin
    select auth_user_id into strict a from app.user_accounts where id = p_conta;
    if a is null then raise exception 'conta sem login: %', p_conta; end if;
    perform set_config('request.jwt.claims', jsonb_build_object('sub', a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', a::text, true);
  end $c$;
  create function pg_temp.foto(p_church uuid) returns jsonb language sql as $c$
    select jsonb_build_object(
      'perms', (select jsonb_agg(p.code order by p.code) from app.permissions p where p.is_active and app.has_permission(p.code, p_church, 'church', p_church)),
      'menu', (app.v39_my_menu(p_church)->'chaves') - array['presidente','financeiro','relFin'],
      'despesa', private.can_create_expense(p_church), 'fluxo', private.can_view_financial_workflow(p_church),
      'lanc', private.pastor_can_view_financial_church(p_church), 'valores', private.v39_gc_ver_valores(p_church, null),
      'assinatura', app.v39_church_subscription_status(p_church)->'permitido')
  $c$;
  create temp table quem on commit drop as
    select case when p.full_name = 'Rafael Henrique Ferreira' then 'pres' else 'comum' end papel, ua.id conta, cua.church_id, cua.id cua
      from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id join app.people p on p.id = ua.person_id
     where cua.status = 'active' and p.full_name in ('Rafael Henrique Ferreira', 'Ricardo Almeida')
       and exists (select 1 from app.user_profile_assignments x join app.access_profiles a on a.id = x.profile_id
                    where x.church_user_access_id = cua.id and a.code = 'pastor' and (x.valid_until is null or x.valid_until > now()));
  if (select count(*) from quem) <> 2 then raise exception 'esperava 2 pastores de teste'; end if;
  for u in select * from quem loop
    perform pg_temp.como(u.conta);
    v_antes := v_antes || jsonb_build_object(u.papel, pg_temp.foto(u.church_id));
  end loop;

  execute $pres2$
do $t$
declare
  c_motivo constant text := 'PRES_2: financeiro, assinatura e reabertura so com o Pastor Presidente (Diogo, 24/12/2026)';
  v_pastor uuid; v_pres uuid; v_codes uuid[]; r record; v_def text; v_n int;
begin
  select id into strict v_pastor from app.access_profiles where code = 'pastor' and church_id is null;
  select id into strict v_pres from app.access_profiles where code = 'senior_pastor';

  -- 1. permissões financeiras do nível Pastor passam para o perfil Presidente
  select array_agg(p.id) into v_codes from app.permissions p
   where (p.module_code = 'financial' or p.code like '%financial%')
     and (exists (select 1 from app.profile_permissions x where x.profile_id = v_pastor and x.permission_id = p.id and x.effect = 'allow')
       or exists (select 1 from app.level_permission_defaults d where d.level_code = 'pastor' and d.permission_id = p.id and d.allowed));
  insert into app.profile_permissions (profile_id, permission_id, effect)
  select v_pres, x, 'allow' from unnest(v_codes) x
   where not exists (select 1 from app.profile_permissions y where y.profile_id = v_pres and y.permission_id = x);
  insert into app.access_profile_revoke_log (migration, profile_id, permission_id, effect, requires_additional_authorization, original_created_at, original_created_by, reason)
  select 'PRES_2', profile_id, permission_id, effect, requires_additional_authorization, created_at, created_by, c_motivo
    from app.profile_permissions where profile_id = v_pastor and permission_id = any (v_codes);
  delete from app.profile_permissions where profile_id = v_pastor and permission_id = any (v_codes);
  update app.level_permission_defaults set allowed = false, reason = c_motivo, updated_at = now()
   where level_code = 'pastor' and permission_id = any (v_codes) and allowed;

  -- 2. regras fixas: cada troca precisa achar o texto exatamente uma vez
  for r in select * from (values
    ('private.can_create_expense', $a$array['master','pastor','secretary','treasury'])$a$,
       $b$array['master','secretary','treasury']) or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)$b$),
    ('private.can_view_financial_workflow', $a$array['master','pastor','secretary','treasury'])$a$,
       $b$array['master','secretary','treasury']) or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)$b$),
    ('private.pastor_can_view_financial_church', $a$private.has_active_profile_in_church(p_church_id,array['pastor'])$a$,
       $b$private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)$b$),
    ('app.v39_fin_entity_save', $a$private.has_active_profile_in_church(p_church_id, array['master','pastor'])$a$,
       $b$private.has_active_profile_in_church(p_church_id, array['master']) or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)$b$),
    ('private.v39_gc_ver_valores', $a$array['master', 'pastor', 'treasury'])$a$,
       $b$array['master', 'treasury']) or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)$b$),
    ('app.v39_save_gc_meeting_summary', $a$private.has_active_profile_in_church(v_m.church_id, array['master','pastor'])$a$,
       $b$private.has_active_profile_in_church(v_m.church_id, array['master']) or private.v39_pastor_presidente(app.current_user_account_id(), v_m.church_id)$b$),
    ('private.v39_gc_pode', $a$if private.has_active_profile_in_church(v_ch, array['pastor']) then return true; end if;$a$,
       $b$if private.has_active_profile_in_church(v_ch, array['pastor']) and (p_permission_code <> 'gcs.financial.report' or private.v39_pastor_presidente(app.current_user_account_id(), v_ch)) then return true; end if;$b$),
    ('app.v39_registro_reabrir', $a$if not private.has_active_profile_in_church(p_church_id, array['master','pastor']) then$a$,
       $b$if not private.has_active_profile_in_church(p_church_id, array['master']) and not private.v39_pastor_presidente(v_me, p_church_id) then$b$),
    ('app.v39_registro_reabrir', $a$'So master ou pastor reabre'$a$, $b$'So master ou pastor presidente reabre'$b$),
    ('app.v39_church_subscription_status', $a$not private.v39_master_ou_pastor(v_me, p_church_id)$a$,
       $b$not (private.v39_pastor_presidente(v_me, p_church_id) or private.has_active_profile_in_church(p_church_id, array['master']))$b$),
    ('app.v39_church_subscription_cancel', $a$not private.v39_master_ou_pastor(v_me, p_church_id)$a$,
       $b$not (private.v39_pastor_presidente(v_me, p_church_id) or private.has_active_profile_in_church(p_church_id, array['master']))$b$),
    ('app.v39_church_subscription_resume', $a$not private.v39_master_ou_pastor(v_me, p_church_id)$a$,
       $b$not (private.v39_pastor_presidente(v_me, p_church_id) or private.has_active_profile_in_church(p_church_id, array['master']))$b$),
    ('app.v39_gab_agenda_delete', $a$if not private.v39_gab_owner(p_church_id, p_id) then$a$,
       $b$if not private.v39_gab_owner(p_church_id, p_id) and not private.v39_pastor_presidente(app.current_user_account_id(), p_church_id) then$b$),
    ('app.v39_my_menu', $a$return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', v_ch);$a$,
       $b$v_ch := v_ch || jsonb_build_object('presidente', private.v39_pastor_presidente(app.current_user_account_id(), p_church_id));
      if private.has_active_profile_in_church(p_church_id, array['pastor']) then
        v_ch := v_ch || jsonb_build_object('financeiro', private.v39_pode(p_church_id, 'financial.reports.view'), 'relFin', private.v39_pode(p_church_id, 'financial.reports.view'));
      end if;
      return jsonb_build_object('versao', 'ACESSO_MOD_2', 'chaves', v_ch);$b$)
  ) as t(fn, de, para) loop
    v_def := pg_get_functiondef(r.fn::regproc);
    v_n := (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de);
    if v_n <> 1 then raise exception 'PRES_2: % mudou (% ocorrencias de %)', r.fn, v_n, r.de; end if;
    execute replace(v_def, r.de, r.para);
  end loop;

  -- 3. quem deixa de ser Pastor perde a marca de Presidente
  create or replace function private.v39_pres_tg() returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app'
  as $f$
  begin
    if exists (select 1 from app.access_profiles a where a.id = new.profile_id and a.code = 'pastor')
       and not exists (select 1 from app.user_profile_assignments x where x.church_user_access_id = new.church_user_access_id
                        and x.profile_id = new.profile_id and (x.valid_until is null or x.valid_until > now())) then
      update app.user_profile_assignments y set valid_until = greatest(y.valid_from, now())
        from app.access_profiles a
       where a.id = y.profile_id and a.code = 'senior_pastor' and y.church_user_access_id = new.church_user_access_id
         and (y.valid_until is null or y.valid_until > now());
    end if;
    return null;
  end $f$;
  revoke all on function private.v39_pres_tg() from public, anon, authenticated;
  create trigger pres2_fim_presidente after update of valid_until on app.user_profile_assignments
    for each row when (new.valid_until is not null) execute function private.v39_pres_tg();
end $t$;
  $pres2$;

  for u in select * from quem loop
    perform pg_temp.como(u.conta);
    v_dep := pg_temp.foto(u.church_id);
    if u.papel = 'pres' then
      if v_dep is distinct from v_antes->'pres' then raise exception 'F1 presidente mudou: antes % depois %', v_antes->'pres', v_dep; end if;
      if not coalesce((app.v39_my_menu(u.church_id)->'chaves'->>'presidente')::boolean, false) then raise exception 'F2 menu sem presidente'; end if;
      if not (app.v39_my_menu(u.church_id)->'chaves'->>'relFin')::boolean then raise exception 'F2b presidente sem financeiro no menu'; end if;
      begin perform app.v39_registro_reabrir(u.church_id, 'x', u.church_id, 'motivo de teste longo'); exception when others then v_err := sqlerrm; end;
      if v_err <> 'TIPO_INVALIDO' then raise exception 'F3 presidente nao reabre: %', v_err; end if;
    else
      if exists (select 1 from jsonb_array_elements_text(v_dep->'perms') c where c ~ 'financial') then raise exception 'F4 comum ainda tem financeiro: %', v_dep->'perms'; end if;
      if (select jsonb_agg(c order by c) from jsonb_array_elements_text(v_antes->'comum'->'perms') c where c !~ 'financial') is distinct from v_dep->'perms' then
        raise exception 'F5 comum perdeu ou ganhou algo alem do financeiro: % / %', v_antes->'comum'->'perms', v_dep->'perms'; end if;
      if (v_dep->>'despesa')::boolean or (v_dep->>'fluxo')::boolean or (v_dep->>'lanc')::boolean or (v_dep->>'valores')::boolean or (v_dep->>'assinatura')::boolean then
        raise exception 'F6 comum ainda entra por regra fixa: %', v_dep; end if;
      v_err := '';
      begin perform app.v39_registro_reabrir(u.church_id, 'x', u.church_id, 'motivo de teste longo'); exception when others then v_err := sqlerrm; end;
      if v_err <> 'PERMISSION_DENIED' then raise exception 'F7 comum reabre: %', v_err; end if;
      raise notice 'comum antes: %', v_antes->'comum';
      v_err := format('menu antes %s / depois %s', v_antes->'comum'->'menu', v_dep->'menu');
    end if;
  end loop;

  select cua into v_cua from quem where papel = 'pres';
  update app.user_profile_assignments x set valid_until = greatest(x.valid_from, now() - interval '1 second')
    from app.access_profiles a where a.id = x.profile_id and a.code = 'pastor' and x.church_user_access_id = v_cua and x.valid_until is null;
  if exists (select 1 from app.user_profile_assignments x join app.access_profiles a on a.id = x.profile_id
              where x.church_user_access_id = v_cua and a.code = 'senior_pastor' and (x.valid_until is null or x.valid_until > now())) then
    raise exception 'F8 marca nao saiu junto'; end if;
  raise exception 'TESTE PRES_2 CONCLUIDO (nada foi gravado): 8 verificacoes ok; menu comum antes % depois %', v_antes->'comum'->'menu', v_dep->'menu';
end $x$;
