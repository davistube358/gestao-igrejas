-- =====================================================================
-- CONVITE_APP_1 · APLICAR (Diogo, 17/12/2026 — opção A: convite pela ficha)
-- Quem libera acessos convida um membro que JÁ está cadastrado. O link vai para o WhatsApp do cadastro; a pessoa
-- escolhe usuário, e-mail e senha e o usuário nasce ligado à MESMA pessoa (sem cadastro paralelo, sem fila de aprovação:
-- quem convidou já aprovou).
--
-- Regras:
--   R1 Convidar: permissão access.request.approve (a mesma da liberação de acesso). Pessoa da igreja, membro ativo
--      (status active/member), sem usuário no app, não anonimizada. Nível: os níveis da jornada (level_order), nunca master;
--      pastor só pelo master.
--   R2 O link carrega um token aleatório (2 uuid v4 = 244 bits). No banco fica só o hash SHA-256. Vale 72 h, uso único.
--      Convite novo para a mesma pessoa cancela o anterior (com motivo). Cancelar não apaga nada.
--   R3 Aceitar (só pela Edge auth, chave secreta): confere o convite de novo, o usuário livre e a versão da Política de
--      Privacidade; cria user_accounts + church_user_access + nível (aprovado por quem convidou), grava o aceite LGPD,
--      um pedido de acesso já aprovado (rastreio, mesma forma da liberação) e o histórico de acesso.
--   R4 Ler o convite (Edge, sem login) devolve só o primeiro nome, a igreja e o nível: nada de telefone, e-mail ou endereço.
-- =====================================================================

create table if not exists app.app_invites (
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id),
  person_id uuid not null references app.people(id),
  level_code text not null,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  channel text not null default 'whatsapp' check (channel in ('whatsapp', 'email', 'link')),
  status text not null default 'pending' check (status in ('pending', 'used', 'cancelled')),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  created_by_user_account_id uuid not null references app.user_accounts(id),
  used_at timestamptz,
  used_user_account_id uuid references app.user_accounts(id),
  cancelled_at timestamptz,
  cancelled_by_user_account_id uuid references app.user_accounts(id),
  cancel_reason text,
  constraint app_invites_used check ((status = 'used') = (used_at is not null and used_user_account_id is not null)),
  constraint app_invites_cancelled check ((status = 'cancelled') = (cancelled_at is not null and cancel_reason is not null))
);
create index if not exists app_invites_person_idx on app.app_invites (church_id, person_id, created_at desc);
create unique index if not exists app_invites_one_pending on app.app_invites (church_id, person_id) where status = 'pending';
alter table app.app_invites enable row level security;
revoke all on app.app_invites from anon, authenticated;
drop trigger if exists app_invites_prevent_delete on app.app_invites;
create trigger app_invites_prevent_delete before delete on app.app_invites
  for each row execute function audit.prevent_mutation();

-- Pessoa pode receber convite? null = pode; senão o código do motivo
create or replace function private.v39_convite_barreira(p_church_id uuid, p_person_id uuid)
returns text
language sql stable security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select case
    when not exists (select 1 from app.people p where p.id = p_person_id and p.status = 'active' and p.anonymized_at is null)
      then 'PERSON_NOT_FOUND'
    when not exists (select 1 from app.church_people cp where cp.church_id = p_church_id and cp.person_id = p_person_id
                      and cp.ended_at is null and cp.status in ('active', 'member'))
      then 'PERSON_NOT_MEMBER'
    when exists (select 1 from app.user_accounts ua where ua.person_id = p_person_id)
      then 'PERSON_HAS_USER'
  end;
$f$;
revoke all on function private.v39_convite_barreira(uuid, uuid) from public, anon, authenticated;

create or replace function app.v39_invite_create(p_church_id uuid, p_person_id uuid, p_level_code text, p_channel text default 'whatsapp')
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_bar text; v_token text; v_id uuid; v_exp timestamptz := now() + interval '72 hours';
  v_nivel text := lower(btrim(coalesce(p_level_code, '')));
  v_canal text := coalesce(nullif(lower(btrim(p_channel)), ''), 'whatsapp');
  v_nome text; v_fone text; v_nnome text; v_canc int;
begin
  if v_actor is null or app.current_church_user_access_id(p_church_id) is null then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not app.has_permission('access.request.approve', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao para convidar');
  end if;
  v_bar := private.v39_convite_barreira(p_church_id, p_person_id);
  if v_bar is not null then perform app.raise_domain_error(v_bar, 'Pessoa nao pode receber convite'); end if;
  select ap.name into v_nnome from app.access_profiles ap
   where ap.code = v_nivel and ap.is_active and ap.level_order is not null and ap.code <> 'master';
  if v_nnome is null then perform app.raise_domain_error('LEVEL_NOT_AVAILABLE', 'Escolha o nivel', jsonb_build_object('level', v_nivel)); end if;
  if v_nivel = 'pastor' and not private.v32_has_master_profile(v_actor, p_church_id) then
    perform app.raise_domain_error('PROFILE_CHANGE_RESTRICTED', 'Somente o master convida com o nivel pastor');
  end if;
  if v_canal not in ('whatsapp', 'email', 'link') then v_canal := 'link'; end if;

  update app.app_invites set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_actor,
         cancel_reason = 'Substituido por novo convite'
   where church_id = p_church_id and person_id = p_person_id and status = 'pending';
  get diagnostics v_canc = row_count;

  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into app.app_invites (church_id, person_id, level_code, token_hash, channel, expires_at, created_by_user_account_id)
  values (p_church_id, p_person_id, v_nivel, encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), v_canal, v_exp, v_actor)
  returning id into v_id;

  select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_nome from app.people p where p.id = p_person_id;
  select pc.normalized_value into v_fone from app.person_contacts pc
   where pc.person_id = p_person_id and pc.contact_type = 'whatsapp' and pc.valid_until is null
   order by pc.is_primary desc, pc.created_at desc limit 1;

  insert into audit.events (church_id, actor_user_account_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (p_church_id, v_actor, 'app_invite_created', 'app', 'app_invites', v_id::text, 'authorization', 'personal', 'success', 'rpc',
          jsonb_build_object('person_id', p_person_id, 'level', v_nivel, 'channel', v_canal, 'by', v_actor, 'cancelled_previous', v_canc));

  return jsonb_build_object('ok', true, 'conviteId', v_id, 'token', v_token, 'expira', v_exp,
                            'nome', v_nome, 'fone', coalesce(v_fone, ''), 'nivel', v_nivel, 'nivelNome', v_nnome,
                            'cancelados', v_canc);
end $f$;
revoke all on function app.v39_invite_create(uuid, uuid, text, text) from public, anon;
grant execute on function app.v39_invite_create(uuid, uuid, text, text) to authenticated;

create or replace function app.v39_invite_cancel(p_church_id uuid, p_person_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_actor uuid := app.current_user_account_id(); v_n int;
begin
  if v_actor is null or app.current_church_user_access_id(p_church_id) is null then
    perform app.raise_domain_error('ACCESS_DENIED', 'Sem acesso ativo a esta igreja');
  end if;
  if not app.has_permission('access.request.approve', p_church_id, 'church', p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  update app.app_invites set status = 'cancelled', cancelled_at = now(), cancelled_by_user_account_id = v_actor, cancel_reason = btrim(p_reason)
   where church_id = p_church_id and person_id = p_person_id and status = 'pending';
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'cancelados', v_n);
end $f$;
revoke all on function app.v39_invite_cancel(uuid, uuid, text) from public, anon;
grant execute on function app.v39_invite_cancel(uuid, uuid, text) to authenticated;

-- Convite pendente da pessoa (para a ficha): quando expira e quem convidou. Sem token.
create or replace function app.v39_invite_status(p_church_id uuid, p_person_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
begin
  if app.current_user_account_id() is null or app.current_church_user_access_id(p_church_id) is null
     or not app.has_permission('access.request.approve', p_church_id, 'church', p_church_id) then
    return jsonb_build_object('pode', false);
  end if;
  return jsonb_build_object('pode', true, 'barreira', private.v39_convite_barreira(p_church_id, p_person_id),
    'pendente', (select jsonb_build_object('expira', i.expires_at, 'vencido', i.expires_at <= now(), 'nivel', i.level_code,
                                           'criadoEm', i.created_at, 'por', ua.username)
                   from app.app_invites i left join app.user_accounts ua on ua.id = i.created_by_user_account_id
                  where i.church_id = p_church_id and i.person_id = p_person_id and i.status = 'pending'
                  order by i.created_at desc limit 1));
end $f$;
revoke all on function app.v39_invite_status(uuid, uuid) from public, anon;
grant execute on function app.v39_invite_status(uuid, uuid) to authenticated;

-- Edge (sem login): o que a tela do convite mostra. Erros: INVITE_INVALID, INVITE_USED, INVITE_EXPIRED, INVITE_BLOCKED
create or replace function app.edge_invite_check(p_token_hash text)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare i app.app_invites%rowtype; v_nome text; v_igreja text; v_nivel text;
begin
  select * into i from app.app_invites where token_hash = lower(btrim(coalesce(p_token_hash, '')));
  if i.id is null or i.status = 'cancelled' then perform app.raise_domain_error('INVITE_INVALID', 'Convite invalido'); end if;
  if i.status = 'used' then perform app.raise_domain_error('INVITE_USED', 'Convite ja usado'); end if;
  if i.expires_at <= now() then perform app.raise_domain_error('INVITE_EXPIRED', 'Convite vencido'); end if;
  if private.v39_convite_barreira(i.church_id, i.person_id) is not null then perform app.raise_domain_error('INVITE_BLOCKED', 'Convite indisponivel'); end if;
  select coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) into v_nome from app.people p where p.id = i.person_id;
  select c.name into v_igreja from app.churches c where c.id = i.church_id;
  select ap.name into v_nivel from app.access_profiles ap where ap.code = i.level_code;
  return jsonb_build_object('ok', true, 'nome', v_nome, 'igreja', v_igreja, 'igrejaId', i.church_id, 'nivel', v_nivel, 'expira', i.expires_at);
end $f$;
revoke all on function app.edge_invite_check(text) from public, anon, authenticated;
grant execute on function app.edge_invite_check(text) to service_role;

-- Edge (chave secreta), depois de criar o usuário Auth: cria a conta do app ligada à pessoa do convite.
create or replace function app.edge_invite_accept(p_token_hash text, p_auth_user_id uuid, p_username text, p_email text,
                                                  p_term_version text, p_fingerprint text default null)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  i app.app_invites%rowtype; v_user text := lower(btrim(coalesce(p_username, ''))); v_mail text := lower(btrim(coalesce(p_email, '')));
  v_prof uuid; v_ua uuid; v_cua uuid; v_req uuid; v_pol app.v39_privacy_policy_versions; v_bar text;
begin
  select * into i from app.app_invites where token_hash = lower(btrim(coalesce(p_token_hash, ''))) for update;
  if i.id is null or i.status = 'cancelled' then perform app.raise_domain_error('INVITE_INVALID', 'Convite invalido'); end if;
  if i.status = 'used' then perform app.raise_domain_error('INVITE_USED', 'Convite ja usado'); end if;
  if i.expires_at <= now() then perform app.raise_domain_error('INVITE_EXPIRED', 'Convite vencido'); end if;
  v_bar := private.v39_convite_barreira(i.church_id, i.person_id);
  if v_bar is not null then perform app.raise_domain_error('INVITE_BLOCKED', 'Convite indisponivel', jsonb_build_object('motivo', v_bar)); end if;
  if p_auth_user_id is null then perform app.raise_domain_error('AUTH_USER_REQUIRED', 'Conta de login ausente'); end if;
  if not app.is_valid_username(v_user) then perform app.raise_domain_error('USERNAME_INVALID', 'Usuario invalido'); end if;
  if not coalesce(app.edge_username_available(v_user), false) then perform app.raise_domain_error('USERNAME_UNAVAILABLE', 'Usuario indisponivel'); end if;
  if v_mail !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then perform app.raise_domain_error('EMAIL_INVALID', 'E-mail invalido'); end if;
  v_pol := private.v39_privacy_current(i.church_id);
  if v_pol.id is null then perform app.raise_domain_error('PRIVACY_POLICY_MISSING', 'Nenhuma politica publicada'); end if;
  if p_term_version is distinct from v_pol.version then perform app.raise_domain_error('PRIVACY_VERSION_NOT_CURRENT', 'Versao da politica desatualizada'); end if;
  select ap.id into v_prof from app.access_profiles ap where ap.code = i.level_code and ap.is_active;
  if v_prof is null then perform app.raise_domain_error('LEVEL_NOT_AVAILABLE', 'Nivel indisponivel'); end if;

  insert into app.user_accounts (auth_user_id, person_id, username, status, activated_at, created_by, updated_by)
  values (p_auth_user_id, i.person_id, v_user, 'active', now(), i.created_by_user_account_id, i.created_by_user_account_id)
  returning id into v_ua;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id, approval_notes)
  values (i.church_id, v_ua, 'active', now(), now(), i.created_by_user_account_id, 'Convite pelo app (CONVITE_APP_1)')
  returning id into v_cua;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
  values (v_cua, v_prof, true, now(), i.created_by_user_account_id, 'Convite pelo app');

  update app.church_people set status = case when exists (select 1 from app.people pp where pp.id = i.person_id and pp.cpf is not null) then 'member' else status end,
         updated_at = now(), updated_by = i.created_by_user_account_id
   where church_id = i.church_id and person_id = i.person_id and ended_at is null and status = 'active';

  insert into app.access_requests (church_id, person_id, email, requested_profile_id, request_notes, status, requested_username, requested_auth_user_id,
                                   decided_at, decided_by_user_account_id, decision_reason, created_user_account_id, created_church_user_access_id)
  values (i.church_id, i.person_id, v_mail, v_prof, 'Convite pelo app', 'approved', v_user, p_auth_user_id,
          now(), i.created_by_user_account_id, 'Convite pelo app (CONVITE_APP_1)', v_ua, v_cua)
  returning id into v_req;

  perform private.v39_privacy_grant(i.church_id, i.person_id, v_pol, 'app_invite', v_ua, nullif(left(p_fingerprint, 64), ''));

  insert into app.access_history (action, church_id, access_request_id, church_user_access_id, user_account_id, performed_by_user_account_id,
                                  previous_status, new_status, reason, metadata)
  values ('approved', i.church_id, v_req, v_cua, v_ua, i.created_by_user_account_id, 'pending', 'approved', 'Convite pelo app',
          jsonb_build_object('profile', i.level_code, 'invite_id', i.id, 'via', 'convite'));

  update app.app_invites set status = 'used', used_at = now(), used_user_account_id = v_ua where id = i.id;

  insert into audit.events (church_id, actor_person_id, action, entity_schema, entity_name, entity_id, event_category, sensitivity, outcome, source, metadata)
  values (i.church_id, i.person_id, 'app_invite_accepted', 'app', 'app_invites', i.id::text, 'approval', 'personal', 'success', 'edge_auth',
          jsonb_build_object('user_account_id', v_ua, 'level', i.level_code, 'policy_version', v_pol.version));

  return jsonb_build_object('ok', true, 'user_account_id', v_ua, 'church_id', i.church_id, 'username', v_user);
exception
  when unique_violation then
    perform app.raise_domain_error('ACCESS_APPROVAL_CONFLICT', 'Usuario, e-mail ou vinculo ja existente');
    return null;
end $f$;
revoke all on function app.edge_invite_accept(text, uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function app.edge_invite_accept(text, uuid, text, text, text, text) to service_role;
