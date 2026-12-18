-- CONFIRMA_2_aplicar (rode só depois do teste com rollback)
-- CONFIRMA_2: a equipe só CONFIRMA a presença de alguém (nunca recusa nem põe provisório pela pessoa),
-- com motivo opcional, e o quadro mostra quem confirmou à mão. Nada é apagado: o histórico guarda quem, quando e a nota.
alter table app.event_rsvp_history add column if not exists note text;

create or replace function app.event_rsvp_confirm(p_church_id uuid, p_origem text, p_id uuid, p_person_id uuid, p_nota text default null) returns jsonb
 language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); v_r jsonb; v_rsvp uuid;
  begin
    perform private.evmsg_source(p_church_id, p_origem, p_id);
    if not exists (select 1 from app.church_people cp where cp.person_id = p_person_id and cp.church_id = p_church_id and cp.ended_at is null) then
      perform app.raise_domain_error('PEOPLE_INVALID', 'Pessoa fora desta igreja'); end if;
    v_r := private.rsvp_record(p_church_id, p_origem, p_id, p_person_id, 'yes', 'team', null, v_me);
    if (v_r->>'mudou')::boolean then
      select r.id into v_rsvp from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = p_person_id;
      update app.event_rsvp_history set note = nullif(left(btrim(coalesce(p_nota, '')), 300), '')
       where id = (select max(h.id) from app.event_rsvp_history h where h.rsvp_id = v_rsvp);
    end if;
    return v_r;
  end $f$;
revoke all on function app.event_rsvp_confirm(uuid, text, uuid, uuid, text) from public, anon;
grant execute on function app.event_rsvp_confirm(uuid, text, uuid, uuid, text) to authenticated;
-- a rota antiga deixava a equipe marcar Recusado/Provisório pela pessoa: fecha
revoke execute on function app.event_rsvp_set(uuid, text, uuid, uuid, text) from authenticated;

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
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at,
                         'porNome', case when r.channel = 'team' then (select coalesce(nullif(btrim(pp.preferred_name), ''), pp.full_name) from app.user_accounts ua join app.people pp on pp.id = ua.person_id where ua.id = r.recorded_by_user_account_id) end,
                         'nota', case when r.channel = 'team' then (select h.note from app.event_rsvp_history h where h.rsvp_id = r.id order by h.id desc limit 1) end,
                         'convidado', exists (select 1 from app.event_invitees i where i.source_type = p_origem and i.source_id = p_id and i.person_id = r.person_id and i.status = 'active')) order by p.full_name)
                       from app.event_rsvps r join app.people p on p.id = r.person_id where r.source_type = p_origem and r.source_id = p_id), '[]'::jsonb),
      'semResposta', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', x.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name), 'convidado', x.conv) order by p.full_name)
                       from (select person_id, bool_or(conv) conv from (
                               select distinct br.person_id, false conv from app.atend_broadcast_recipients br where br.broadcast_id = v_b and br.result = 'enfileirada'
                               union all
                               select i.person_id, true from app.event_invitees i where i.source_type = p_origem and i.source_id = p_id and i.status = 'active') u
                             where person_id is not null group by person_id) x
                       join app.people p on p.id = x.person_id
                      where not exists (select 1 from app.event_rsvps r where r.source_type = p_origem and r.source_id = p_id and r.person_id = x.person_id)), '[]'::jsonb),
      'convidados', coalesce((select jsonb_agg(jsonb_build_object('pessoaId', i.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
                         'resposta', r.answer, 'canal', r.channel, 'quando', r.answered_at, 'desde', i.created_at) order by p.full_name)
                       from app.event_invitees i join app.people p on p.id = i.person_id
                       left join app.event_rsvps r on r.source_type = i.source_type and r.source_id = i.source_id and r.person_id = i.person_id
                      where i.source_type = p_origem and i.source_id = p_id and i.status = 'active'), '[]'::jsonb));
  end $f$;
