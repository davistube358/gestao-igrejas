-- SYNC_LOTE_1: app.v39_gc_sync, leitura em lote dos encontros dos GCs (so leitura). Rodar antes o _teste_rollback.
do $a$
begin
  create or replace function app.v39_gc_sync(p_gc_ids uuid[]) returns jsonb
  language plpgsql stable security invoker set search_path to 'pg_catalog', 'app' as $f$
  declare v_gc uuid; v_m jsonb; v_det jsonb; v_enc jsonb; v_esc jsonb; v_out jsonb := '[]'::jsonb;
  begin
    /* SYNC-LOTE-1: so junta as leituras que o app ja fazia uma a uma. Permissao e mascara LGPD continuam
       dentro de list_gc_meetings, get_gc_meeting e v39_gc_escalas (security invoker: nada a mais e liberado). */
    if app.current_user_account_id() is null then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if coalesce(cardinality(p_gc_ids), 0) > 20 then
      perform app.raise_domain_error('TOO_MANY_GCS', 'No maximo 20 GCs por chamada');
    end if;
    foreach v_gc in array coalesce(p_gc_ids, '{}'::uuid[]) loop
      begin
        v_enc := '[]'::jsonb;
        for v_m in select value from jsonb_array_elements(app.list_gc_meetings(v_gc, null, null) -> 'items') loop
          begin
            v_det := app.get_gc_meeting((v_m ->> 'id')::uuid);
            v_enc := v_enc || jsonb_build_array(v_det);
          exception when others then null;   -- como antes: encontro que nao abre fica de fora
          end;
        end loop;
        begin v_esc := app.v39_gc_escalas(v_gc);
        exception when others then v_esc := null;   -- como antes: sem escala, o app mantem a do aparelho
        end;
        v_out := v_out || jsonb_build_array(jsonb_build_object('gcId', v_gc, 'meetings', v_enc, 'escalas', v_esc));
      exception when others then
        v_out := v_out || jsonb_build_array(jsonb_build_object('gcId', v_gc, 'erro', true));
      end;
    end loop;
    return v_out;
  end $f$;

  revoke all on function app.v39_gc_sync(uuid[]) from public, anon;
  grant execute on function app.v39_gc_sync(uuid[]) to authenticated;
end
$a$;
notify pgrst, 'reload schema';
