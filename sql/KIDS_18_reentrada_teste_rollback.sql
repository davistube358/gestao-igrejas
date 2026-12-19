-- KIDS_18_teste_rollback: aplica o corpo, dá a entrada de novo como um usuário real e desfaz tudo.
do $t$
declare d text; t record; k app.kids_checkins; v_uid uuid; v_r jsonb; v_b jsonb; v_msg text; v_att text;
begin
  -- ===== KIDS_18 · corpo: depois da retirada a criança pode entrar de novo no mesmo evento =====
  drop index app.kids_checkins_open_unique_idx;
  create unique index kids_checkins_open_unique_idx on app.kids_checkins (event_id, child_person_id) where (status = 'present');
  for t in select * from (values
     ('app.v39_kids_checkin', 'child_person_id = v_ch and status <> ''cancelled'')', 'child_person_id = v_ch and status = ''present'')'),
     ('app.v39_kids_board', '''visitantes'', (select count(*)', '''visitantes'', (select count(distinct c.child_person_id)'),
     ('app.v39_kids_culto_counts', 'count(*) filter (where c.status <> ''cancelled'')', 'count(distinct c.child_person_id) filter (where c.status <> ''cancelled'')'),
     ('app.v39_kids_culto_counts', 'count(*) filter (where c.status <> ''cancelled'' and', 'count(distinct c.child_person_id) filter (where c.status <> ''cancelled'' and'),
     ('app.v39_kids_checkin_cancel', 'where event_id = c.event_id and person_id = c.child_person_id;', 'where event_id = c.event_id and person_id = c.child_person_id and not exists (select 1 from app.kids_checkins k2 where k2.event_id = c.event_id and k2.child_person_id = c.child_person_id and k2.status <> ''cancelled'');')
  ) x(f, a, b) loop
    d := pg_get_functiondef(t.f::regproc);
    if (length(d) - length(replace(d, t.a, ''))) / length(t.a) <> 1 then raise exception 'KIDS_18: trecho mudou em %', t.f; end if;
    execute replace(d, t.a, t.b);
  end loop;

  select c.* into k from app.kids_checkins c where c.status = 'picked_up' and c.checked_in_at > now() - interval '1 day'
     and not exists (select 1 from app.kids_checkins z where z.event_id = c.event_id and z.child_person_id = c.child_person_id and z.status = 'present')
     order by c.picked_up_at desc limit 1;
  if k.id is null then raise exception 'FALHOU T0'; end if;
  select auth_user_id into v_uid from app.user_accounts where id = k.checked_in_by_user_account_id;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  v_b := app.v39_kids_board(k.church_id, k.ministry_id, k.event_id);
  v_r := app.v39_kids_checkin(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'eventoId', k.event_id, 'criancaId', k.child_person_id, 'trazidoPorId', k.brought_by_person_id));
  if (app.v39_kids_board(k.church_id, k.ministry_id, k.event_id)->>'visitantes') <> (v_b->>'visitantes') then raise exception 'FALHOU T2: visitante contado em dobro'; end if;
  begin
    perform app.v39_kids_checkin(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'eventoId', k.event_id, 'criancaId', k.child_person_id, 'trazidoPorId', k.brought_by_person_id));
    raise exception 'FALHOU T3: entrou duas vezes';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; v_msg := sqlerrm; end;
  perform app.v39_kids_checkin_cancel(k.church_id, jsonb_build_object('ministerioId', k.ministry_id, 'checkinId', v_r->>'id', 'motivo', 'teste'));
  select attendance_status into v_att from app.church_event_participants where event_id = k.event_id and person_id = k.child_person_id;
  if v_att is distinct from 'present' then raise exception 'FALHOU T4: presença apagada (%)', v_att; end if;
  perform app.v39_kids_culto_counts(k.church_id);
  raise exception 'TESTE KIDS_18 CONCLUIDO (nada foi gravado): OK reentrada=% segunda=[%]', v_r->>'ok', v_msg;
end $t$;
