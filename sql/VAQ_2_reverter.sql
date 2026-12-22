-- Volta painel e cancelar ao VAQ_1. A coluna deleted_at fica (nada é apagado).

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
        'inicio', v.starts_on, 'fim', v.ends_on, 'pix', v.pix_key, 'status', v.status, 'motivo', v.cancel_reason,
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
      from app.v39_vaq v where v.church_id = p_church_id and v.ministry_id = p_ministry_id and (v_lid or v.status <> 'cancelled')), '[]'::jsonb),
    'pedidos', case when v_lid then coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'oQue', q.need, 'porque', q.reason, 'link', q.link,
        'valor', e.requested_amount, 'aprovado', e.approved_amount, 'status', e.status,
        'motivo', coalesce(case e.status when 'rejected' then e.rejection_reason when 'correction_requested' then e.correction_reason when 'cancelled' then e.cancellation_reason end, ''),
        'data', q.created_at) order by q.created_at desc)
      from app.v39_vaq_pedido q join app.financial_expenses e on e.id = q.expense_id
      where q.church_id = p_church_id and q.ministry_id = p_ministry_id), '[]'::jsonb) else '[]'::jsonb end);
end $f$;

create or replace function app.v39_vaq_cancelar(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','app','private' as $f$
declare v app.v39_vaq%rowtype;
begin
  select * into v from app.v39_vaq where id = p_id and church_id = p_church_id and status <> 'cancelled' for update;
  perform private.v39_vaq_lider(p_church_id, v.ministry_id);
  if exists (select 1 from app.v39_vaq_lanc where vaq_id = p_id and status = 'posted') then
    perform app.raise_domain_error('VAQ_HAS_MONEY', 'Já há valores recebidos: desfaça (devolva) antes de cancelar'); end if;
  update app.v39_vaq set status = 'cancelled', cancelled_at = now(), cancel_reason = private.v39_fin_reason(p_reason), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $f$;
