-- CONFIRMA_2_teste_rollback: equipe só confirma (yes) com nota; quadro mostra quem confirmou.
-- Resultado esperado: ERROR: P0001: TESTE CONFIRMA_2 CONCLUIDO (nada foi gravado): T1 T2 T3 T4
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_au text; v_acc uuid; v_ev uuid; v_pes uuid; v_r text; v_j jsonb; v_res text := ''; x record; y jsonb;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  -- aplica o corpo (desfeito no fim)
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
  select e.id into v_ev from app.church_events e where e.church_id = v_ch order by e.starts_at desc limit 1;
  if v_ev is null then raise exception 'TESTE CONFIRMA_2: sem evento na igreja para testar'; end if;
  select cp.person_id into v_pes from app.church_people cp where cp.church_id = v_ch and cp.ended_at is null
     and cp.person_id not in (select person_id from app.event_rsvps where source_id = v_ev) limit 1;
  -- acha uma conta que a equipe do evento aceita
  for x in select ua.auth_user_id::text au, ua.id from app.user_accounts ua where ua.status = 'active' and ua.auth_user_id is not null and ua.person_id is not null loop
    v_r := pg_temp.g_como(x.au, format('select app.event_rsvp_list(%L, %L, %L)::text', v_ch, 'church_event', v_ev));
    if v_r not like 'X:%' then v_au := x.au; v_acc := x.id; exit; end if;
  end loop;
  if v_au is null then raise exception 'TESTE CONFIRMA_2: nenhuma conta da equipe achada'; end if;
  insert into app.event_rsvp_configs (church_id, source_type, source_id, enabled, channels) values (v_ch, 'church_event', v_ev, true, array['app'])
    on conflict (source_type, source_id) do update set enabled = true;
  -- T1 confirma com nota
  v_r := pg_temp.g_como(v_au, format('select app.event_rsvp_confirm(%L, %L, %L, %L, %L)::text', v_ch, 'church_event', v_ev, v_pes, 'ligou para mim'));
  if v_r like 'X:%' then raise exception 'T1 falhou: %', v_r; end if;
  v_res := v_res || 'T1 ';
  -- T2 quadro mostra quem confirmou e a nota
  v_j := pg_temp.g_como(v_au, format('select app.event_rsvp_list(%L, %L, %L)::text', v_ch, 'church_event', v_ev))::jsonb;
  select e into y from jsonb_array_elements(v_j->'respostas') e where e->>'pessoaId' = v_pes::text;
  if (y->>'resposta') is distinct from 'yes' or (y->>'canal') <> 'team' or coalesce(y->>'porNome', '') = '' or (y->>'nota') <> 'ligou para mim'
    then raise exception 'T2 falhou: %', y; end if;
  v_res := v_res || 'T2 ';
  -- T3 a rota antiga (que aceitava Recusado) está fechada
  v_r := pg_temp.g_como(v_au, format('select app.event_rsvp_set(%L, %L, %L, %L, %L)::text', v_ch, 'church_event', v_ev, v_pes, 'no'));
  if v_r not like 'X:%' then raise exception 'T3 falhou: event_rsvp_set ainda abre para a equipe'; end if;
  v_res := v_res || 'T3 ';
  -- T4 confirmar de novo não muda nem duplica histórico
  v_r := pg_temp.g_como(v_au, format('select app.event_rsvp_confirm(%L, %L, %L, %L, null)::text', v_ch, 'church_event', v_ev, v_pes));
  if v_r like 'X:%' or (select count(*) from app.event_rsvp_history h join app.event_rsvps r on r.id = h.rsvp_id where r.source_id = v_ev and r.person_id = v_pes) <> 1 then raise exception 'T4 falhou: %', v_r; end if;
  v_res := v_res || 'T4';
  raise exception 'TESTE CONFIRMA_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
