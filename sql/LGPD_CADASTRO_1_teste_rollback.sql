-- LGPD_CADASTRO_1_teste_rollback: roda o LGPD_CADASTRO_1_aplicar e o reverter dentro de uma transação e desfaz tudo (raise exception).
-- Resultado esperado:  ERROR: P0001: TESTE LGPD_CADASTRO_1 CONCLUIDO (nada foi gravado): L0 ... L9
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';          -- Viver Church Matao
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735';         -- Teste Voluntário (aceitou a política v3)
  v_pvol uuid := 'd52cb329-bd06-49f6-9bf5-e38ca2950afc';        -- pessoa do Teste Voluntário
  v_demo uuid := '9f1b3073-96a4-4f11-9fae-ed185237f189';        -- pessoa da Igreja Demonstração
  v_sem uuid; v_r text; v_n int; v_n2 int; v_res text := ''; v_st text;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 90); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;

  -- pessoa da igreja sem nenhuma decisão LGPD registrada (e sem trava)
  select cp.person_id into v_sem from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.status <> 'closed' and p.status <> 'restricted' and p.anonymized_at is null
     and not exists (select 1 from app.person_consents pc where pc.person_id = cp.person_id and pc.church_id = v_ch)
   order by cp.created_at limit 1;
  if v_sem is null then raise exception 'FALHOU: nenhuma pessoa sem decisão LGPD para o teste'; end if;

  -- L0: antes — o cadastro não traz a autorização (é o bug)
  if app.v39_person_legacy(v_ch, v_pvol) ? 'consentimento' then raise exception 'FALHOU L0: já havia consentimento no cadastro'; end if;
  v_st := pg_temp.g_como(v_vol, format('select app.v39_privacy_my_status(%L::uuid)->>''consent''', v_ch));
  v_res := v_res || 'L0 antes ok (aceite do login=' || v_st || '); ';

  execute $q$-- LGPD_CADASTRO_1 (05/12/2026): a autorização LGPD aparece e é gravada no cadastro da pessoa.
-- Problema: a pessoa aceitava a política (app.person_consents, finalidade privacy_policy), mas a leitura do cadastro
--   (app.v39_person_legacy_base) não devolvia esse dado. Ao editar o contato, o app mostrava "autorização não registrada"
--   e pedia para confirmar de novo. E o "Sim" marcado na ficha não ia para o banco.
-- O que muda:
--   1. private.v39_person_consent_legacy: lê a última decisão da pessoa nesta igreja (finalidades privacy_policy e
--      church_care) e devolve consentimento ('Sim' | 'Não' | 'Revogado' | ''), consentEm e responsavel.
--   2. app.v39_person_legacy_base: o mesmo JSON de antes + esses 3 campos (nada removido).
--   3. app.v39_person_consent_set: grava a autorização marcada na ficha (finalidade church_care, separada do aceite que
--      o próprio usuário faz no login). Nada é apagado: a autorização anterior vira 'replaced' ou 'revoked', com histórico
--      em app.person_consent_history e registro em audit.events.
-- Quem pode gravar: conta ativa com acesso ativo à igreja e (quem pode editar a pessoa: app.v39_pode_editar_pessoa) ou
--   (completar 'Sim' quando a pessoa ainda não tem nenhuma decisão registrada — mesma regra do v39_save_person,
--   em que preencher campo vazio não conta como alteração).
do $a$
begin
  if to_regprocedure('app.v39_person_consent_set(uuid,uuid,text,text)') is not null then
    raise exception 'LGPD_CADASTRO_1 já foi aplicado (app.v39_person_consent_set existe)';
  end if;
end $a$;

-- 1. finalidade "church_care" da igreja (cria se faltar, como private.v39_privacy_purpose faz com privacy_policy)
create or replace function private.v39_church_care_purpose(p_church_id uuid)
returns uuid language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v uuid;
begin
  select id into v from app.processing_purposes
   where code = 'church_care' and is_active and (church_id = p_church_id or church_id is null)
   order by church_id nulls last limit 1;
  if v is null then
    insert into app.processing_purposes (church_id, code, name, description, requires_consent, is_system, is_active, valid_from)
    values (p_church_id, 'church_care', 'Cuidado pastoral', 'Autorização de uso dos dados pela igreja, registrada no cadastro', true, true, true, current_date)
    returning id into v;
  end if;
  return v;
end $f$;
revoke all on function private.v39_church_care_purpose(uuid) from public, anon, authenticated;

-- 2. leitura da autorização para o cadastro (formato do app: consentimento / consentEm / responsavel)
create or replace function private.v39_person_consent_legacy(p_church_id uuid, p_person_id uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select jsonb_build_object(
    'consentimento', coalesce(case c.status when 'granted' then 'Sim' when 'revoked' then 'Revogado' when 'refused' then 'Não' end, ''),
    'consentEm', coalesce(case c.status when 'revoked' then c.revoked_at else coalesce(c.granted_at, c.created_at) end::text, ''),
    'responsavel', coalesce(case when c.status = 'granted' and c.evidence_reference like 'responsavel:%' then btrim(substr(c.evidence_reference, 13)) end, ''))
  from (select 1) um
  left join lateral (
    select pc.* from app.person_consents pc
      join app.processing_purposes pp on pp.id = pc.purpose_id and pp.code in ('privacy_policy', 'church_care')
     where pc.church_id = p_church_id and pc.person_id = p_person_id and pc.status in ('granted', 'revoked', 'refused')
     order by coalesce(pc.revoked_at, pc.granted_at, pc.created_at) desc, pc.created_at desc
     limit 1) c on true
$f$;
revoke all on function private.v39_person_consent_legacy(uuid, uuid) from public, anon, authenticated;

-- 3. cadastro no formato do app: o mesmo de antes + consentimento, consentEm, responsavel
create or replace function app.v39_person_legacy_base(p_church_id uuid, p_person_id uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select jsonb_build_object(
    'id', p.id, 'codigo', coalesce(p.person_code::text, ''),
    'nome', p.full_name, 'apelido', coalesce(p.preferred_name, ''),
    'nasc', coalesce(p.birth_date::text, ''), 'sexo', app.v39_sexo_legado(p.sex), 'obs', coalesce(p.notes, ''),
    'tipo',   case cp.status when 'visiting' then 'Visitante' when 'institute' then 'Instituto' else 'Membro' end,
    'status', case cp.status when 'visiting' then 'Em visita' when 'institute' then 'Instituto' when 'inactive' then 'Inativo'
                             when 'closed' then 'Inativo' when 'transferred' then 'Inativo' else 'Ativo' end,
    'aceitaVisita',    case cp.accepts_home_visit   when true then 'Sim' when false then 'Não' else '' end,
    'frequentaIgreja', case cp.attends_other_church when true then 'Sim' when false then 'Não' else '' end,
    'igrejaQual', coalesce(cp.attends_church_text, ''), 'canal', coalesce(cp.source, ''), 'canalOutro', coalesce(cp.source_other, ''),
    'gcId', coalesce((select m.growth_group_id::text from app.growth_group_memberships m
                       where m.person_id = p.id and m.role_type = 'participant' and m.ended_at is null
                         and m.status in ('active','pending','inactive')
                       order by m.updated_at desc limit 1), ''),
    'fone', coalesce((select c.contact_value from app.person_contacts c
                       where c.person_id = p.id and c.contact_type in ('whatsapp','phone') and c.valid_until is null
                       order by c.is_primary desc, c.created_at desc limit 1), ''),
    'cep', coalesce(a.postal_code, ''), 'endereco', coalesce(a.street, ''), 'numero', coalesce(a.street_number, ''),
    'complemento', coalesce(a.complement, ''), 'bairro', coalesce(a.district, ''), 'cidade', coalesce(a.city, ''),
    'criadoPor', coalesce(to_jsonb(cp)->>'created_by', to_jsonb(cp)->>'created_by_user_account_id',
                          to_jsonb(p)->>'created_by_user_account_id', to_jsonb(p)->>'created_by', ''),
    'criadoEm', coalesce(cp.created_at, p.created_at),
    'jornada', coalesce(cp.journey_stage, case when cp.status = 'institute' then 'Instituto' else '' end),
    'deleted', cp.status = 'closed', 'updatedAt', greatest(p.updated_at, cp.updated_at), '_supabase', true)
    || jsonb_build_object('anonimizadoEm', p.anonymized_at, 'restritoLgpd', p.status = 'restricted' and p.anonymized_at is null)
    || private.v39_person_consent_legacy(p_church_id, p.id)   -- LGPD_CADASTRO_1
  from app.people p
  join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id
  left join lateral (select * from app.person_addresses x
                      where x.person_id = p.id and x.valid_until is null
                      order by x.is_primary desc, x.created_at desc limit 1) a on true
  where p.id = p_person_id
  order by (cp.ended_at is null) desc, cp.started_at desc nulls last
  limit 1;
$function$;

-- 4. gravar a autorização marcada na ficha da pessoa
create or replace function app.v39_person_consent_set(p_church_id uuid, p_person_id uuid, p_consent text, p_responsavel text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare
  v_me uuid := private.v39_lgpd_me(p_church_id);   -- ACCESS_DENIED sem conta ativa / acesso ativo à igreja
  v_me_person uuid;
  v_val text := case btrim(coalesce(p_consent, '')) when 'Sim' then 'Sim' when 'Não' then 'Não' when 'Nao' then 'Não' when 'Revogado' then 'Não' end;
  v_resp text := nullif(left(btrim(coalesce(p_responsavel, '')), 120), '');
  v_atual jsonb; v_olds uuid[]; v_purpose uuid; v_ver text; v_new uuid; v_old record; v_st text;
begin
  if v_val is null then perform app.raise_domain_error('CONSENT_VALUE_INVALID', 'Informe Sim ou Não'); end if;
  if not exists (select 1 from app.church_people where church_id = p_church_id and person_id = p_person_id) then
    perform app.raise_domain_error('PERSON_NOT_IN_CHURCH', 'Pessoa nao vinculada a igreja');
  end if;
  select case when anonymized_at is not null then 'PERSON_ANONYMIZED' when status = 'restricted' then 'PERSON_RESTRICTED' end
    into v_st from app.people where id = p_person_id;
  if v_st is not null then perform app.raise_domain_error(v_st, 'Cadastro travado pela LGPD'); end if;

  v_atual := private.v39_person_consent_legacy(p_church_id, p_person_id);
  if not (app.v39_pode_editar_pessoa(p_church_id, p_person_id) or (v_val = 'Sim' and coalesce(v_atual->>'consentimento', '') = '')) then
    perform app.raise_domain_error('PERSON_EDIT_DENIED', 'Somente secretaria, pastor ou master alteram este cadastro');
  end if;

  -- nada mudou: não grava de novo
  if v_val = 'Sim' and v_atual->>'consentimento' = 'Sim' and coalesce(nullif(v_atual->>'responsavel', ''), '') = coalesce(v_resp, '') then return v_atual; end if;
  if v_val = 'Não' and v_atual->>'consentimento' in ('Não', 'Revogado') then return v_atual; end if;
  if v_val = 'Não' and coalesce(v_atual->>'consentimento', '') = '' and not app.v39_pode_editar_pessoa(p_church_id, p_person_id) then return v_atual; end if;

  select person_id into v_me_person from app.user_accounts where id = v_me;
  v_purpose := private.v39_church_care_purpose(p_church_id);
  v_ver := coalesce((private.v39_privacy_current(p_church_id)).version, 'cadastro');

  if v_val = 'Sim' then
    -- índice único: só uma autorização 'granted' por finalidade; a anterior expira antes e vira 'replaced' depois (como v39_privacy_grant)
    select array_agg(id) into v_olds from app.person_consents
     where church_id = p_church_id and person_id = p_person_id and purpose_id = v_purpose and status = 'granted';
    update app.person_consents set status = 'expired', valid_until = greatest(now(), granted_at), updated_at = now()
     where id = any (coalesce(v_olds, '{}'));
    insert into app.person_consents (church_id, person_id, purpose_id, status, term_version, granted_by_person_id, granted_by_relationship,
                                     granted_at, collection_channel, evidence_reference, recorded_by_user_account_id)
    values (p_church_id, p_person_id, v_purpose, 'granted', v_ver, case when v_resp is null then p_person_id end,
            case when v_resp is null then 'self' else 'legal_guardian' end, now(), 'cadastro_v39',
            case when v_resp is not null then 'responsavel:' || v_resp end, v_me)
    returning id into v_new;
    insert into app.person_consent_history (consent_id, church_id, person_id, action, previous_status, new_status, performed_by_user_account_id, reason, metadata)
    values (v_new, p_church_id, p_person_id, 'granted', null, 'granted', v_me, 'Autorização marcada no cadastro', jsonb_build_object('version', v_ver, 'channel', 'cadastro_v39'));
    -- a autorização anterior do cadastro (church_care) é substituída; o aceite que o usuário fez no login (privacy_policy) não é tocado
    for v_old in select id from app.person_consents where id = any (coalesce(v_olds, '{}'))
    loop
      update app.person_consents set status = 'replaced', replaced_by_consent_id = v_new, updated_at = now() where id = v_old.id;
      insert into app.person_consent_history (consent_id, church_id, person_id, action, previous_status, new_status, performed_by_user_account_id, metadata)
      values (v_old.id, p_church_id, p_person_id, 'replaced', 'granted', 'replaced', v_me, jsonb_build_object('replaced_by', v_new));
    end loop;
  else
    -- "Não": revoga a autorização do cadastro (church_care) e registra a recusa; o aceite do login não é revogado aqui
    for v_old in select id from app.person_consents
                  where church_id = p_church_id and person_id = p_person_id and purpose_id = v_purpose and status = 'granted'
    loop
      update app.person_consents set status = 'revoked', revoked_at = now(), revocation_reason = 'Marcado como não autorizado no cadastro', updated_at = now() where id = v_old.id;
      insert into app.person_consent_history (consent_id, church_id, person_id, action, previous_status, new_status, performed_by_user_account_id, reason)
      values (v_old.id, p_church_id, p_person_id, 'revoked', 'granted', 'revoked', v_me, 'Marcado como não autorizado no cadastro');
    end loop;
    insert into app.person_consents (church_id, person_id, purpose_id, status, term_version, collection_channel, recorded_by_user_account_id)
    values (p_church_id, p_person_id, v_purpose, 'refused', v_ver, 'cadastro_v39', v_me)
    returning id into v_new;
    insert into app.person_consent_history (consent_id, church_id, person_id, action, previous_status, new_status, performed_by_user_account_id, reason)
    values (v_new, p_church_id, p_person_id, 'refused', null, 'refused', v_me, 'Marcado como não autorizado no cadastro');
  end if;

  insert into audit.events (church_id, actor_user_account_id, actor_person_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_me, v_me_person, case when v_val = 'Sim' then 'person_consent_granted' else 'person_consent_refused' end,
          'app', 'person_consents', v_new::text, 'privacy', case when v_resp is not null then 'minor' else 'personal' end, 'success', 'rpc',
          jsonb_build_object('person_id', p_person_id, 'version', v_ver, 'channel', 'cadastro_v39'));
  return private.v39_person_consent_legacy(p_church_id, p_person_id);
end $f$;
revoke all on function app.v39_person_consent_set(uuid, uuid, text, text) from public, anon;
grant execute on function app.v39_person_consent_set(uuid, uuid, text, text) to authenticated;
$q$;

  -- L1: quem aceitou a política aparece como "Sim"
  v_r := app.v39_person_legacy(v_ch, v_pvol)->>'consentimento';
  if v_r is distinct from 'Sim' then raise exception 'FALHOU L1: esperado Sim, veio %', v_r; end if;
  if coalesce(app.v39_person_legacy(v_ch, v_pvol)->>'consentEm', '') = '' then raise exception 'FALHOU L1: sem consentEm'; end if;
  v_res := v_res || 'L1 aceite aparece ok; ';

  -- L2: pessoa sem decisão volta com chave vazia; o resto do JSON igual
  if (app.v39_person_legacy(v_ch, v_sem)->>'consentimento') is distinct from '' then raise exception 'FALHOU L2'; end if;
  if not (app.v39_person_legacy(v_ch, v_sem) ?& array['id','nome','fone','gcId','updatedAt','restritoLgpd','responsavel','consentEm']) then raise exception 'FALHOU L2: campos'; end if;
  v_res := v_res || 'L2 sem decisão ok; ';

  -- L3: lista do master traz o campo para todos
  v_r := pg_temp.g_como(v_master, format('select count(*) filter (where not (x ? ''consentimento''))::text from jsonb_array_elements(app.v39_list_people(%L::uuid)) x', v_ch));
  if v_r <> '0' then raise exception 'FALHOU L3: % pessoas sem o campo (%)', v_r, v_r; end if;
  v_res := v_res || 'L3 lista ok; ';

  -- L4: voluntário completa "Sim" de quem não tinha; não pode trocar para "Não"
  v_r := pg_temp.g_como(v_vol, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', null)->>''consentimento''', v_ch, v_sem));
  if v_r <> 'Sim' then raise exception 'FALHOU L4 (voluntário completa): %', v_r; end if;
  if not app.v39_pode_editar_pessoa(v_ch, v_sem) then null; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Não'', null)->>''consentimento''', v_ch, v_sem));
  if v_r not like 'X:%PERSON_EDIT_DENIED%' and v_r <> 'Não' then raise exception 'FALHOU L4 (voluntário troca): %', v_r; end if;
  v_res := v_res || 'L4 voluntário ' || case when v_r like 'X:%' then 'recusado ao trocar' else 'trocou (tem people.update)' end || '; ';

  -- L5: master com responsável (menor); repetir não grava de novo
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', ''Maria Responsável'')::text', v_ch, v_sem));
  if v_r not like '%"responsavel": "Maria Responsável"%' or v_r not like '%"consentimento": "Sim"%' then raise exception 'FALHOU L5: %', v_r; end if;
  select count(*) into v_n from app.person_consents where church_id = v_ch and person_id = v_sem;
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', ''Maria Responsável'')->>''consentimento''', v_ch, v_sem));
  select count(*) into v_n2 from app.person_consents where church_id = v_ch and person_id = v_sem;
  if v_n2 <> v_n then raise exception 'FALHOU L5: repetiu gravação (% -> %)', v_n, v_n2; end if;
  if (select count(*) from app.person_consents where church_id = v_ch and person_id = v_sem and status = 'granted') <> 1 then raise exception 'FALHOU L5: mais de um granted'; end if;
  v_res := v_res || 'L5 responsável e sem duplicar ok; ';

  -- L6: master marca "Não": autorização revogada, recusa registrada, histórico e auditoria
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Não'', null)->>''consentimento''', v_ch, v_sem));
  if v_r <> 'Não' then raise exception 'FALHOU L6: %', v_r; end if;
  if exists (select 1 from app.person_consents where church_id = v_ch and person_id = v_sem and status = 'granted') then raise exception 'FALHOU L6: ainda granted'; end if;
  if (select count(*) from app.person_consent_history where church_id = v_ch and person_id = v_sem) < 4 then raise exception 'FALHOU L6: histórico'; end if;
  if (select count(*) from audit.events where church_id = v_ch and entity_name = 'person_consents' and metadata->>'person_id' = v_sem::text) < 3 then raise exception 'FALHOU L6: auditoria'; end if;
  v_res := v_res || 'L6 recusa com histórico ok; ';

  -- L7: marcar na ficha de quem aceitou no login não mexe no aceite do login
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', null)->>''consentimento''', v_ch, v_pvol));
  if v_r <> 'Sim' then raise exception 'FALHOU L7: %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_privacy_my_status(%L::uuid)->>''consent''', v_ch));
  if v_r is distinct from v_st then raise exception 'FALHOU L7: aceite do login mudou (% -> %)', v_st, v_r; end if;
  v_res := v_res || 'L7 aceite do login intacto; ';

  -- L8: negativos — pessoa de outra igreja, valor inválido, sem login
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', null)::text', v_ch, v_demo));
  if v_r not like 'X:%PERSON_NOT_IN_CHURCH%' then raise exception 'FALHOU L8 (outra igreja): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Talvez'', null)::text', v_ch, v_sem));
  if v_r not like 'X:%CONSENT_VALUE_INVALID%' then raise exception 'FALHOU L8 (valor): %', v_r; end if;
  v_r := pg_temp.g_como('00000000-0000-4000-8000-0000000000aa', format('select app.v39_person_consent_set(%L::uuid, %L::uuid, ''Sim'', null)::text', v_ch, v_sem));
  if v_r not like 'X:%' then raise exception 'FALHOU L8 (sem conta): %', v_r; end if;
  v_res := v_res || 'L8 negativos ok; ';

  -- L9: reverter
  execute $r$-- LGPD_CADASTRO_1_reverter: volta app.v39_person_legacy_base ao corpo anterior e retira as funções novas.
-- As autorizações já gravadas em app.person_consents (canal cadastro_v39) e a finalidade church_care ficam (nada é apagado).
create or replace function app.v39_person_legacy_base(p_church_id uuid, p_person_id uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select jsonb_build_object(
    'id', p.id, 'codigo', coalesce(p.person_code::text, ''),
    'nome', p.full_name, 'apelido', coalesce(p.preferred_name, ''),
    'nasc', coalesce(p.birth_date::text, ''), 'sexo', app.v39_sexo_legado(p.sex), 'obs', coalesce(p.notes, ''),
    'tipo',   case cp.status when 'visiting' then 'Visitante' when 'institute' then 'Instituto' else 'Membro' end,
    'status', case cp.status when 'visiting' then 'Em visita' when 'institute' then 'Instituto' when 'inactive' then 'Inativo'
                             when 'closed' then 'Inativo' when 'transferred' then 'Inativo' else 'Ativo' end,
    'aceitaVisita',    case cp.accepts_home_visit   when true then 'Sim' when false then 'Não' else '' end,
    'frequentaIgreja', case cp.attends_other_church when true then 'Sim' when false then 'Não' else '' end,
    'igrejaQual', coalesce(cp.attends_church_text, ''), 'canal', coalesce(cp.source, ''), 'canalOutro', coalesce(cp.source_other, ''),
    'gcId', coalesce((select m.growth_group_id::text from app.growth_group_memberships m
                       where m.person_id = p.id and m.role_type = 'participant' and m.ended_at is null
                         and m.status in ('active','pending','inactive')
                       order by m.updated_at desc limit 1), ''),
    'fone', coalesce((select c.contact_value from app.person_contacts c
                       where c.person_id = p.id and c.contact_type in ('whatsapp','phone') and c.valid_until is null
                       order by c.is_primary desc, c.created_at desc limit 1), ''),
    'cep', coalesce(a.postal_code, ''), 'endereco', coalesce(a.street, ''), 'numero', coalesce(a.street_number, ''),
    'complemento', coalesce(a.complement, ''), 'bairro', coalesce(a.district, ''), 'cidade', coalesce(a.city, ''),
    'criadoPor', coalesce(to_jsonb(cp)->>'created_by', to_jsonb(cp)->>'created_by_user_account_id',
                          to_jsonb(p)->>'created_by_user_account_id', to_jsonb(p)->>'created_by', ''),
    'criadoEm', coalesce(cp.created_at, p.created_at),
    'jornada', coalesce(cp.journey_stage, case when cp.status = 'institute' then 'Instituto' else '' end),
    'deleted', cp.status = 'closed', 'updatedAt', greatest(p.updated_at, cp.updated_at), '_supabase', true)
    || jsonb_build_object('anonimizadoEm', p.anonymized_at, 'restritoLgpd', p.status = 'restricted' and p.anonymized_at is null)
  from app.people p
  join app.church_people cp on cp.person_id = p.id and cp.church_id = p_church_id
  left join lateral (select * from app.person_addresses x
                      where x.person_id = p.id and x.valid_until is null
                      order by x.is_primary desc, x.created_at desc limit 1) a on true
  where p.id = p_person_id
  order by (cp.ended_at is null) desc, cp.started_at desc nulls last
  limit 1;
$function$;

drop function if exists app.v39_person_consent_set(uuid, uuid, text, text);
drop function if exists private.v39_person_consent_legacy(uuid, uuid);
drop function if exists private.v39_church_care_purpose(uuid);
$r$;
  if app.v39_person_legacy(v_ch, v_pvol) ? 'consentimento' then raise exception 'FALHOU L9: reverter não voltou o cadastro'; end if;
  if to_regprocedure('app.v39_person_consent_set(uuid,uuid,text,text)') is not null then raise exception 'FALHOU L9: função ficou'; end if;
  v_res := v_res || 'L9 reverter ok';

  raise exception 'TESTE LGPD_CADASTRO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
