-- CONVITE_2_aplicar: convidar por grupo/público na Agenda. Rodar SÓ depois do CONVITE_2_teste_rollback passar e com aprovação do Diogo.
begin;
do $c$ begin
  if to_regprocedure('app.event_audience_people(uuid,text,uuid)') is not null then raise exception 'CONVITE_2 ja esta aplicado'; end if;
end $c$;
-- Agenda: pessoas de um público (grupo de envio, GC, ministério, membros, todos, visitantes) para incluir como convidados de uma vez.
-- Mesma regra de público dos comunicados (private.atend_broadcast_people). Só leitura; quem usa é quem administra cultos e eventos.
create function app.event_audience_people(p_church_id uuid, p_audience text, p_ref uuid default null) returns jsonb
 language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  declare v_me uuid := private.evmsg_need(p_church_id); v jsonb;
  begin
    if p_audience is null or p_audience not in ('all','members','visitors','gc','ministry','group') then
      perform app.raise_domain_error('AUDIENCE_INVALID', 'Publico invalido'); end if;
    perform private.atend_broadcast_check_audience(p_church_id, p_audience, p_ref, null::uuid[]);
    select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name)) order by p.full_name), '[]'::jsonb)
      into v from private.atend_broadcast_people(p_church_id, p_audience, p_ref, null::uuid[]) x(pid) join app.people p on p.id = x.pid;
    if jsonb_array_length(v) > 500 then perform app.raise_domain_error('INVITE_TOO_MANY', 'No maximo 500 pessoas por vez'); end if;
    return jsonb_build_object('pessoas', v);
  end $f$;
revoke all on function app.event_audience_people(uuid, text, uuid) from public, anon;
grant execute on function app.event_audience_people(uuid, text, uuid) to authenticated;
commit;
select to_regprocedure('app.event_audience_people(uuid,text,uuid)') is not null as ok;
