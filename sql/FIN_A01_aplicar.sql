-- FIN_A01: aplicar (voltar atrás: FIN_A01_reverter.sql)
begin;
-- FIN_A01: comprovante do Financeiro só para quem tem "ver comprovantes", para quem enviou o arquivo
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
alter policy v39_fin_evid_select on storage.objects using (bucket_id = 'fin-comprovantes' and private.v39_fin_can_read_evidence(name, owner_id));
commit;
