-- MIN_SALAS_1: REVERTER (volta às definições anteriores)
begin;
drop function if exists app.v39_min_locations(uuid, uuid);
create or replace function app.v39_kids_rooms(p_church_id uuid, p_ministry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries := private.v39_kids_need(p_church_id, p_ministry_id, 'ministries.view');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'nome', r.name, 'unidade', r.age_unit, 'idadeMin', r.min_age, 'idadeMax', r.max_age,
                                                       'genero', r.gender, 'capacidade', r.capacity, 'ordem', r.sort_order, 'status', r.status,
                                                       'motivoInativacao', r.inactivation_reason, 'localId', r.location_id, 'localNome', (select l.name from app.church_locations l where l.id = r.location_id)) order by (r.status = 'active') desc, r.sort_order, r.name)
                     from app.kids_rooms r where r.ministry_id = p_ministry_id and r.church_id = p_church_id), '[]'::jsonb);
end $f$;

create or replace function app.v39_min_event_extra(p_church_id uuid, p_ministry_id uuid, p_event_id uuid) returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
declare m app.ministries; e app.church_events; v_pes uuid := private.v39_min_esc_me(); v_edit boolean;
begin
  m := private.v39_min_esc_need(p_church_id, p_ministry_id, 'volunteer');
  e := private.v39_min_ev(p_church_id, m.id, p_event_id);
  v_edit := private.v39_min_role(p_church_id, m.id) in ('admin', 'leader');
  return jsonb_build_object(
    'podeEditar', v_edit, 'usaRepertorio', m.uses_repertoire,
    'musicas', coalesce((
      select jsonb_agg(jsonb_build_object('id', es.id, 'musicaId', s.id, 'nome', s.title, 'artista', s.artist, 'classificacao', s.classification, 'album', s.album, 'capa', s.cover_url,
               'tom', coalesce(es.key_event, s.key_alt, s.key_original), 'tomOriginal', s.key_original, 'bpm', s.bpm, 'duracao', s.duration_seconds,
               'letra', s.link_lyrics, 'cifra', s.link_chords, 'audio', s.link_audio, 'video', s.link_video,
               'pessoaId', es.leader_person_id, 'pessoa', case when es.leader_person_id is not null then private.v39_min_nome(es.leader_person_id) end)
             order by es.position, es.created_at)
        from app.ministry_event_songs es join app.ministry_songs s on s.id = es.song_id
       where es.event_id = e.id and es.ministry_id = m.id and es.status = 'active'), '[]'::jsonb),
    'comentarios', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'nome', private.v39_min_nome(c.person_id), 'texto', c.body, 'em', c.created_at,
               'meu', coalesce(c.person_id = v_pes, false)) order by c.created_at)
        from app.ministry_event_comments c where c.event_id = e.id and c.ministry_id = m.id and c.removed_at is null), '[]'::jsonb),
    'info', (select jsonb_build_object('paleta', d.palette_name, 'cores', d.palette_colors, 'orientacoes', d.guidance, 'chegada', d.arrival_note)
               from app.ministry_event_details d where d.event_id = e.id and d.ministry_id = m.id),
    'local', (select jsonb_build_object('id', l.id, 'nome', l.name, 'orientacoes', n.guidance)
                from app.church_locations l left join app.ministry_location_notes n on n.location_id = l.id and n.ministry_id = m.id
               where l.id = e.location_id and l.church_id = p_church_id),
    'salas', case when m.kind = 'kids' then coalesce((
      select jsonb_agg(jsonb_build_object('salaId', r.id, 'nome', er.name, 'orientacoes', r.guidance) order by er.sort_order, er.name)
        from app.kids_event_rooms er join app.kids_rooms r on r.id = er.room_id
       where er.event_id = e.id and er.status <> 'closed' and r.ministry_id = m.id), '[]'::jsonb) end,
    'historico', coalesce((
      select jsonb_agg(x.j order by x.occurred_at desc) from (
        select l.occurred_at, jsonb_build_object('em', l.occurred_at, 'acao', l.action, 'detalhe', l.detail,
                 'por', (select private.v39_min_nome(ua.person_id) from app.user_accounts ua where ua.id = l.by_user_account_id)) j
          from app.ministry_event_log l where l.event_id = e.id and l.ministry_id = m.id
         order by l.occurred_at desc limit 50) x), '[]'::jsonb));
end $f$;


notify pgrst, 'reload schema';
commit;
