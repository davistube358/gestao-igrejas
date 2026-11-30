-- =====================================================================
-- PERFIS_2D · REVERTER
-- Volta as 5 funções ao texto de antes (só o nome do perfil) e tira só as permissões que o PERFIS_2D deu (registradas em
-- app.access_profile_grant_log). O registro fica.
-- =====================================================================
begin;

-- PERFIS2D-REV-BEGIN
do $f$
declare v_def text; t record;
begin
  for t in select * from (values
    ('app.list_worship_services(uuid,date,date,text)',
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(p_church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',p_church_id); /* PERFIS_2D */$a$),
    ('app.get_worship_service(uuid)',
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']);$a$,
     $a$v_ok:=private.has_active_profile_in_church(v_w.church_id,array['master','pastor','secretary','volunteer']) or app.has_permission('worship.view',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.save_worship_attendance(uuid,jsonb,text)',
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']);$a$,
     $a$v_vol:=private.has_active_profile_in_church(v_w.church_id,array['volunteer']) or app.has_permission('worship.attendance.manage',v_w.church_id); /* PERFIS_2D */$a$),
    ('app.record_person_consent(uuid,uuid,uuid,text,text,text,uuid,text,text,text,timestamp with time zone,text)',
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']);$a$,
     $a$v_operator:=private.has_active_profile_in_church(p_church_id,array['volunteer']) or app.has_permission('people.create',p_church_id); /* PERFIS_2D */$a$),
    ('app.set_growth_group_membership(uuid,uuid,text,text,text)',
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']);$a$,
     $a$v_leader:=private.has_active_gc_membership(p_growth_group_id,array['leader']) or private.v39_gc_supervisor_can(p_growth_group_id); /* PERFIS_2D: supervisor nos GCs do setor */$a$)
  ) x(fn, velho, novo) loop
    v_def := pg_get_functiondef(t.fn::regprocedure);
    if position(t.novo in v_def) > 0 then execute replace(v_def, t.novo, t.velho); end if;
  end loop;
end $f$;
delete from app.profile_permissions pp using app.access_profile_grant_log g
 where g.migration = 'PERFIS_2D' and pp.profile_id = g.profile_id and pp.permission_id = g.permission_id;
-- PERFIS2D-REV-END

commit;
