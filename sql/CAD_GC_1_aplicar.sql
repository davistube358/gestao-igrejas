-- =====================================================================
-- CAD_GC_1 · APLICAR
--   Pedido do Diogo (05/12/2026): no Solicitar acesso, "De qual GC você participa?" liberado para TODOS os níveis.
--   Antes: o nível Voluntário (volunteer_level) estava com asks_gc = false e o banco descartava o GC escolhido
--   (app.edge_create_access_request). Funções que não participam de GC (Secretaria, Tesouraria, Profissional de saúde,
--   Vol. Lar de Vida, Vol. Instituto...) continuam sem GC (ACESSO-2).
-- =====================================================================
begin;
do $g$
begin
  if to_regprocedure('app.edge_create_access_request(uuid,text,text,uuid,text,text,text,text,uuid,text)') is null then
    raise exception 'CAD_GC_1 ABORTADO: app.edge_create_access_request nao encontrada. Nada foi alterado.';
  end if;
end $g$;

create or replace function app.edge_create_access_request(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid, p_full_name text, p_whatsapp text DEFAULT NULL::text, p_preferred_name text DEFAULT NULL::text, p_requested_profile_code text DEFAULT NULL::text, p_requested_gc_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'app', 'auth', 'private'
as $function$
declare
  v_code    text;
  v_in      text := lower(btrim(coalesce(p_requested_profile_code, '')));
  v_profile uuid;
  v_pending integer;
  v_result  jsonb;
  v_person  uuid;
  v_gc      uuid := p_requested_gc_id;
  s         app.access_profile_signup;
begin
  if p_full_name is null or length(btrim(p_full_name)) < 2 then
    perform app.raise_domain_error('PERSON_NAME_REQUIRED', 'Nome obrigatorio', jsonb_build_object('field', 'full_name'));
  end if;

  if not coalesce(app.edge_username_available(p_username), false) then
    perform app.raise_domain_error('USERNAME_UNAVAILABLE', 'Usuario indisponivel', jsonb_build_object('field', 'username'));
  end if;

  -- v38: mais de 200 cadastros pendentes bloqueia novos pedidos
  select count(*) into v_pending from app.access_requests
   where church_id = p_church_id and status in ('pending', 'under_review', 'correction_requested');
  if v_pending > 200 then
    perform app.raise_domain_error('TOO_MANY_PENDING_REQUESTS', 'Muitos cadastros pendentes');
  end if;

  -- v38: perfil pedido vem da lista de papeis; "master" e valor desconhecido viram discipulo
  v_code := case v_in
              when 'lider' then 'leader'
              when 'discipulo' then 'disciple'
              when 'supervisor' then 'supervisor'
              when 'pastor' then 'pastor'
              when 'secretaria' then 'secretary'
              when 'tesouraria' then 'treasury'
              when 'voluntario' then 'volunteer'
              when 'voluntariolv' then 'life_home_volunteer'
              when 'voluntarioinst' then 'institute_volunteer'
              when 'profissional' then 'health_professional'
              else null end;
  -- PERFIS_1: perfil do sistema marcado pelo master para o cadastro, pelo código
  if v_code is null and v_in <> '' then
    select ap.code into v_code from app.access_profiles ap
      join app.access_profile_signup x on x.profile_id = ap.id and x.church_id = p_church_id and x.show_in_signup
     where ap.code = v_in and ap.kind = 'system' and ap.is_active and ap.code <> 'master';
  end if;
  v_code := coalesce(v_code, 'disciple');
  select x.* into s from app.access_profile_signup x join app.access_profiles ap on ap.id = x.profile_id
   where x.church_id = p_church_id and ap.code = v_code;
  if s.id is not null and not s.show_in_signup and v_code <> 'disciple' then
    v_code := 'disciple';   -- escondida do cadastro pelo master
    select x.* into s from app.access_profile_signup x join app.access_profiles ap on ap.id = x.profile_id
     where x.church_id = p_church_id and ap.code = 'disciple';
  end if;
  -- ACESSO-2: função que não participa de GC não leva o GC.
  -- CAD_GC_1 (Diogo, 05/12/2026): todo NÍVEL da jornada (Voluntário, Discípulo, Líder, Supervisor, Pastor) pode informar o seu GC.
  if s.id is not null and not s.asks_gc
     and not exists (select 1 from app.access_profiles ap where ap.code = v_code and ap.role_group = 'jornada') then
    v_gc := null;
  end if;
  select ap.id into v_profile from app.access_profiles ap where ap.code = v_code and ap.is_active;

  if v_gc is not null
     and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then
    perform app.raise_domain_error('GC_SCOPE_INVALID', 'GC nao pertence a igreja');
  end if;

  v_result := private.create_public_access_request(
    p_auth_user_id, p_username, p_email, p_church_id, left(btrim(p_full_name), 80),
    nullif(btrim(p_preferred_name), ''), v_profile, v_gc, left(p_notes, 300));

  if nullif(btrim(p_whatsapp), '') is not null then
    select ar.person_id into v_person from app.access_requests ar where ar.id = (v_result ->> 'request_id')::uuid;
    insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary)
    values (v_person, 'whatsapp', left(btrim(p_whatsapp), 20), regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), true);
  end if;

  return v_result;
end;
$function$;

-- dado: os níveis da jornada passam a "pede GC" em todas as igrejas (a tela Níveis não mostra essa opção para nível)
update app.access_profile_signup x set asks_gc = true
  from app.access_profiles ap
 where ap.id = x.profile_id and ap.role_group = 'jornada' and not x.asks_gc;

commit;
