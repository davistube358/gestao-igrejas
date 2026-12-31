-- FIN_A02: aplicar (voltar atrás: FIN_A02_reverter.sql)
begin;
create table if not exists app.v39_a02_backup (fn text primary key, def text not null, created_at timestamptz not null default now());
alter table app.v39_a02_backup enable row level security;
revoke all on app.v39_a02_backup from public, anon, authenticated;
-- FIN_A02: a máscara LGPD passa a olhar só as pessoas restritas da igreja consultada.
-- Pessoa restrita sem vínculo com nenhuma igreja continua mascarada em todas. Igreja nula = todas.
create or replace function private.v39_lgpd_mascarar_ig(p_church uuid, p jsonb)
returns jsonb language plpgsql stable security definer set search_path = 'pg_catalog', 'app', 'private' as $f$
declare t text; r record;
begin
  if p is null or not exists (select 1 from app.people where status = 'restricted' and anonymized_at is null) then return p; end if;
  t := p::text;
  for r in
    select distinct s.n from app.people x
      cross join lateral (values (x.full_name), (x.preferred_name)) s(n)
     where x.status = 'restricted' and x.anonymized_at is null and length(btrim(coalesce(s.n, ''))) >= 3
       and (p_church is null
            or exists (select 1 from app.church_people c where c.person_id = x.id and c.church_id = p_church)
            or not exists (select 1 from app.church_people c where c.person_id = x.id))
     order by s.n
  loop
    t := replace(t, to_jsonb(r.n)::text, to_jsonb('Pessoa com tratamento restrito'::text)::text);
  end loop;
  return t::jsonb;
end $f$;
revoke all on function private.v39_lgpd_mascarar_ig(uuid, jsonb) from public, anon, authenticated;
do $troca$
declare r record; v_def text; v_ig text; v_n int := 0;
begin
  for r in select p.oid, p.proname, p.oid::regprocedure::text as sig from pg_proc p
            where p.pronamespace = 'app'::regnamespace and position('private.v39_lgpd_mascarar(' in p.prosrc) > 0 loop
    v_ig := case r.proname
      when 'get_gc_meeting' then '(select m.church_id from app.growth_group_meetings m where m.id = p_meeting_id)'
      when 'list_gc_meetings' then '(select g.church_id from app.growth_groups g where g.id = p_growth_group_id)'
      when 'get_growth_group' then '(select g.church_id from app.growth_groups g where g.id = p_growth_group_id)'
      else 'p_church_id' end;
    v_def := pg_get_functiondef(r.oid);
    insert into app.v39_a02_backup (fn, def) values (r.sig, v_def) on conflict (fn) do nothing;
    execute replace(v_def, 'private.v39_lgpd_mascarar(', 'private.v39_lgpd_mascarar_ig(' || v_ig || ', ');
    v_n := v_n + 1;
  end loop;
  if v_n <> 19 then raise exception 'FIN_A02: esperava 19 funcoes, achei %', v_n; end if;
end $troca$;
commit;
