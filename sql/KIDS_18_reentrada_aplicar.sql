-- KIDS_18_aplicar: criança já retirada pode entrar de novo. Rode só depois do teste. Corpo idêntico ao do teste.
begin;
do $a$
declare d text; t record;
begin
  if exists (select 1 from pg_indexes where schemaname = 'app' and indexname = 'kids_checkins_open_unique_idx' and indexdef like '%= ''present''%') then raise exception 'KIDS_18 já está aplicado'; end if;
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
end $a$;
commit;
