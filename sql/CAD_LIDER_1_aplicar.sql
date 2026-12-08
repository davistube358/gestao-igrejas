-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- CAD_LIDER_1 · APLICAR (Diogo, 08/12/2026)
-- Liderança escolhida por ministério e por GC no cadastro (etapa 1 da correção do vínculo pessoa × GC).
--
-- Antes: no Solicitar acesso, o nível Líder marcava a pessoa como líder de TODOS os ministérios marcados, e o
-- GC pedido virava liderança sozinho na liberação (nível Líder + GC sem líder), sem a pessoa dizer se lidera.
-- Agora: a pessoa (e quem libera) diz em cada ministério e no GC se é líder. Os ministérios já guardavam isso
-- (access_request_ministries.as_leader); faltava o GC.
--
-- 1) app.access_requests.requested_gc_as_leader (nova, opcional): true = líder do GC pedido; false = participante;
--    nulo = pedido antigo (vale a regra antiga).
-- 2) private.v39_nivel_lidera(perfil): o nível pode liderar GC? (Líder, Supervisor, Pastor e Master; pela ordem do nível,
--    sem nome fixo de perfil).
-- 3) app.approve_access_request: a decisão "líder ou participante do GC" passa a ler a coluna nova. Pedido antigo (nulo)
--    segue a regra de antes. Só esse trecho muda (troca de texto conferida; se não achar o trecho, nada é alterado).
-- 4) app.list_access_requests devolve requested_gc_as_leader (a tela Liberar acesso já vem marcada).
-- 5) app.edge_create_access_request_with_consent_v5 (só a Edge, service_role): a _v4 + "sou líder do GC".
-- 6) app.v39_access_approve_v4 (quem libera): a _v3 + "líder do GC" confirmado ou trocado na liberação. Confere conta,
--    pedido pendente e a permissão access.request.approve ANTES de gravar; líder do GC exige nível que lidera.
--
-- Nada é apagado. Rodar depois do teste CAD_LIDER_1_teste_rollback.sql ter passado.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
-- CADLIDER1-BODY-START

-- 1) coluna nova (opcional)
alter table app.access_requests add column if not exists requested_gc_as_leader boolean;
comment on column app.access_requests.requested_gc_as_leader is
  'CAD_LIDER_1: no cadastro ou na liberação, a pessoa é LÍDER do GC pedido (true) ou participante (false). Nulo = pedido antigo: vale a regra antiga (nível Líder + GC sem líder).';

-- 2) o nível pode liderar GC? (pela ordem do nível: Líder=3, Supervisor=4, Pastor=5; Master à parte)
create or replace function private.v39_nivel_lidera(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select coalesce((select ap.role_group = 'master' or (ap.role_group = 'jornada' and coalesce(ap.level_order, 0) >= 3)
                     from app.access_profiles ap where ap.id = p_profile_id and ap.is_active), false)
$f$;
revoke all on function private.v39_nivel_lidera(uuid) from public, anon, authenticated;

-- 3) approve_access_request: só o trecho da liderança do GC
do $p$
declare d text; v_old text := 'if v_code = ''leader'' then'; n int;
begin
  d := pg_get_functiondef('app.approve_access_request(uuid,uuid,text,uuid,uuid,text,text)'::regprocedure);
  if position('CAD_LIDER_1' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'CAD_LIDER_1: trecho da liderança do GC não encontrado em approve_access_request (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old,
    'if (v_req.requested_gc_as_leader is null and v_code = ''leader'') or (v_req.requested_gc_as_leader is true and private.v39_nivel_lidera(p_profile_id)) then   /* CAD_LIDER_1 */');
  execute d;
end $p$;

-- 4) list_access_requests devolve o "líder do GC" pedido
do $p$
declare d text; v_old text := '''requested_gc_id'', x.requested_gc_id,'; n int;
begin
  d := pg_get_functiondef('app.list_access_requests(uuid,text,integer,integer)'::regprocedure);
  if position('requested_gc_as_leader' in d) > 0 then return; end if;
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'CAD_LIDER_1: trecho do GC não encontrado em list_access_requests (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_old || ' ''requested_gc_as_leader'', x.requested_gc_as_leader,');
  execute d;
end $p$;

-- 5) cadastro (Edge): _v4 + "sou líder do GC"
create or replace function app.edge_create_access_request_with_consent_v5(p_auth_user_id uuid, p_username text, p_email text, p_church_id uuid,
  p_full_name text, p_term_version text, p_whatsapp text, p_preferred_name text, p_requested_profile_code text, p_requested_gc_id uuid,
  p_notes text, p_fingerprint text, p_perfis jsonb, p_ministerios jsonb, p_gc_lider boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v jsonb; v_req uuid; v_lider boolean;
begin
  v := app.edge_create_access_request_with_consent_v4(p_auth_user_id, p_username, p_email, p_church_id, p_full_name, p_term_version,
         p_whatsapp, p_preferred_name, p_requested_profile_code, p_requested_gc_id, p_notes, p_fingerprint,
         coalesce(p_perfis, '[]'::jsonb), coalesce(p_ministerios, '[]'::jsonb));
  v_req := (v ->> 'request_id')::uuid;
  -- só nível que lidera pode pedir a liderança do GC; sem GC gravado (o banco pode ter descartado), fica nulo
  update app.access_requests r
     set requested_gc_as_leader = case when r.requested_gc_id is null then null
                                       when private.v39_nivel_lidera(r.requested_profile_id) then coalesce(p_gc_lider, false)
                                       else false end
   where r.id = v_req
  returning r.requested_gc_as_leader into v_lider;
  return v || jsonb_build_object('gcLider', v_lider);
end $f$;
revoke all on function app.edge_create_access_request_with_consent_v5(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb, boolean) from public, anon, authenticated;
grant execute on function app.edge_create_access_request_with_consent_v5(uuid, text, text, uuid, text, text, text, text, text, uuid, text, text, jsonb, jsonb, boolean) to service_role;

-- 6) liberação: _v3 + "líder do GC" (nulo = mantém o que o cadastro pediu)
create or replace function app.v39_access_approve_v4(p_request_id uuid, p_confirmed_person_id uuid, p_cpf text, p_profile_id uuid, p_gc_id uuid,
  p_church_person_status text, p_reason text, p_perfis jsonb, p_ministerios jsonb, p_gc_lider boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare v_actor uuid := app.current_user_account_id(); v_req app.access_requests%rowtype;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  select * into v_req from app.access_requests where id = p_request_id for update;
  if not found or v_req.status not in ('pending', 'under_review', 'correction_requested') then
    perform app.raise_domain_error('ACCESS_REQUEST_NOT_PENDING', 'Solicitacao indisponivel');
  end if;
  if not app.has_permission('access.request.approve', v_req.church_id, 'church', v_req.church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if p_gc_lider is true and p_gc_id is not null and not private.v39_nivel_lidera(p_profile_id) then
    perform app.raise_domain_error('GC_LEADER_LEVEL', 'Para liderar o GC, o nivel precisa ser Lider, Supervisor ou Pastor');
  end if;
  if p_gc_lider is not null then
    update app.access_requests set requested_gc_as_leader = case when p_gc_id is null then null else p_gc_lider end where id = p_request_id;
  end if;
  return app.v39_access_approve_v3(p_request_id, p_confirmed_person_id, p_cpf, p_profile_id, p_gc_id, p_church_person_status, p_reason,
                                   coalesce(p_perfis, '[]'::jsonb), coalesce(p_ministerios, '[]'::jsonb));
end $f$;
revoke all on function app.v39_access_approve_v4(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb, boolean) from public, anon;
grant execute on function app.v39_access_approve_v4(uuid, uuid, text, uuid, uuid, text, text, jsonb, jsonb, boolean) to authenticated;

notify pgrst, 'reload schema';
-- CADLIDER1-BODY-END
commit;
