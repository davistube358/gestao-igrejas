-- Reverte GAB_6. As colunas excluded_* ficam (guardam o historico); agendas excluidas continuam inativas.
begin;
set local lock_timeout = '3s';
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda(uuid,date,date)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$and excluded_at is null and ((v_sched and not v_care) or id = any (v_mine))$o$, $n$and (v_sched or id = any (v_mine))$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_access(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$person_id = v_me and not removed and excluded_at is null order by$o$, $n$person_id = v_me and not removed order by$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_access'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$'Somente o dono altera a agenda'); end if;
    if g.excluded_at is not null then perform app.raise_domain_error('GAB_AGENDA_NOT_FOUND', 'Agenda excluida'); end if;$o$, $n$'Somente o dono altera a agenda'); end if;$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_agenda_save'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_panel(uuid,text)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$o$, $n$g.church_id = p_church_id and g.person_id = v_me$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_panel'; end if;
  execute d;
end $x$;
do $x$ declare d text := pg_get_functiondef('app.v39_gab_pending(uuid)'::regprocedure); a text; begin
  a := d; d := replace(d, $o$g.church_id = p_church_id and g.person_id = v_me and g.excluded_at is null$o$, $n$g.church_id = p_church_id and g.person_id = v_me$n$); if a = d then raise exception 'trecho nao encontrado em app.v39_gab_pending'; end if;
  execute d;
end $x$;
drop function if exists app.v39_gab_agenda_delete(uuid,uuid,text);
drop function if exists app.v39_gab_agenda_list(uuid);
notify pgrst, 'reload schema';
commit;
