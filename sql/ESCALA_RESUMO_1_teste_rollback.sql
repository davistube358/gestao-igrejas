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

do $t$
declare v_church uuid; v_min uuid; v_ev uuid; v_auth uuid; r jsonb; x jsonb; n_mus int; n_com int; v_err text;
begin
  select m.church_id, m.id, ua.auth_user_id, e.id into v_church, v_min, v_auth, v_ev
    from app.ministries m
    join app.ministry_memberships mm on mm.ministry_id = m.id and mm.status = 'active' and mm.membership_type not in ('leader','assistant','coordinator')
    join app.user_accounts ua on ua.person_id = mm.person_id and ua.status = 'active'
    join app.church_user_access c on c.user_account_id = ua.id and c.church_id = m.church_id and c.status = 'active'
    join app.church_events e on e.ministry_id = m.id and e.status in ('planned','open') and e.starts_at > now() and e.starts_at < now() + interval '150 days'
   where m.kind <> 'kids' and m.status = 'active' limit 1;
  if v_min is null then raise exception 'sem ministerio para o teste'; end if;
  insert into app.ministry_event_details (event_id, ministry_id, church_id, palette_name, palette_colors)
    values (v_ev, v_min, v_church, 'ZZ teste', array['#6B3FA0','#9B72CF'])
    on conflict (event_id, ministry_id) do update set palette_name = excluded.palette_name, palette_colors = excluded.palette_colors;
  select count(*) into n_mus from app.ministry_event_songs where event_id = v_ev and ministry_id = v_min and status = 'active';
  select count(*) into n_com from app.ministry_event_comments where event_id = v_ev and ministry_id = v_min and removed_at is null;
  perform set_config('request.jwt.claim.sub', v_auth::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := app.v39_min_schedule_extras(v_church, v_min);
  select y into x from jsonb_array_elements(r) y where y->>'eventoId' = v_ev::text;
  if x is null then raise exception 'T1 culto ausente'; end if;
  if (x->>'musicas')::int <> n_mus or (x->>'comentarios')::int <> n_com then raise exception 'T2 contagem errada: %', x; end if;
  if x->>'paleta' <> 'ZZ teste' or jsonb_array_length(x->'cores') <> 2 then raise exception 'T3 cores erradas: %', x; end if;
  -- T4 igreja que nao e a da pessoa: recusado
  v_err := null;
  begin perform app.v39_min_schedule_extras(gen_random_uuid(), v_min); exception when others then v_err := sqlerrm; end;
  if v_err is null then raise exception 'T4 aceitou outra igreja'; end if;
  reset role;
  if has_function_privilege('anon', 'app.v39_min_schedule_extras(uuid, uuid)', 'execute') then raise exception 'T5 anon pode executar'; end if;
  raise exception 'TESTE ESCALA_RESUMO_1 CONCLUIDO (nada foi gravado): T1-T5 ok';
end $t$;
