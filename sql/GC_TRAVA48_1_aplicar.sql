-- GC_TRAVA48_1 · encontro do GC trava em 48h; reabrem também o pastor e o supervisor do setor (Diogo, 28/12/2026).
-- Culto/evento não muda (24h; só Master ou Pastor Presidente). Cada trecho é conferido antes de trocar.
-- APLICADO em 28/12/2026 (conector Supabase, com autorizacao do Diogo).
begin;

create or replace function private.v39_pode_reabrir(p_church_id uuid, p_tipo text, p_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select private.has_active_profile_in_church(p_church_id, array['master'])
      or private.v39_pastor_presidente(app.current_user_account_id(), p_church_id)
      or (p_tipo = 'gc' and exists (
            select 1 from app.growth_group_meetings m
             where m.id = p_id and m.church_id = p_church_id
               and (private.has_active_profile_in_church(p_church_id, array['pastor'])
                    or private.v39_gc_supervisor_can(m.growth_group_id))))
$f$;
revoke all on function private.v39_pode_reabrir(uuid, text, uuid) from public;

do $p$
begin
  declare x record; d text;
  begin
    for x in select * from (values
      ('private.v39_trava_gc(app.growth_group_meetings)', 'interval ''24 hours''', 'interval ''48 hours'''),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', 'if not private.has_active_profile_in_church(p_church_id, array[''master'']) and not private.v39_pastor_presidente(v_me, p_church_id) then', 'if not private.v39_pode_reabrir(p_church_id, p_tipo, p_id) then'),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', '''So master ou pastor presidente reabre''', '''Sem permissao para reabrir este registro'''),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', m.reopened_at))', '''reabertoEm'', m.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''gc'', m.id)))'),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', e.reopened_at))', '''reabertoEm'', e.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''evento'', e.id)))'),
      ('private.v39_trava_guard_gc_meeting()', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.''', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.''', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 24h: edicao travada.''', '''Encontro encerrado ha mais de 48h: edicao travada.''')) v(fn, antes, depois)
    loop
      d := pg_get_functiondef(x.fn::regprocedure);
      if (length(d) - length(replace(d, x.antes, ''))) <> length(x.antes) then
        raise exception 'Trecho nao encontrado (ou repetido) em %: %', x.fn, x.antes;
      end if;
      execute replace(d, x.antes, x.depois);
    end loop;
  end;
end
$p$;

commit;
