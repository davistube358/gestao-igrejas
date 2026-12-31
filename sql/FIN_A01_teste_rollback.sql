-- FIN_A01: teste com rollback na igreja Demo. Termina SEMPRE em erro, desfazendo tudo.
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001';
  u_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  u_sec uuid := '0530048c-9bd9-41e2-8f6b-24e1f8159a6c';   -- voluntário; vira Secretaria só neste teste
  u_fora uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';  -- discípulo, sem Financeiro
  a_sec uuid; cua_sec uuid; v_exp uuid; v_ev uuid; v_dir text; v text; n text;
  q text := 'select coalesce(string_agg(split_part(name, ''/'', 3), '','' order by name), ''nada'') from storage.objects where bucket_id = ''fin-comprovantes'' and name like $1';
begin
  select ua.id, cu.id into a_sec, cua_sec from app.user_accounts ua
    join app.church_user_access cu on cu.user_account_id = ua.id and cu.church_id = c and cu.status = 'active'
   where ua.auth_user_id = u_sec;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, assignment_reason)
  values (cua_sec, 'f32eb7ae-46cb-4e93-af83-3bf1d443a47c', false, 'teste FIN_A01');
  select id into v_exp from app.financial_expenses where church_id = c order by created_at desc limit 1;
  update app.financial_expenses set created_by_user_account_id = a_sec where id = v_exp;
  v_dir := c::text || '/teste-a01/';
  insert into storage.objects (bucket_id, name, owner_id) values
    ('fin-comprovantes', v_dir || 'alheio', u_master::text),
    ('fin-comprovantes', v_dir || 'despesa', u_master::text),
    ('fin-comprovantes', v_dir || 'proprio', u_sec::text);
  insert into app.v39_fin_evidence (church_id, storage_path, file_name, uploaded_by_user_account_id)
  select c, v_dir || 'despesa', 'despesa', ua.id from app.user_accounts ua where ua.auth_user_id = u_master returning id into v_ev;
  delete from app.v39_fin_meta where key = 'exp_evid:' || v_exp::text;
  insert into app.v39_fin_meta (key, value) values ('exp_evid:' || v_exp::text, v_ev::text);

  -- antes: confirma o problema e que a Secretaria simulada tem só "criar despesa"
  perform set_config('request.jwt.claims', json_build_object('sub', u_sec, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_sec::text, true);
  if not private.v39_fin_has(c, 'financial.expenses.create') or private.v39_fin_has(c, 'financial.evidence.view') then
    raise exception 'FALHA preparo: Secretaria simulada sem as permissoes esperadas'; end if;
  set local role authenticated; execute q into v using v_dir || '%'; reset role;
  if v <> 'alheio,despesa,proprio' then raise exception 'FALHA antes: Secretaria via %', v; end if;

  -- aplica
  execute $d$-- FIN_A01: comprovante do Financeiro só para quem tem "ver comprovantes", para quem enviou o arquivo
-- ou para quem criou a despesa a que ele pertence. Antes, "criar despesa" abria todos.
create or replace function private.v39_fin_can_read_evidence(p_name text, p_owner text)
returns boolean language plpgsql stable security definer set search_path = '' as $f$
declare v_c uuid; v_me uuid;
begin
  begin v_c := split_part(p_name, '/', 1)::uuid; exception when others then return false; end;
  if private.v39_fin_has(v_c, 'financial.evidence.view') then return true; end if;
  -- o próprio envio (o Storage relê a linha logo depois de gravar)
  if p_owner = auth.uid()::text and private.v39_fin_can_upload(v_c::text) then return true; end if;
  if not private.v39_fin_has(v_c, 'financial.expenses.create') then return false; end if;
  v_me := private.v39_fin_me();
  return exists (select 1
    from app.v39_fin_evidence ev
    join app.v39_fin_meta m on m.value = ev.id::text and m.key like 'exp_evid:%'
    join app.financial_expenses e on m.key = 'exp_evid:' || e.id::text
   where ev.storage_path = p_name and ev.church_id = v_c and e.church_id = v_c
     and e.created_by_user_account_id = v_me);
end $f$;
revoke all on function private.v39_fin_can_read_evidence(text, text) from public, anon;
grant execute on function private.v39_fin_can_read_evidence(text, text) to authenticated;
$d$;
  alter policy v39_fin_evid_select on storage.objects using (bucket_id = 'fin-comprovantes' and private.v39_fin_can_read_evidence(name, owner_id));

  set local role authenticated; execute q into v using v_dir || '%';
  insert into storage.objects (bucket_id, name, owner_id) values ('fin-comprovantes', v_dir || 'zenvio', u_sec::text) returning name into n;
  reset role;
  if v <> 'despesa,proprio' then raise exception 'FALHA Secretaria depois: %', v; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', u_master, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_master::text, true);
  set local role authenticated; execute q into v using v_dir || '%'; reset role;
  if v <> 'alheio,despesa,proprio,zenvio' then raise exception 'FALHA Master: %', v; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', u_fora, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_fora::text, true);
  set local role authenticated; execute q into v using v_dir || '%'; reset role;
  if v <> 'nada' then raise exception 'FALHA sem Financeiro: %', v; end if;

  -- reverter
  alter policy v39_fin_evid_select on storage.objects using (bucket_id = 'fin-comprovantes' and private.v39_fin_can_read_file((storage.foldername(name))[1]));
  perform set_config('request.jwt.claims', json_build_object('sub', u_sec, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_sec::text, true);
  set local role authenticated; execute q into v using v_dir || '%'; reset role;
  if v <> 'alheio,despesa,proprio,zenvio' then raise exception 'FALHA reverter: %', v; end if;

  raise exception 'TESTE FIN_A01 CONCLUIDO (nada foi gravado): problema confirmado; Secretaria so o proprio e o da sua despesa; envio ok; Master tudo; sem Financeiro nada; reverter ok';
end $t$;
