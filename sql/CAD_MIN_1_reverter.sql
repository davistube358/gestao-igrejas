-- =====================================================================
-- CAD_MIN_1 · REVERTER
--   Tira as funções novas e devolve a lista do cadastro como no PERFIS_2 (sem "porMinisterio": o app volta
--   para a escolha de perfis). As tabelas ministry_default_profiles e access_request_ministries, os
--   ministérios criados (Música, Instituto, Secretaria) e as equipes formadas ficam (nada é apagado).
-- =====================================================================
begin;
-- CADMIN1-REVERTER-BEGIN
drop function if exists app.v39_ministry_default_profiles_set(uuid, uuid, text[], text[]);
drop function if exists app.v39_ministry_default_profiles_get(uuid, uuid);
drop function if exists app.v39_access_approve_v3(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb);
drop function if exists app.v39_access_request_ministries(uuid);
drop function if exists app.edge_create_access_request_with_consent_v4(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb);
drop function if exists private.v39_signup_ministries_apply(uuid, uuid, jsonb);
drop function if exists private.v39_ministry_profiles_for(uuid, uuid, boolean);
create or replace function app.edge_signup_profiles(p_church_id uuid) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'app'
as $f$
  select jsonb_build_object(
    'principais', coalesce((select jsonb_agg(jsonb_build_object('codigo', coalesce(s.legacy_code, ap.code), 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.kind = 'system' and ap.is_active and ap.code <> 'master' and ap.code <> 'volunteer_level' and ap.scope_mode in ('church', 'gc')), '[]'::jsonb),
    'ministerios', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id join app.ministries m on m.id = ap.ministry_id and m.status = 'active'
      where s.church_id = p_church_id and s.show_in_signup and ap.kind not in ('system', 'church') and ap.is_active and ap.church_id = p_church_id), '[]'::jsonb),
    'niveis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'pedeGc', s.asks_gc) order by ap.level_order, s.sort_order)
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'jornada' and ap.is_active), '[]'::jsonb),
    'perfis', coalesce((select jsonb_agg(jsonb_build_object('codigo', ap.code, 'nome', coalesce(s.label, ap.name), 'explicacao', s.help_text, 'escopo', ap.scope_mode, 'pedeGc', s.asks_gc) order by s.sort_order, coalesce(s.label, ap.name))
      from app.access_profile_signup s join app.access_profiles ap on ap.id = s.profile_id
      where s.church_id = p_church_id and s.show_in_signup and ap.role_group = 'funcao' and ap.is_active and ap.kind in ('system', 'church') and ap.code <> 'gc_area' and (ap.church_id is null or ap.church_id = p_church_id)), '[]'::jsonb),
    'listaMinisterios', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.name) order by m.name)
      from app.ministries m where m.church_id = p_church_id and m.status = 'active'), '[]'::jsonb))
$f$;
-- CADMIN1-REVERTER-END
commit;
