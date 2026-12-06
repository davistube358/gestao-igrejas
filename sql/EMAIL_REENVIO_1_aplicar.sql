-- EMAIL_REENVIO_1 — APLICAR (grava de verdade; rodar só DEPOIS de trocar o MAIL_FROM e com aprovação do Diogo)
-- Problema: desde 02/12/2026 todo e-mail "Seu acesso ao 2Gather foi liberado" falhou no Resend com
--   "HTTP 403: This API key is not authorized to send emails from 2gather.app.br": o segredo MAIL_FROM da Edge auth
--   usava o domínio principal; só o subdomínio envio.2gather.app.br é verificado no Resend.
-- Correção do remetente: trocar MAIL_FROM para "2Gather <nao-responda@envio.2gather.app.br>" (painel, feito pelo Diogo).
-- Este script: coloca de novo na fila o e-mail de quem ainda NÃO entrou no app depois de ter o acesso liberado.
--   * usa a RPC já existente app.v39_queue_outbound_messages (mesmo assunto e texto da mensagem que falhou);
--   * a linha que falhou fica como está (histórico); a nova sai na próxima liberação de acesso (despacharEmails);
--   * pula contas de teste, endereços de exemplo e quem já tem reenvio na fila;
--   * roda como o Diogo (master), que tem acesso à igreja.

do $t$
declare
  c_diogo constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  c_actor constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  v_m record; v_r jsonb; v_n int := 0; v_pul int := 0; v_fila int; v_log text := '';
begin
  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);
  if app.current_user_account_id() is distinct from c_actor then raise exception 'EMAIL_REENVIO_1: usuario simulado nao e o Diogo'; end if;

  for v_m in
    select o.*
      from app.outbound_messages o
      left join auth.users u on lower(u.email) = lower(o.recipient_address)
     where o.channel_type = 'email' and o.template_code = 'access_approved' and o.status = 'failed'
       and (u.last_sign_in_at is null or u.last_sign_in_at < o.queued_at)
     order by o.queued_at
  loop
    if coalesce(v_m.metadata->>'nome','') ilike 'teste%' or v_m.recipient_address ~* '@(exemplo|example)\.'
       or exists (select 1 from app.outbound_messages x where x.source_type = v_m.source_type and x.source_id = v_m.source_id
                    and x.id <> v_m.id and x.status in ('queued','processing','sent','delivered')) then
      v_pul := v_pul + 1; continue;
    end if;
    v_r := app.v39_queue_outbound_messages(v_m.church_id, 'email', v_m.subject, v_m.body,
             jsonb_build_array(jsonb_build_object('address', v_m.recipient_address, 'person_id', v_m.recipient_person_id)),
             v_m.source_type, v_m.source_id);
    v_n := v_n + (v_r->>'queued')::int;
  end loop;

  /* conferências */
  if v_n = 0 then raise exception 'C1 falhou: nada foi colocado na fila'; end if;
  select count(*) into v_fila from app.outbound_messages
   where channel_type = 'email' and status = 'queued' and source_type = 'access_request' and created_by_user_account_id = c_actor and queued_at >= now() - interval '1 minute';
  if v_fila <> v_n then raise exception 'C2 falhou: % na fila, esperado %', v_fila, v_n; end if;
  if exists (select 1 from app.outbound_messages where template_code = 'access_approved' and status <> 'failed') then
    raise exception 'C3 falhou: alguma mensagem antiga mudou de status'; end if;
  -- C4: rodar de novo não duplica
  v_log := v_n || ' na fila, ' || v_pul || ' pulados';
  for v_m in
    select o.* from app.outbound_messages o left join auth.users u on lower(u.email) = lower(o.recipient_address)
     where o.channel_type = 'email' and o.template_code = 'access_approved' and o.status = 'failed'
       and (u.last_sign_in_at is null or u.last_sign_in_at < o.queued_at)
       and not (coalesce(o.metadata->>'nome','') ilike 'teste%' or o.recipient_address ~* '@(exemplo|example)\.')
       and not exists (select 1 from app.outbound_messages x where x.source_type = o.source_type and x.source_id = o.source_id
                         and x.id <> o.id and x.status in ('queued','processing','sent','delivered'))
  loop raise exception 'C4 falhou: % ficaria duplicado', v_m.recipient_address; end loop;

  raise notice 'EMAIL_REENVIO_1 APLICADO: % (saem na proxima liberacao de acesso)', v_log;
end
$t$;
