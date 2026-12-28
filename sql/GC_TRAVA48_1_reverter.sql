-- REVERTE o GC_TRAVA48_1.
begin;

do $p$
begin
  declare x record; d text;
  begin
    for x in select * from (values
      ('private.v39_trava_gc(app.growth_group_meetings)', 'interval ''48 hours''', 'interval ''24 hours'''),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', 'if not private.v39_pode_reabrir(p_church_id, p_tipo, p_id) then', 'if not private.has_active_profile_in_church(p_church_id, array[''master'']) and not private.v39_pastor_presidente(v_me, p_church_id) then'),
      ('app.v39_registro_reabrir(uuid,text,uuid,text)', '''Sem permissao para reabrir este registro''', '''So master ou pastor presidente reabre'''),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', m.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''gc'', m.id)))', '''reabertoEm'', m.reopened_at))'),
      ('app.v39_registro_travas(uuid,text,uuid[])', '''reabertoEm'', e.reopened_at, ''podeReabrir'', private.v39_pode_reabrir(p_church_id, ''evento'', e.id)))', '''reabertoEm'', e.reopened_at))'),
      ('private.v39_trava_guard_gc_meeting()', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.''', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 48h: edicao travada. Peça ao supervisor do setor ou ao pastor para reabrir.''', '''Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.'''),
      ('private.v39_trava_guard_gc_child()', '''Encontro encerrado ha mais de 48h: edicao travada.''', '''Encontro encerrado ha mais de 24h: edicao travada.''')) v(fn, antes, depois)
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

drop function private.v39_pode_reabrir(uuid, text, uuid);

commit;
