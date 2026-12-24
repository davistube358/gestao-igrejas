-- ESCALA_RESUMO_1: numeros do resumo na aba Escala (musicas, comentarios e cores da roupa por culto). So leitura.
create or replace function app.v39_min_schedule_extras(p_church_id uuid, p_ministry_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $function$
declare m app.ministries;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  return coalesce((
    select jsonb_agg(jsonb_build_object('eventoId', e.id,
             'musicas', (select count(*) from app.ministry_event_songs s where s.event_id = e.id and s.ministry_id = m.id and s.status = 'active'),
             'comentarios', (select count(*) from app.ministry_event_comments c where c.event_id = e.id and c.ministry_id = m.id and c.removed_at is null),
             'paleta', d.palette_name, 'cores', coalesce(to_jsonb(d.palette_colors), '[]'::jsonb)))
      from app.church_events e
      left join app.ministry_event_details d on d.event_id = e.id and d.ministry_id = m.id
     where e.church_id = p_church_id and e.ministry_id = m.id and e.status <> 'cancelled'
       and e.starts_at > now() - interval '30 days' and e.starts_at < now() + interval '180 days'), '[]'::jsonb);
end $function$;
revoke all on function app.v39_min_schedule_extras(uuid, uuid) from public, anon;
grant execute on function app.v39_min_schedule_extras(uuid, uuid) to authenticated;
