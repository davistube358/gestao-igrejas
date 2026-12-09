-- =====================================================================
-- CULTO_FIN_1 · REVERTER
-- Volta ao estado de antes do CULTO_FIN_1: tira as chaves cultoValores/cultoValoresVer de Módulos e níveis, apaga a permissão
-- worship.financial.view (e o que a referencia), devolve o nome de worship.financial.report e os corpos originais de
-- v39_list_event_summaries, v39_save_event_summary e v39_min_events (sem conferência de permissão, como antes).
-- =====================================================================
do $cfin1R$
declare
  v_view uuid; v_rep uuid; d text; k int;
  a1 text := $q$declare v_role text := private.v39_min_need(p_church_id, p_ministry_id, 'ministries.view');$q$;
  b1 text := $q$declare v_role text := private.v39_min_need(p_church_id, p_ministry_id, 'ministries.view');
        v_fin boolean := private.v39_pode(p_church_id, 'worship.financial.view') or private.v39_pode(p_church_id, 'worship.financial.report');   /* CULTO_FIN_1 */$q$;
  a2 text := $q$(select jsonb_build_object('dizimo', s.tithe_amount, 'oferta', s.offering_amount, 'outras', s.other_amount,$q$;
  b2 text := $q$(select jsonb_build_object('dizimo', case when v_fin then s.tithe_amount end, 'oferta', case when v_fin then s.offering_amount end, 'outras', case when v_fin then s.other_amount end,$q$;
begin
  select id into v_view from app.permissions where code = 'worship.financial.view';
  select id into v_rep from app.permissions where code = 'worship.financial.report';
  if v_view is null then raise exception 'CULTO_FIN_1 nao esta aplicado'; end if;

  delete from app.level_permission_defaults where permission_id in (v_view, v_rep);
  delete from app.access_module_functions where permission_id in (v_view, v_rep);
  delete from app.user_permission_overrides where permission_id = v_view;
  delete from app.profile_permissions where permission_id = v_view;
  delete from app.permissions where id = v_view;
  update app.permissions set name = 'Registrar financeiro operacional do culto', description = 'Registrar valores sem acesso automatico ao Livro Geral', updated_at = now()
   where id = v_rep;

  execute $fl$
CREATE OR REPLACE FUNCTION app.v39_list_event_summaries(p_church_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
begin
  if not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'source', source, 'id', record_id,
      'dizimo', coalesce(tithe_amount::text,''), 'oferta', coalesce(offering_amount::text,''),
      'outras', coalesce(other_amount::text,''), 'presentes', coalesce(attendance_total::text,''),
      'tema', coalesce(theme,''), 'recados', coalesce(announcements,''),
      'pregador', coalesce(extra->>'pregador',''), 'tituloPalavra', coalesce(extra->>'tituloPalavra',''),
      'antes', extra->>'antes', 'depois', extra->>'depois'))
    from app.church_event_summaries where church_id = p_church_id), '[]'::jsonb);
end; $function$
$fl$;

  execute $fs$
CREATE OR REPLACE FUNCTION app.v39_save_event_summary(p_church_id uuid, p_source text, p_record_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'app', 'private'
AS $function$
declare v_src text := coalesce(nullif(p_source,''),'church_events'); v_ok boolean; v_row app.church_event_summaries%rowtype;

begin
  if not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  if v_src = 'worship_services' then
    select exists(select 1 from app.worship_services where id = p_record_id and church_id = p_church_id) into v_ok;
  else
    v_src := 'church_events';
    select exists(select 1 from app.church_events where id = p_record_id and church_id = p_church_id) into v_ok;
  end if;
  if not v_ok then perform app.raise_domain_error('EVENT_NOT_FOUND','Culto ou evento nao encontrado'); end if;

  insert into app.church_event_summaries as s (source, record_id, church_id, tithe_amount, offering_amount, other_amount,
         attendance_total, theme, announcements, extra, updated_at, updated_by_user_account_id)
  values (v_src, p_record_id, p_church_id,
          nullif(replace(p_payload->>'dizimo',',','.'),'')::numeric,
          nullif(replace(p_payload->>'oferta',',','.'),'')::numeric,
          nullif(replace(p_payload->>'outras',',','.'),'')::numeric,
          nullif(p_payload->>'presentes','')::integer,
          nullif(p_payload->>'tema',''), nullif(p_payload->>'recados',''),
          jsonb_strip_nulls(jsonb_build_object('pregador', nullif(p_payload->>'pregador',''),
             'tituloPalavra', nullif(p_payload->>'tituloPalavra',''),
             'antes', nullif(p_payload->>'antes',''), 'depois', nullif(p_payload->>'depois',''))),
          now(), app.current_user_account_id())
  on conflict (source, record_id) do update set
          tithe_amount = excluded.tithe_amount, offering_amount = excluded.offering_amount,
          other_amount = excluded.other_amount, attendance_total = excluded.attendance_total,
          theme = excluded.theme, announcements = excluded.announcements, extra = excluded.extra,
          updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id
  returning * into v_row;
  return to_jsonb(v_row);
exception when invalid_text_representation then
  perform app.raise_domain_error('EVENT_VALUES_INVALID','Valores invalidos'); return null;
end; $function$
$fs$;

  d := pg_get_functiondef('app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  k := (length(d) - length(replace(d, b1, ''))) / length(b1);
  if k <> 1 then raise exception 'CULTO_FIN_1 reverter: trecho 1 encontrado % vez(es)', k; end if;
  k := (length(d) - length(replace(d, b2, ''))) / length(b2);
  if k <> 1 then raise exception 'CULTO_FIN_1 reverter: trecho 2 encontrado % vez(es)', k; end if;
  execute replace(replace(d, b1, a1), b2, a2);

  raise notice 'CULTO_FIN_1 revertido';
end $cfin1R$;
