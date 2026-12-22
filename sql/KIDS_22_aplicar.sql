-- KIDS_22: aviso por WhatsApp para renovar autorizacao/foto do Kids (30 dias antes do vencimento ou ja vencida).
-- So envia se a igreja deixar "Kids: renovar cadastro" em automatico no modulo Mensagens. Uma vez por vencimento.
insert into app.atend_automation_catalog (code, name, description, source_module, default_template, default_frequency, default_lead_hours, min_interval_hours, sort_order, modes_allowed, default_mode, trigger_kind, manual_where, default_send_hour, variables)
select 'kids_renovar', 'Kids: renovar autorização e foto', 'Pede ao responsável que atualize o cadastro na próxima vinda.', c.source_module,
       'Olá, {nome}! No cadastro do Kids de {crianca}: {itens} ({situacao}). Na próxima vinda, chegue alguns minutos antes para atualizar. Sem a atualização, a entrada fica travada.',
       'once', 0, 24, 63, array['manual','automatic'], 'manual', 'date', 'Kids › Crianças', 10, array['nome','crianca','itens','situacao']
  from app.atend_automation_catalog c where c.code = 'kids_escala'
on conflict (code) do nothing;

create or replace function private.kids_renovar_candidatos(p_church uuid, p_hoje date, p_tz text)
returns table(pessoa uuid, ref text, vars jsonb) language sql stable security definer set search_path to 'pg_catalog','app','private' as $f$
  with criancas as (
    select distinct on (m.person_id) m.person_id as kid, m.family_id,
           coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1)) as nome
      from app.family_members m join app.families f on f.id = m.family_id and f.status = 'active' join app.people p on p.id = m.person_id
     where m.church_id = p_church and m.status = 'active' and m.role = 'crianca'
       and (m.created_at > now() - interval '12 months' or exists (select 1 from app.kids_checkins k where k.church_id = p_church and k.child_person_id = m.person_id and k.checked_in_at > now() - interval '12 months'))
     order by m.person_id, m.created_at),
  pessoas as (
    select c.kid, c.family_id, c.kid as pid, ' da criança'::text as quem from criancas c
    union all
    select c.kid, c.family_id, r.person_id, ' de ' || coalesce(nullif(btrim(p.preferred_name), ''), split_part(p.full_name, ' ', 1))
      from criancas c join app.family_members r on r.family_id = c.family_id and r.status = 'active' and r.role = 'responsavel' join app.people p on p.id = r.person_id),
  itens as (
    select x.kid, 'autorização' || x.quem as item, ((co.granted_at + interval '12 months') at time zone p_tz)::date as vence
      from pessoas x join app.person_consents co on co.person_id = x.pid and co.church_id = p_church and co.status = 'granted'
      join app.processing_purposes pp on pp.id = co.purpose_id and pp.code = 'kids_care'
    union all
    select x.kid, 'foto' || x.quem, ((fi.created_at + interval '12 months') at time zone p_tz)::date
      from pessoas x join app.people p on p.id = x.pid join app.files fi on fi.id = p.photo_file_id),
  devidos as (
    select kid, string_agg(item, ', ' order by vence, item) as lista, min(vence) as vence from itens where vence <= p_hoje + 30 group by kid)
  select resp.person_id, 'kren:' || d.kid || ':' || d.vence,
         jsonb_build_object('crianca', c.nome, 'itens', d.lista, 'situacao', case when d.vence <= p_hoje then 'venceu em ' else 'vence em ' end || to_char(d.vence, 'DD/MM/YYYY'))
    from devidos d join criancas c on c.kid = d.kid
    cross join lateral (select r.person_id from app.family_members r where r.family_id = c.family_id and r.status = 'active' and r.role = 'responsavel' and private.v39_kids_whatsapp(r.person_id) is not null
                         order by r.is_primary_contact desc, r.created_at limit 1) resp
$f$;
revoke all on function private.kids_renovar_candidatos(uuid, date, text) from public, anon, authenticated;

do $p$
declare d text := pg_get_functiondef('private.atend_dispatch_candidates(app.atend_automations)'::regprocedure); a text := 'elsif a.action_code = ''escala_lembrete'' then';
begin
  if strpos(d, 'kids_renovar') > 0 then return; end if;
  if strpos(d, a) = 0 then raise exception 'KIDS_22: trecho nao encontrado em atend_dispatch_candidates'; end if;
  execute replace(d, a, 'elsif a.action_code = ''kids_renovar'' then   -- KIDS_22
        return query select k.pessoa, k.ref, k.vars, null::timestamptz from private.kids_renovar_candidatos(a.church_id, v_today, v_tz) k
         where extract(hour from v_now_local) >= v_hour;
      ' || a);
end $p$;
