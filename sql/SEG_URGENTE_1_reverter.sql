-- Volta o que o SEG_URGENTE_1 mudou.
begin;

do $p$
declare r record; v text;
begin
  for r in select p.oid, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'app' and p.proname in ('list_people', 'search_people') loop
    v := pg_get_functiondef(r.oid);
    if (length(v) - length(replace(v, '(app.has_permission(''people.view'', p_church_id, ''church'', p_church_id) and private.v39_pessoas_ver_base(p_church_id))', ''))) <> length('(app.has_permission(''people.view'', p_church_id, ''church'', p_church_id) and private.v39_pessoas_ver_base(p_church_id))') then
      raise exception 'SEG_URGENTE_1: trecho nao encontrado (ou repetido) em %', r.proname;
    end if;
    execute replace(v, '(app.has_permission(''people.view'', p_church_id, ''church'', p_church_id) and private.v39_pessoas_ver_base(p_church_id))', 'app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)');
  end loop;
end
$p$;

grant execute on function app.v39_queue_outbound_messages(uuid, text, text, text, jsonb, text, uuid) to authenticated;
grant execute on function app.v39_mark_outbound_batch(uuid, uuid, text, text, text) to authenticated;
drop function private.v39_pessoas_ver_base(uuid);

commit;
