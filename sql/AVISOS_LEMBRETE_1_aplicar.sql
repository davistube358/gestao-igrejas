-- AVISOS_LEMBRETE_1: aplicar depois do teste com rollback.
do $a$
declare v_fn regprocedure; d text; v_de text := 'n.notification_type <> ''kids_lembrete'''; v_para text := 'n.notification_type not in (''kids_lembrete'', ''min_lembrete'', ''agenda_lembrete'')';
begin
  /* AVISOS_LEMBRETE_1: lembretes com hora marcada ficam fora do e-mail e do WhatsApp (chegariam depois do evento). */
  foreach v_fn in array array['app.v39_email_avisos_claim(integer)'::regprocedure, 'private.wa_avisos_run()'::regprocedure] loop
    d := pg_get_functiondef(v_fn);
    if (length(d) - length(replace(d, v_de, ''))) / length(v_de) <> 1 then raise exception 'AVISOS_LEMBRETE_1: trecho nao encontrado em %', v_fn; end if;
    execute replace(d, v_de, v_para);
  end loop;
end $a$;
