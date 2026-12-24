-- PRES_2: Pastor comum sem financeiro; o que sai dele fica com o Pastor Presidente (depois do PRES_1)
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
