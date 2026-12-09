-- =====================================================================
-- CULTO_FIN_1 · TESTE COM ROLLBACK
-- GERADO por sql/gerar_culto_fin1.py a partir do CULTO_FIN_1_aplicar.sql, do CULTO_FIN_1_reverter.sql e do CULTO_FIN_1_casos.sql.tpl.
-- Usa a Igreja Demonstração 2Gather. NÃO GRAVA NADA: o raise final desfaz tudo (inclusive Secretaria/Tesouraria dadas a duas discípulas).
-- Casos: T0 permissões e menu · T1 secretaria lança · T2 tesouraria só valores · T3 pastor só presença · T4 líder/supervisor recusados
--        T5 leitura sem valores para quem não vê · T6 campo ausente fica · T7 auditoria · T8 agenda do ministério · T9 reverter
-- RODADO em 08/12/2026 22:12 pelo conector (projeto de produção): TESTE CULTO_FIN_1 CONCLUIDO (nada foi gravado): T0 T1 T2 T3 T4 T5 T6 T7 T8 T9
-- =====================================================================
do $t$
declare
  v_ch      uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master  uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_pastor  uuid := '2ec3e943-d1b3-4c36-8da9-fdfd8a3507e9';
  v_sec     uuid := 'c4b0a4e5-4450-4f15-a1e7-6175a83491e8';
  v_tes     uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';
  v_lider   uuid := 'edc3ab82-90c4-448e-a980-ea379c35a976';
  v_super   uuid := '93d0a138-871e-46d2-ba10-aca286851114';
  v_daniela uuid := '25d6a1a8-5859-46eb-9ed9-ed772dd28b3e';
  v_min_kids uuid := '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  v_ev      uuid;
  v_kev uuid; r jsonb; v_res text := ''; v_md5 text; v_md5b text; v_ndef int; v_ndefb int;
begin
  select string_agg(md5(replace(prosrc, chr(13), '')), ',' order by oid) into v_md5 from pg_proc
   where oid in ('app.v39_list_event_summaries(uuid)'::regprocedure, 'app.v39_save_event_summary(uuid,text,uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  select count(*) into v_ndef from app.level_permission_defaults;

  execute $h$ create or replace function pg_temp.q(p_auth uuid, p_sql text, p_papel boolean default true) returns jsonb language plpgsql as $x$
  declare r jsonb; v_det text; begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true);
    if p_papel then set local role authenticated; end if;
    execute p_sql into r;
    reset role; return coalesce(r, 'null'::jsonb);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; reset role;
    return jsonb_build_object('erro', sqlerrm || coalesce(' ' || nullif(v_det, ''), ''));
  end $x$ $h$;
  execute $h$ create or replace function pg_temp.ok(p_cond boolean, p_msg text) returns void language plpgsql as $x$ begin
    if not coalesce(p_cond, false) then raise exception 'FALHOU: %', p_msg; end if; end $x$ $h$;

  -- APLICAR (corpo idêntico ao arquivo)
  execute $APLICAR$do $cfin1$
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
end $cfin1$;$APLICAR$;

  -- usuários de teste (dentro da transação): uma discípula vira Secretaria e outra vira Tesouraria
  insert into app.user_profile_assignments (church_user_access_id, profile_id, assignment_reason) values
    ('6a44fa80-d590-4af6-8a45-1ae277600e6e', 'f32eb7ae-46cb-4e93-af83-3bf1d443a47c', 'teste CULTO_FIN_1'),
    ('defed08f-2b8e-477d-af25-a3658a012bee', '4b574d9d-82b9-4807-a0d3-45d25b533467', 'teste CULTO_FIN_1');

  -- evento futuro da igreja (o encerrado há mais de 24 h é travado pela TRAVA24)
  -- (a demo não tem evento futuro: cria um culto e um evento do Kids dentro da transação)
  insert into app.church_events (church_id, name, event_type, starts_at, status) values (v_ch, 'Culto teste CULTO_FIN_1', 'Culto', now() + interval '2 days', 'planned')
  returning id into v_ev;

  -- T0 permissões padrão (regra única de Módulos e níveis) e chaves do menu
  perform pg_temp.ok((pg_temp.q(v_master, $s$select to_jsonb(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'))$s$, false))::text = 'true', 'T0 master ve');
  perform pg_temp.ok((pg_temp.q(v_pastor, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, false]', 'T0 pastor ve e nao lanca');
  perform pg_temp.ok((pg_temp.q(v_sec, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, true]', 'T0 secretaria ve e lanca');
  perform pg_temp.ok((pg_temp.q(v_tes, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[true, true]', 'T0 tesouraria ve e lanca');
  perform pg_temp.ok((pg_temp.q(v_lider, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[false, false]', 'T0 lider de GC sem nada');
  perform pg_temp.ok((pg_temp.q(v_super, $s$select jsonb_build_array(private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.view'), private.v39_pode('dec0de00-0000-4000-8000-000000000001', 'worship.financial.report'))$s$, false))::text = '[false, false]', 'T0 supervisor sem nada');
  r := pg_temp.q(v_tes, $s$select app.v39_my_menu('dec0de00-0000-4000-8000-000000000001')->'chaves'$s$);
  perform pg_temp.ok(r->>'cultoValores' = 'true' and r->>'cultoValoresVer' = 'true', 'T0 menu da tesouraria: ' || r::text);
  r := pg_temp.q(v_pastor, $s$select app.v39_my_menu('dec0de00-0000-4000-8000-000000000001')->'chaves'$s$);
  perform pg_temp.ok(r->>'cultoValores' = 'false' and r->>'cultoValoresVer' = 'true', 'T0 menu do pastor: ' || r::text);
  v_res := v_res || 'T0 ';

  -- T1 secretaria lança valores e dados do culto
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"100,50","oferta":"20","outras":"5","presentes":"80","tema":"Fe","pregador":"Ana"}')$s$, v_ev));
  perform pg_temp.ok(r->>'tithe_amount' = '100.50' and r->>'attendance_total' = '80' and r->>'theme' = 'Fe', 'T1 secretaria gravou: ' || r::text);
  v_res := v_res || 'T1 ';

  -- T2 tesouraria muda valores; presença e tema não mudam
  r := pg_temp.q(v_tes, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"200","oferta":"20","outras":"5","presentes":"999","tema":"X"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '80' and r->>'theme' = 'Fe', 'T2 tesouraria so valores: ' || r::text);
  v_res := v_res || 'T2 ';

  -- T3 pastor muda presença; valores não mudam
  r := pg_temp.q(v_pastor, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"1","presentes":"50"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '50', 'T3 pastor so presenca: ' || r::text);
  v_res := v_res || 'T3 ';

  -- T4 líder de GC e supervisor não gravam
  r := pg_temp.q(v_lider, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"dizimo":"9"}')$s$, v_ev));
  perform pg_temp.ok(r->>'erro' like 'PERMISSION_DENIED%', 'T4 lider recusado: ' || r::text);
  r := pg_temp.q(v_super, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"presentes":"9"}')$s$, v_ev));
  perform pg_temp.ok(r->>'erro' like 'PERMISSION_DENIED%', 'T4 supervisor recusado: ' || r::text);
  v_res := v_res || 'T4 ';

  -- T5 leitura: líder vê presença sem valores; pastor vê valores
  r := pg_temp.q(v_lider, $s$select app.v39_list_event_summaries('dec0de00-0000-4000-8000-000000000001')$s$);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev::text and x->>'dizimo' = '' and x->>'oferta' = '' and x->>'outras' = '' and x->>'presentes' = '50' and x->>'tema' = 'Fe'), 'T5 lider sem valores');
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(r) x where x->>'dizimo' <> '' or x->>'oferta' <> '' or x->>'outras' <> ''), 'T5 lider nao ve valor de nenhum culto');
  r := pg_temp.q(v_pastor, $s$select app.v39_list_event_summaries('dec0de00-0000-4000-8000-000000000001')$s$);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_ev::text and x->>'dizimo' = '200.00' and x->>'oferta' = '20.00'), 'T5 pastor ve valores');
  v_res := v_res || 'T5 ';

  -- T6 campo que não veio fica como estava (antes virava vazio)
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"recados":"Avisos"}')$s$, v_ev));
  perform pg_temp.ok((r->>'tithe_amount')::numeric = 200 and r->>'attendance_total' = '50' and r->>'theme' = 'Fe' and r->>'announcements' = 'Avisos' and r->'extra'->>'pregador' = 'Ana', 'T6 manteve o resto: ' || r::text);
  r := pg_temp.q(v_sec, format($s$select app.v39_save_event_summary('dec0de00-0000-4000-8000-000000000001', 'church_events', %L, '{"outras":""}')$s$, v_ev));
  perform pg_temp.ok(r->>'other_amount' is null and (r->>'tithe_amount')::numeric = 200, 'T6 vazio limpa so o campo: ' || r::text);
  v_res := v_res || 'T6 ';

  -- T7 mudança de valor foi para a auditoria (3 mudanças: T1, T2, T6)
  perform pg_temp.ok((select count(*) from audit.events where entity_id = v_ev::text and action = 'event_values_updated') = 3, 'T7 auditoria dos valores');
  v_res := v_res || 'T7 ';

  -- T8 agenda do ministério: líder do Kids vê presença do evento, não os valores
  insert into app.church_events (church_id, ministry_id, name, event_type, starts_at, status) values (v_ch, v_min_kids, 'Kids teste CULTO_FIN_1', 'Kids', now() + interval '3 days', 'planned')
  returning id into v_kev;
  if v_kev is not null then
    insert into app.church_event_summaries (source, record_id, church_id, tithe_amount, offering_amount, attendance_total)
    values ('church_events', v_kev, v_ch, 77, 33, 12)
    on conflict (source, record_id) do update set tithe_amount = 77, offering_amount = 33, attendance_total = 12;
    r := pg_temp.q(v_daniela, format($s$select app.v39_min_events('dec0de00-0000-4000-8000-000000000001', %L, now()::date - 400, now()::date + 400)$s$, v_min_kids));
    perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r) x where x->>'id' = v_kev::text and x->'resumo'->>'presentes' = '12' and x->'resumo'->>'dizimo' is null and x->'resumo'->>'oferta' is null), 'T8 lider do Kids sem valores: ' || left(r::text, 300));
    v_res := v_res || 'T8 ';
  else
    v_res := v_res || 'T8(sem evento do Kids) ';
  end if;

  -- T9 REVERTER: os corpos voltam ao original e a permissão nova sai
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  execute $REVERTER$do $cfin1R$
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
end $cfin1R$;$REVERTER$;
  select string_agg(md5(replace(prosrc, chr(13), '')), ',' order by oid) into v_md5b from pg_proc
   where oid in ('app.v39_list_event_summaries(uuid)'::regprocedure, 'app.v39_save_event_summary(uuid,text,uuid,jsonb)'::regprocedure, 'app.v39_min_events(uuid,uuid,date,date)'::regprocedure);
  select count(*) into v_ndefb from app.level_permission_defaults;
  perform pg_temp.ok(v_md5b = v_md5, 'T9 corpos voltaram ao original');
  perform pg_temp.ok(v_ndefb = v_ndef, 'T9 padroes de nivel voltaram');
  perform pg_temp.ok(not exists (select 1 from app.permissions where code = 'worship.financial.view') and not exists (select 1 from app.access_module_functions where menu_key in ('cultoValores', 'cultoValoresVer')), 'T9 permissao e chaves sairam');
  perform pg_temp.ok((select name from app.permissions where code = 'worship.financial.report') = 'Registrar financeiro operacional do culto', 'T9 nome devolvido');
  v_res := v_res || 'T9';

  raise exception 'TESTE CULTO_FIN_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
