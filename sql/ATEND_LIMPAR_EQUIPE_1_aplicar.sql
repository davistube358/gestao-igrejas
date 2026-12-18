-- ATEND_LIMPAR_EQUIPE_1: botão "Limpar conversas com a equipe" no Atendimento (só Master e Pastor).
-- Encerra de uma vez as conversas que estão na aba "Com a equipe" (status 'human'), com motivo obrigatório.
-- Nada é apagado: a conversa fica 'closed' (closed_at, closed_by, close_reason), igual app.atend_close, e cada uma
-- ganha o seu registro no log do Atendimento. Conversas sensíveis ficam de fora, a menos que quem pede tenha
-- atend.sensitive.view (mesma regra do atend_close). Aguardando equipe e Com a IA não são tocadas.
-- Quem pode: conta ativa + acesso ativo à igreja + atend.conversations.reply + perfil Master ou Pastor ativo na igreja.
-- app.atend_pode_limpar_equipe(igreja) devolve true/false para o app mostrar o botão (o banco confere de novo ao executar).
-- Teste antes: sql/ATEND_LIMPAR_EQUIPE_1_teste_rollback.sql.
begin;

create or replace function private.atend_master_ou_pastor(p_church_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select app.current_user_account_id() is not null and p_church_id is not null
     and coalesce(app.v39_has_church_access(p_church_id), false)
     and exists (select 1 from app.user_profile_assignments upa
                   join app.church_user_access cua on cua.id = upa.church_user_access_id
                   join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.user_account_id = app.current_user_account_id() and cua.church_id = p_church_id and cua.status = 'active'
                    and ap.code in ('master', 'pastor') and ap.is_active
                    and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
$function$;
revoke all on function private.atend_master_ou_pastor(uuid) from public, anon;

create or replace function app.atend_pode_limpar_equipe(p_church_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select coalesce(private.atend_master_ou_pastor(p_church_id), false)
     and coalesce(private.v39_pode(p_church_id, 'atend.conversations.reply'), false)
$function$;
revoke all on function app.atend_pode_limpar_equipe(uuid) from public, anon;
grant execute on function app.atend_pode_limpar_equipe(uuid) to authenticated, service_role;

create or replace function app.atend_close_team_all(p_church_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare
  v_me uuid := private.atend_need(p_church_id, 'atend.conversations.reply');
  v_r text := left(btrim(coalesce(p_reason, '')), 300);
  v_sens boolean := coalesce(private.v39_pode(p_church_id, 'atend.sensitive.view'), false);
  c record; v_n integer := 0; v_pul integer := 0;
begin
  if not coalesce(private.atend_master_ou_pastor(p_church_id), false) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente Master ou Pastor');
  end if;
  if length(v_r) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  for c in select id, status, sensitivity, assigned_user_account_id from app.atend_conversations
            where church_id = p_church_id and status = 'human' for update
  loop
    if c.sensitivity = 'sensitive' and not (v_sens or c.assigned_user_account_id is not distinct from v_me) then
      v_pul := v_pul + 1; continue;
    end if;
    update app.atend_conversations
       set status = 'closed', closed_at = now(), closed_by_user_account_id = v_me, close_reason = v_r,
           ai_context = '{}'::jsonb, waiting_team_since = null, needs_human = false, updated_at = now()
     where id = c.id;
    perform private.atend_log(p_church_id, 'conversation', c.id, 'closed', v_r, jsonb_build_object('status_anterior', c.status, 'em_lote', true));
    v_n := v_n + 1;
  end loop;
  perform private.atend_log(p_church_id, 'settings', p_church_id, 'team_conversations_cleared', v_r, jsonb_build_object('encerradas', v_n, 'sensiveis_mantidas', v_pul));
  return jsonb_build_object('ok', true, 'encerradas', v_n, 'sensiveisMantidas', v_pul);
end $function$;
revoke all on function app.atend_close_team_all(uuid, text) from public, anon;
grant execute on function app.atend_close_team_all(uuid, text) to authenticated;

commit;

select to_regprocedure('app.atend_close_team_all(uuid,text)') is not null as limpar_equipe,
       to_regprocedure('app.atend_pode_limpar_equipe(uuid)') is not null as pode_limpar;
