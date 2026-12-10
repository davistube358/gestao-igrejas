-- ATEND_PODE_1 teste com rollback: cria a função, compara com atend_channel_status conta a conta e desfaz tudo.
begin;

create or replace function app.atend_pode_ver(p_church_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $function$
  select app.current_user_account_id() is not null and p_church_id is not null
     and coalesce(app.v39_has_church_access(p_church_id), false)
     and coalesce(private.v39_pode(p_church_id, 'atend.conversations.view'), false)
$function$;

comment on function app.atend_pode_ver(uuid) is
  'ATEND_PODE_1: mesma regra de private.atend_need(church, atend.conversations.view), devolvendo true/false (o app consulta sem gerar PERMISSION_DENIED).';

revoke all on function app.atend_pode_ver(uuid) from public, anon;
grant execute on function app.atend_pode_ver(uuid) to authenticated, service_role;


do $t$
declare
  v_ch uuid; a record; v_pode boolean; v_status boolean; v_sim int := 0; v_nao int := 0; v_ok text := '';
begin
  select id into v_ch from app.churches where status = 'active' order by created_at limit 1;
  -- T1: para cada conta ativa da igreja, atend_pode_ver = (atend_channel_status não recusa)
  for a in select ua.auth_user_id from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
            where cua.church_id = v_ch and cua.status = 'active' and cua.ended_at is null and ua.status = 'active' limit 60 loop
    perform set_config('request.jwt.claims', json_build_object('sub', a.auth_user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', a.auth_user_id::text, true);
    v_pode := app.atend_pode_ver(v_ch);
    begin perform app.atend_channel_status(v_ch); v_status := true;
    exception when others then if sqlerrm <> 'PERMISSION_DENIED' then raise exception 'T1 FALHOU: erro inesperado %', sqlerrm; end if; v_status := false; end;
    if v_pode is distinct from v_status then raise exception 'T1 FALHOU: conta % pode_ver=% status=%', a.auth_user_id, v_pode, v_status; end if;
    if v_pode then v_sim := v_sim + 1; else v_nao := v_nao + 1; end if;
  end loop;
  if v_sim + v_nao = 0 then raise exception 'T1 FALHOU: nenhuma conta testada'; end if;
  v_ok := v_ok || 'T1(' || v_sim || ' veem, ' || v_nao || ' não veem) ';

  -- T2: sem usuário (sessão caída) ou sem igreja → false, sem erro
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  if app.atend_pode_ver(v_ch) then raise exception 'T2 FALHOU: sem usuário deu true'; end if;
  if coalesce(app.atend_pode_ver(null), false) then raise exception 'T2 FALHOU: sem igreja deu true'; end if;
  v_ok := v_ok || 'T2 ';

  -- T3: anon não executa; authenticated executa
  if has_function_privilege('anon', 'app.atend_pode_ver(uuid)', 'execute') then raise exception 'T3 FALHOU: anon executa'; end if;
  if not has_function_privilege('authenticated', 'app.atend_pode_ver(uuid)', 'execute') then raise exception 'T3 FALHOU: authenticated não executa'; end if;
  v_ok := v_ok || 'T3 ';

  raise exception 'TESTE ATEND_PODE_1 CONCLUIDO (nada foi gravado): %', v_ok;
end
$t$;
