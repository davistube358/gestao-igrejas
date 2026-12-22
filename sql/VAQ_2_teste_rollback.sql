-- VAQ_2 · TESTE COM ROLLBACK: aplica, testa e termina em erro de propósito (nada fica gravado).

alter table app.v39_vaq add column if not exists deleted_at timestamptz;

create or replace function app.v39_vaq_painel(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v_role text := private.v39_min_role(p_church_id, p_ministry_id); v_lid boolean; v_eu uuid := private.v39_fin_me_person();
begin
  if private.v39_fin_me() is null or v_role is null
     or not exists (select 1 from app.ministries where id = p_ministry_id and church_id = p_church_id) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a este ministério');
  end if;
  v_lid := v_role in ('admin','leader');
  return jsonb_build_object(
    'lider', v_lid,
    'membros', (select count(*) from app.ministry_memberships where ministry_id = p_ministry_id and church_id = p_church_id and status = 'active'),
    'vaquinhas', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'titulo', v.title, 'descricao', v.description, 'foto', v.photo_path, 'meta', v.goal, 'mensal', v.monthly,
        'inicio', v.starts_on, 'fim', v.ends_on, 'pix', v.pix_key, 'status', v.status, 'motivo', v.cancel_reason, 'podeExcluir', v.starts_on > current_date,
        'recebido', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted'), 0),
        'meu', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted' and l.person_id = v_eu), 0),
        'pessoas', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('pessoaId', p.id, 'nome', p.full_name,
              'total', coalesce((select sum(amount) from app.v39_vaq_lanc l where l.vaq_id = v.id and l.status = 'posted' and l.person_id = p.id), 0)) order by p.full_name)
            from app.people p where p.id in (
              select person_id from app.ministry_memberships where ministry_id = v.ministry_id and status = 'active'
              union select person_id from app.v39_vaq_lanc where vaq_id = v.id)), '[]'::jsonb) end,
        'lancamentos', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'nome', p.full_name, 'valor', l.amount,
              'forma', l.method, 'data', l.received_on, 'status', l.status, 'motivo', l.reversal_reason) order by l.created_at desc)
            from app.v39_vaq_lanc l join app.people p on p.id = l.person_id where l.vaq_id = v.id), '[]'::jsonb) end
      ) order by (v.status = 'open') desc, v.created_at desc)
      from app.v39_vaq v where v.church_id = p_church_id and v.ministry_id = p_ministry_id and v.deleted_at is null and (v_lid or v.status <> 'cancelled')), '[]'::jsonb),
    'pedidos', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'oQue', q.need, 'porque', q.reason, 'link', q.link,
        'valor', e.requested_amount, 'aprovado', e.approved_amount, 'status', e.status,
        'motivo', coalesce(case e.status when 'rejected' then e.rejection_reason when 'correction_requested' then e.correction_reason when 'cancelled' then e.cancellation_reason end, ''),
        'data', q.created_at) order by q.created_at desc)
      from app.v39_vaq_pedido q join app.financial_expenses e on e.id = q.expense_id
      where q.church_id = p_church_id and q.ministry_id = p_ministry_id), '[]'::jsonb) else '[]'::jsonb end);
end $f$;

create or replace function app.v39_vaq_cancelar(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v app.v39_vaq%rowtype; v_excluir boolean;
begin
  select * into v from app.v39_vaq where id = p_id and church_id = p_church_id and status <> 'cancelled' for update;
  perform private.v39_vaq_lider(p_church_id, v.ministry_id);
  if exists (select 1 from app.v39_vaq_lanc where vaq_id = p_id and status = 'posted') then
    perform app.raise_domain_error('VAQ_HAS_MONEY', 'Já há valores recebidos: desfaça (devolva) antes de cancelar'); end if;
  -- antes da data de início é exclusão: some da tela, o registro fica no banco
  v_excluir := v.starts_on > current_date;
  update app.v39_vaq set status = 'cancelled', cancelled_at = now(), updated_at = now(),
    deleted_at = case when v_excluir then now() end,
    cancel_reason = case when v_excluir then 'Excluída antes de começar' else private.v39_fin_reason(p_reason) end
   where id = p_id;
  return jsonb_build_object('ok', true, 'excluida', v_excluir);
end $f$;

-- ───────── TESTE (Igreja Demonstração; desfeito pelo raise no final) ─────────
do $t$
declare
  c uuid := 'dec0de00-0000-4000-8000-000000000001'; mi uuid := 'e4737807-572d-4903-985c-1e85ef1602bb';
  lid uuid := '93d0a138-871e-46d2-ba10-aca286851114'; vol uuid := 'edc3ab82-90c4-448e-a980-ea379c35a976';
  pes_vol uuid := '799a48c2-cfe1-434c-8899-c31148781495';
  r jsonb; fut uuid; hj uuid; n int; ok text := '';
begin
  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  set local role authenticated;
  fut := (app.v39_vaq_save(c, jsonb_build_object('ministerioId', mi, 'titulo', 'Futura', 'meta', 10, 'inicio', current_date + 5, 'fim', current_date + 30))->>'id')::uuid;
  hj := (app.v39_vaq_save(c, jsonb_build_object('ministerioId', mi, 'titulo', 'Hoje', 'meta', 10, 'inicio', current_date, 'fim', current_date + 30))->>'id')::uuid;
  r := app.v39_vaq_painel(c, mi);
  if not exists (select 1 from jsonb_array_elements(r->'vaquinhas') x where x->>'id' = fut::text and (x->>'podeExcluir')::boolean)
     or not exists (select 1 from jsonb_array_elements(r->'vaquinhas') x where x->>'id' = hj::text and not (x->>'podeExcluir')::boolean) then raise exception 'FALHOU T1 %', r; end if;
  ok := ok||'T1 so a futura pode excluir; ';

  perform set_config('request.jwt.claims', json_build_object('sub', vol, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', vol::text, true);
  begin perform app.v39_vaq_cancelar(c, fut, ''); raise exception 'FALHOU T2';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  ok := ok||'T2 voluntario nao exclui; ';

  perform set_config('request.jwt.claims', json_build_object('sub', lid, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', lid::text, true);
  if not (app.v39_vaq_cancelar(c, fut, '')->>'excluida')::boolean then raise exception 'FALHOU T3'; end if;
  begin perform app.v39_vaq_cancelar(c, hj, ''); raise exception 'FALHOU T4';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if (app.v39_vaq_cancelar(c, hj, 'mudou o plano')->>'excluida')::boolean then raise exception 'FALHOU T4b'; end if;
  r := app.v39_vaq_painel(c, mi);
  if exists (select 1 from jsonb_array_elements(r->'vaquinhas') x where x->>'id' = fut::text) then raise exception 'FALHOU T5'; end if;
  if not exists (select 1 from jsonb_array_elements(r->'vaquinhas') x where x->>'id' = hj::text and x->>'status' = 'cancelled') then raise exception 'FALHOU T5b'; end if;
  begin perform app.v39_vaq_baixa(c, jsonb_build_object('vaqId', fut, 'pessoaId', pes_vol, 'valor', 5, 'forma', 'pix', 'chave', 'z')); raise exception 'FALHOU T6';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  reset role;
  select count(*) into n from app.v39_vaq where id = fut and deleted_at is not null and status = 'cancelled';
  if n <> 1 then raise exception 'FALHOU T7'; end if;
  ok := ok||'T3-7 futura some e fica no banco; iniciada exige motivo e continua visivel ao lider; ';
  raise exception 'TESTE VAQ_2 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
