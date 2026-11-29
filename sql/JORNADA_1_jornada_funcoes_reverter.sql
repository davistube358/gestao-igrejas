-- =====================================================================
-- JORNADA_1 · REVERTER (nada é apagado)
-- Encerra as funções gc_area (valid_until), inativa o perfil gc_area, tira as RPCs novas e volta
-- v39_list_access_profiles ao texto do PERFIS_1, e o supervisor volta a não gravar nos GCs que supervisiona e a liberar Lar de Vida e mudar a situação de qualquer GC da igreja. As colunas role_group/primary_allowed ficam (sem efeito).
-- Funções somadas à mão (is_primary = false) que não sejam gc_area continuam valendo no banco
-- (has_permission já as somava antes do JORNADA_1).
-- =====================================================================
begin;

-- JORNADA1-REV-BEGIN
update app.user_profile_assignments set valid_until = greatest(valid_from, now())
 where profile_id = (select id from app.access_profiles where code = 'gc_area') and (valid_until is null or valid_until > now());
update app.access_profiles set is_active = false, updated_at = now() where code = 'gc_area';

drop function if exists app.v39_user_function_set(uuid, uuid, text, boolean, text);
drop function if exists app.v39_user_functions(uuid, uuid);
drop function if exists app.v39_my_functions(uuid);
drop function if exists private.v39_functions_of(uuid, uuid);
drop function if exists private.v39_gc_area_auto(uuid, uuid);

create or replace function app.v39_list_access_profiles()
returns jsonb language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.j->>'id', 'code', x.j->>'code',
           'name', coalesce(x.j->>'name', x.j->>'display_name', x.j->>'code'))
         order by coalesce(x.j->>'name', x.j->>'code')), '[]'::jsonb)
  from (select to_jsonb(ap) j from app.access_profiles ap) x
  where app.current_user_account_id() is not null
    and coalesce(x.j->>'is_active', 'true') <> 'false'
    and coalesce(x.j->>'kind', 'system') = 'system';
$f$;
-- checagem por nome: volta ao texto de antes do JORNADA_1 (sem olhar validade)
create or replace function private.has_active_profile_in_church(p_church_id uuid, p_profile_codes text[])
returns boolean language sql stable security definer set search_path = pg_catalog, app, auth as $f$
 select exists(
  select 1
  from app.user_profile_assignments upa
  join app.church_user_access cua on cua.id=upa.church_user_access_id
  join app.user_accounts ua on ua.id=cua.user_account_id
  join app.access_profiles ap on ap.id=upa.profile_id
  where ua.auth_user_id=auth.uid()
    and cua.church_id=p_church_id
    and cua.status='active'
    and lower(ap.code)=any(p_profile_codes)
 )
$f$;
-- supervisor nos GCs (item 7): volta o texto de antes em cada função
do $s$
declare r record; v_def text; v_novo text;
begin
  for r in select * from (values
    ('app.save_gc_meeting(uuid,uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.update_growth_group(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(p_growth_group_id,array['leader'])$a$, 'p_growth_group_id'),
    ('app.save_gc_attendance(uuid,jsonb,text)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id,array['leader'])$a$, 'v_m.growth_group_id'),
    ('app.v39_save_gc_meeting_summary(uuid,jsonb)'::regprocedure, $a$private.has_active_gc_membership(v_m.growth_group_id, array['leader','co_leader'])$a$, 'v_m.growth_group_id')
  ) t(fn, velho, gc) loop
    v_def := pg_get_functiondef(r.fn);
    v_novo := '(' || r.velho || ' or private.v39_gc_supervisor_can(' || r.gc || '))';
    if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, r.velho); end if;
  end loop;
end $s$;
-- Lar de Vida (item 8): volta o texto de antes
do $lv$
declare v_def text;
  v_velho text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor','supervisor']);$a$;
  v_novo text := $a$v_admin := private.has_active_profile_in_church(p_church_id, array['master','pastor']) or private.v39_lv_supervisor_can(p_church_id, v_pid); /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, v_velho); end if;
end $lv$;
-- situação do GC (item 9): volta o texto de antes
do $st$
declare v_def text;
  v_velho text := $a$if not private.has_active_profile_in_church(v_church, array['master','pastor','supervisor']) then$a$;
  v_novo text := $a$if not (private.has_active_profile_in_church(v_church, array['master','pastor']) or private.v39_gc_supervisor_can(p_growth_group_id)) then /* JORNADA_1: supervisor so no setor */$a$;
begin
  v_def := pg_get_functiondef('app.v39_set_growth_group_status(uuid,text)'::regprocedure);
  if position(v_novo in v_def) > 0 then execute replace(v_def, v_novo, v_velho); end if;
end $st$;
drop function if exists private.v39_lv_supervisor_can(uuid, uuid);
drop function if exists private.v39_gc_supervisor_can(uuid);
-- JORNADA1-REV-END

commit;
