-- =====================================================================
-- CULTO_FIN_1 · APLICAR
-- Dízimos, ofertas e outras entradas do culto/evento só para quem pode (decisão do Diogo, 08/12/2026):
--   * Ver os valores e a Ficha: Tesouraria, Secretaria e Pastor (e o master, como sempre).
--   * Lançar os valores: Tesouraria e Secretaria (e o master).
--   * Presença (contagem), tema, recados, pregador: continuam com quem cuida do culto (Criar/Atualizar culto).
-- Antes: v39_list_event_summaries e v39_save_event_summary não conferiam permissão (qualquer conta ativa da igreja lia e gravava
-- os valores), e v39_min_events mandava os valores para o líder do ministério.
-- O que muda:
--   1) permissão nova worship.financial.view ("Ver dízimos e ofertas do culto e evento") e worship.financial.report renomeada para
--      "Lançar dízimos e ofertas do culto e evento"; as duas entram no módulo Cultos de Módulos e níveis (chaves de menu
--      cultoValoresVer e cultoValores), com padrão: ver = pastor, secretary, treasury; lançar = secretary, treasury.
--   2) v39_list_event_summaries: dizimo/oferta/outras vêm vazios para quem não vê.
--   3) v39_save_event_summary: confere permissão; valores só mudam com "Lançar"; presença/tema/recados/pregador só com Criar ou
--      Atualizar culto; campo que não veio no envio fica como estava; mudança de valor vai para o registro de auditoria.
--   4) v39_min_events: resumo do evento do ministério sem os valores para quem não vê.
-- Rodar só depois do CULTO_FIN_1_teste_rollback.sql passar. Reverter: CULTO_FIN_1_reverter.sql.
-- =====================================================================
do $cfin1$
declare
  v_view uuid; v_rep uuid; d text; k int;
  a1 text := $q$declare v_role text := private.v39_min_need(p_church_id, p_ministry_id, 'ministries.view');$q$;
  b1 text := $q$declare v_role text := private.v39_min_need(p_church_id, p_ministry_id, 'ministries.view');
        v_fin boolean := private.v39_pode(p_church_id, 'worship.financial.view') or private.v39_pode(p_church_id, 'worship.financial.report');   /* CULTO_FIN_1 */$q$;
  a2 text := $q$(select jsonb_build_object('dizimo', s.tithe_amount, 'oferta', s.offering_amount, 'outras', s.other_amount,$q$;
  b2 text := $q$(select jsonb_build_object('dizimo', case when v_fin then s.tithe_amount end, 'oferta', case when v_fin then s.offering_amount end, 'outras', case when v_fin then s.other_amount end,$q$;
begin
  if exists (select 1 from app.permissions where code = 'worship.financial.view') then raise exception 'CULTO_FIN_1 ja foi aplicado'; end if;
  select id into v_rep from app.permissions where code = 'worship.financial.report';
  if v_rep is null then raise exception 'CULTO_FIN_1: permissao worship.financial.report nao encontrada'; end if;
  if exists (select 1 from app.access_module_functions where menu_key in ('cultoValores', 'cultoValoresVer') or permission_id = v_rep) then
    raise exception 'CULTO_FIN_1: chaves de menu ja existem'; end if;

  -- 1) permissões e Módulos e níveis
  update app.permissions set name = 'Lançar dízimos e ofertas do culto e evento',
         description = 'Lançar e corrigir dízimos, ofertas e outras entradas do culto/evento (CULTO_FIN_1). Antes: Registrar financeiro operacional do culto',
         updated_at = now()
   where id = v_rep;
  insert into app.permissions (code, name, description, module_code, action_type, sensitivity)
  values ('worship.financial.view', 'Ver dízimos e ofertas do culto e evento', 'Ver os valores, a Ficha do culto/evento e o resumo financeiro em Relatórios (CULTO_FIN_1)', 'worship', 'view', 'financial')
  returning id into v_view;
  insert into app.access_module_functions (module_code, permission_id, menu_key, sort_order, critical)
  values ('cultos', v_view, 'cultoValoresVer', 50, false), ('cultos', v_rep, 'cultoValores', 60, false);
  insert into app.level_permission_defaults (church_id, level_code, permission_id, allowed, reason)
  select null, l.code, p.id,
         case when p.id = v_view then l.code in ('pastor', 'secretary', 'treasury') else l.code in ('secretary', 'treasury') end,
         'CULTO_FIN_1: valores do culto só com Tesouraria e Secretaria (pastor só vê)'
    from unnest(array['disciple', 'health_professional', 'institute_teacher', 'institute_volunteer', 'leader', 'pastor', 'secretary',
                      'supervisor', 'treasury', 'volunteer_level']) l(code)
   cross join (values (v_view), (v_rep)) p(id)
  on conflict do nothing;

  -- 2) leitura dos valores
  execute $fl$
create or replace function app.v39_list_event_summaries(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare v_fin boolean;   /* CULTO_FIN_1: valores só para quem vê (Tesouraria, Secretaria, Pastor, master) */
begin
  if not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  v_fin := private.v39_pode(p_church_id, 'worship.financial.view') or private.v39_pode(p_church_id, 'worship.financial.report');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'source', source, 'id', record_id,
      'dizimo', case when v_fin then coalesce(tithe_amount::text,'') else '' end,
      'oferta', case when v_fin then coalesce(offering_amount::text,'') else '' end,
      'outras', case when v_fin then coalesce(other_amount::text,'') else '' end,
      'presentes', coalesce(attendance_total::text,''),
      'tema', coalesce(theme,''), 'recados', coalesce(announcements,''),
      'pregador', coalesce(extra->>'pregador',''), 'tituloPalavra', coalesce(extra->>'tituloPalavra',''),
      'antes', extra->>'antes', 'depois', extra->>'depois'))
    from app.church_event_summaries where church_id = p_church_id), '[]'::jsonb);
end; $function$
$fl$;

  -- 3) gravação: cada parte só com a permissão dela; o que não veio fica como estava
  execute $fs$
create or replace function app.v39_save_event_summary(p_church_id uuid, p_source text, p_record_id uuid, p_payload jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare v_src text := coalesce(nullif(p_source,''),'church_events'); v_ok boolean; v_row app.church_event_summaries%rowtype;
        v_old app.church_event_summaries%rowtype; p jsonb := coalesce(p_payload, '{}'::jsonb);
        v_fin boolean; v_ver boolean; v_cul boolean; v_ex jsonb; v_out jsonb;
begin
  if not app.v39_has_church_access(p_church_id) then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao'); end if;
  /* CULTO_FIN_1: lançar valores = worship.financial.report; presença, tema, recados, pregador = quem cuida do culto */
  v_fin := private.v39_pode(p_church_id, 'worship.financial.report');
  v_ver := v_fin or private.v39_pode(p_church_id, 'worship.financial.view');
  v_cul := private.v39_pode(p_church_id, 'worship.create') or private.v39_pode(p_church_id, 'worship.update');
  if not v_fin and not v_cul then perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao para registrar dados do culto/evento'); end if;
  if v_src = 'worship_services' then
    select exists(select 1 from app.worship_services where id = p_record_id and church_id = p_church_id) into v_ok;
  else
    v_src := 'church_events';
    select exists(select 1 from app.church_events where id = p_record_id and church_id = p_church_id) into v_ok;
  end if;
  if not v_ok then perform app.raise_domain_error('EVENT_NOT_FOUND','Culto ou evento nao encontrado'); end if;
  select * into v_old from app.church_event_summaries where source = v_src and record_id = p_record_id;
  v_ex := coalesce(v_old.extra, '{}'::jsonb);
  if v_cul then
    v_ex := jsonb_strip_nulls(jsonb_build_object(
      'pregador', case when p ? 'pregador' then nullif(p->>'pregador','') else v_ex->>'pregador' end,
      'tituloPalavra', case when p ? 'tituloPalavra' then nullif(p->>'tituloPalavra','') else v_ex->>'tituloPalavra' end,
      'antes', case when p ? 'antes' then nullif(p->>'antes','') else v_ex->>'antes' end,
      'depois', case when p ? 'depois' then nullif(p->>'depois','') else v_ex->>'depois' end));
  end if;

  insert into app.church_event_summaries as s (source, record_id, church_id, tithe_amount, offering_amount, other_amount,
         attendance_total, theme, announcements, extra, updated_at, updated_by_user_account_id)
  values (v_src, p_record_id, p_church_id,
          case when v_fin and p ? 'dizimo' then nullif(replace(p->>'dizimo',',','.'),'')::numeric else v_old.tithe_amount end,
          case when v_fin and p ? 'oferta' then nullif(replace(p->>'oferta',',','.'),'')::numeric else v_old.offering_amount end,
          case when v_fin and p ? 'outras' then nullif(replace(p->>'outras',',','.'),'')::numeric else v_old.other_amount end,
          case when v_cul and p ? 'presentes' then nullif(p->>'presentes','')::integer else v_old.attendance_total end,
          case when v_cul and p ? 'tema' then nullif(p->>'tema','') else v_old.theme end,
          case when v_cul and p ? 'recados' then nullif(p->>'recados','') else v_old.announcements end,
          v_ex, now(), app.current_user_account_id())
  on conflict (source, record_id) do update set
          tithe_amount = excluded.tithe_amount, offering_amount = excluded.offering_amount,
          other_amount = excluded.other_amount, attendance_total = excluded.attendance_total,
          theme = excluded.theme, announcements = excluded.announcements, extra = excluded.extra,
          updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id
  returning * into v_row;
  if (v_row.tithe_amount, v_row.offering_amount, v_row.other_amount) is distinct from (v_old.tithe_amount, v_old.offering_amount, v_old.other_amount) then
    perform private.v39_audit_log(p_church_id, 'data_change', 'event_values_updated', 'app', 'church_event_summaries', p_record_id::text,
                                  null, 'financial', 'success', null,
                                  jsonb_build_object('source', v_src,
                                    'antes', jsonb_build_object('dizimo', v_old.tithe_amount, 'oferta', v_old.offering_amount, 'outras', v_old.other_amount),
                                    'depois', jsonb_build_object('dizimo', v_row.tithe_amount, 'oferta', v_row.offering_amount, 'outras', v_row.other_amount)));
  end if;
  v_out := to_jsonb(v_row);
  if not v_ver then v_out := v_out - 'tithe_amount' - 'offering_amount' - 'other_amount'; end if;
  return v_out;
exception when invalid_text_representation then
  perform app.raise_domain_error('EVENT_VALUES_INVALID','Valores invalidos'); return null;
end; $function$
$fs$;

  -- 4) resumo do evento do ministério sem os valores para quem não vê
  d := pg_get_functiondef('app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  k := (length(d) - length(replace(d, a1, ''))) / length(a1);
  if k <> 1 then raise exception 'CULTO_FIN_1: ancora 1 de v39_min_events encontrada % vez(es)', k; end if;
  k := (length(d) - length(replace(d, a2, ''))) / length(a2);
  if k <> 1 then raise exception 'CULTO_FIN_1: ancora 2 de v39_min_events encontrada % vez(es)', k; end if;
  execute replace(replace(d, a1, b1), a2, b2);

  raise notice 'CULTO_FIN_1 aplicado';
end $cfin1$;
