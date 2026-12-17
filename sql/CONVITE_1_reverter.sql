-- CONVITE_1_reverter: desfaz o CONVITE_1 (convidados do culto/evento).
-- ATENÇÃO: apaga a tabela app.event_invitees. Só rode se ainda não houver convidados de verdade
-- (o bloco aborta se houver algum convidado gravado).
begin;
do $c$ begin
  if exists (select 1 from app.event_invitees) then raise exception 'CONVITE_1_reverter: ja existem convidados gravados; nada foi desfeito'; end if;
end $c$;
drop function app.event_my_invites(uuid);
drop function app.event_invitees_save(uuid, jsonb);
drop function private.convite_fim(text, uuid);
create or replace function app.event_rsvp_list(p_church_id uuid, p_origem text, p_id uuid) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); c app.event_rsvp_configs; v_b uuid;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    select * into c from app.event_rsvp_configs where source_type = p_origem and source_id = p_id and church_id = p_church_id;
    select m.broadcast_id into v_b from app.church_event_messages m where m.source_type = p_origem and m.source_id = p_id and m.church_id = p_church_id;
    return jsonb_build_object('ativo', coalesce(c.enabled, false), 'canais', coalesce(to_jsonb(c.channels), '[]'::jsonb),
      'respostas', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', r.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at) order by p.full_name)
                       from app.event_rsvps r join app.people p on p.id = r.person_id where r.source_type = p_origem and r.source_id = p_id), '[]'::jsonb),
      'semResposta', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name)) order by p.full_name)
                       from (select distinct br.person_id from app.atend_broadcast_recipients br where br.broadcast_id = v_b and br.result = 'enfileirada') x
                       join app.people p on p.id = x.person_id
                      where not exists (select 1 from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = x.person_id)), '[]'::jsonb));
  end $f$;
revoke all on function app.event_rsvp_list(uuid, text, uuid) from public, anon;
grant execute on function app.event_rsvp_list(uuid, text, uuid) to authenticated;
drop table app.event_invitees;
commit;
