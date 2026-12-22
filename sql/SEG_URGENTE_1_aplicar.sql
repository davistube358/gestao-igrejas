-- SEG_URGENTE_1 (22/12/2026): fila de e-mail livre fechada ao usuario; base de pessoas fechada ao Voluntario.
begin;

create or replace function private.v39_pessoas_ver_base(p_church_id uuid) returns boolean
 language sql stable security definer set search_path = pg_catalog, app as $f$
  -- SEG_URGENTE_1: a base inteira de pessoas exige um perfil com people.view que nao seja so o de Voluntario
  select exists (
    select 1 from app.church_user_access cua
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.access_profiles ap on ap.id = upa.profile_id
      join app.profile_permissions pp on pp.profile_id = ap.id
      join app.permissions pe on pe.id = pp.permission_id
     where cua.user_account_id = app.current_user_account_id() and cua.church_id = p_church_id and cua.status = 'active'
       and ap.is_active and ap.code <> 'volunteer' and pe.code = 'people.view'
       and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
$f$;
revoke all on function private.v39_pessoas_ver_base(uuid) from public;

do $p$
declare r record; v text;
begin
  for r in select p.oid, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'app' and p.proname in ('list_people', 'search_people') loop
    v := pg_get_functiondef(r.oid);
    if (length(v) - length(replace(v, 'app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)', ''))) <> length('app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)') then
      raise exception 'SEG_URGENTE_1: trecho nao encontrado (ou repetido) em %', r.proname;
    end if;
    execute replace(v, 'app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)', '(app.has_permission(''people.view'', p_church_id, ''church'', p_church_id) and private.v39_pessoas_ver_base(p_church_id))');
  end loop;
end
$p$;

revoke execute on function app.v39_queue_outbound_messages(uuid, text, text, text, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function app.v39_mark_outbound_batch(uuid, uuid, text, text, text) from public, anon, authenticated;

commit;
