-- EVENTO_IMG_1: a pagina publica traz a imagem da mensagem do evento (so as marcadas para a igreja toda). Nao cria nem apaga dados.
-- TESTE: aplica o corpo, testa e termina em erro de proposito.
begin;
do $m$
declare d text; n text;
begin
  d := pg_get_functiondef('app.edge_public_page(text)'::regprocedure);
  if position('em.source_id = x.id' in d) = 0 then
    n := replace(d, '''local'', x.local) order by x.inicio)', '''local'', x.local, ''imagemPath'', (select em.image_path from app.church_event_messages em where em.church_id = c.id and em.source_type = ''church_event'' and em.source_id = x.id and em.audience = ''all'' and em.image_path is not null order by em.updated_at desc limit 1)) order by x.inicio)');
    if n = d then raise exception 'EVENTO_IMG_1: trecho dos eventos nao encontrado'; end if;
    execute n;
  end if;
end $m$;

do $t$
declare
  v_ch uuid := gen_random_uuid(); v_au uuid := gen_random_uuid(); v_p uuid; v_u uuid; v_c uuid; v_prof uuid; v_e1 uuid; v_e2 uuid; r jsonb; v_res text := '';
begin
  insert into app.churches (id, name, slug) values (v_ch, 'Igreja Teste EVI', 'teste-evi-' || left(v_ch::text, 8));
  select id into v_prof from app.access_profiles where code = 'master' and is_active;
  insert into auth.users (id, email) values (v_au, 'evi' || left(v_au::text, 8) || '@teste.invalid');
  insert into app.people (full_name) values ('Ficticio EVI') returning id into v_p;
  insert into app.user_accounts (auth_user_id, person_id, status, activated_at, username) values (v_au, v_p, 'active', now(), 'evi' || left(v_au::text, 8)) returning id into v_u;
  insert into app.church_user_access (church_id, user_account_id, status, started_at, approved_at, approved_by_user_account_id) values (v_ch, v_u, 'active', now() - interval '1 day', now() - interval '1 day', v_u) returning id into v_c;
  insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from) values (v_c, v_prof, true, now() - interval '1 day');
  insert into app.church_events (church_id, name, event_type, starts_at, status, visibility, created_by_user_account_id) values (v_ch, 'A todos EVI', 'Culto', now() + interval '2 days', 'planned', 'church', v_u) returning id into v_e1;
  insert into app.church_events (church_id, name, event_type, starts_at, status, visibility, created_by_user_account_id) values (v_ch, 'So membros EVI', 'Culto', now() + interval '3 days', 'planned', 'church', v_u) returning id into v_e2;
  insert into app.church_event_messages (church_id, source_type, source_id, body, image_path, audience, created_by_user_account_id, updated_by_user_account_id)
  values (v_ch, 'church_event', v_e1, 'a', v_ch || '/eventos/' || v_e1 || '/msg-1.jpg', 'all', v_u, v_u),
         (v_ch, 'church_event', v_e2, 'b', v_ch || '/eventos/' || v_e2 || '/msg-1.jpg', 'members', v_u, v_u);
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_au::text, true);
  perform app.v39_public_page_save(v_ch, '{"ativa":true}');
  r := app.edge_public_page('teste-evi-' || left(v_ch::text, 8));
  if jsonb_array_length(r->'eventos') <> 2 then raise exception 'FALHOU T0: %', r->'eventos'; end if;
  if r->'eventos'->0->>'imagemPath' not like v_ch || '/eventos/%' then raise exception 'FALHOU T1: %', r->'eventos'->0; end if;
  v_res := v_res || 'T1 imagem da mensagem para todos vai; ';
  if r->'eventos'->1->>'imagemPath' is not null then raise exception 'FALHOU T2'; end if;
  v_res := v_res || 'T2 imagem so de membros nao sai';
  raise exception 'TESTE EVENTO_IMG_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
