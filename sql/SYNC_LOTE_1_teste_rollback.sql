-- SYNC_LOTE_1 teste: cria a funcao, compara com as chamadas uma a uma e desfaz tudo (raise no final).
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
do $t$
declare v_au text; v_ids uuid[]; v_lote uuid[]; v_r text; v_x jsonb; v_g jsonb; v_old jsonb; v_det jsonb; v_m jsonb; v_t timestamptz;
        v_ms numeric; v_max numeric := 0; v_tot numeric := 0; v_gcs int := 0; v_enc int := 0; v_i int := 0;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 200); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;

  if has_function_privilege('anon', 'app.v39_gc_sync(uuid[])', 'execute') then raise exception 'FALHOU T1 (anon executa)'; end if;

  /* usuario Master da igreja com mais GCs (o pior caso) */
  select ua.auth_user_id::text, t.church_id into v_au, v_r from
    (select church_id, count(*) n from app.growth_groups where status <> 'closed' group by church_id order by n desc limit 1) t
    join app.church_user_access cua on cua.church_id = t.church_id and cua.status = 'active'
    join app.user_accounts ua on ua.id = cua.user_account_id and ua.status = 'active' and ua.auth_user_id is not null
    join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
    join app.access_profiles ap on ap.id = upa.profile_id and ap.code = 'master' and ap.is_active
   limit 1;
  if v_au is null then raise exception 'FALHOU T0 (sem Master)'; end if;
  select array_agg(id) into v_ids from app.growth_groups where church_id = v_r::uuid and status <> 'closed';

  v_r := pg_temp.g_como('00000000-0000-0000-0000-000000000000', format('select app.v39_gc_sync(%L::uuid[])::text', v_ids[1:1]));
  if v_r not like 'X:%' then raise exception 'FALHOU T2 (sem conta leu)'; end if;

  v_r := pg_temp.g_como(v_au, format('select app.v39_gc_sync(%L::uuid[])::text', (select array_agg(gen_random_uuid()) from generate_series(1, 21))));
  if v_r not like 'X:%' then raise exception 'FALHOU T3 (mais de 20 aceito)'; end if;

  v_r := pg_temp.g_como(v_au, format('select app.v39_gc_sync(%L::uuid[])::text', array[gen_random_uuid()]));
  if v_r like 'X:%' or (v_r::jsonb -> 0 ->> 'erro') is distinct from 'true' then raise exception 'FALHOU T4 (GC inexistente): %', left(v_r, 200); end if;

  /* T5: lotes de 5 (como o app) iguais as chamadas uma a uma */
  while v_i * 5 < cardinality(v_ids) loop
    v_lote := v_ids[v_i * 5 + 1 : v_i * 5 + 5]; v_i := v_i + 1;
    v_t := clock_timestamp();
    v_r := pg_temp.g_como(v_au, format('select app.v39_gc_sync(%L::uuid[])::text', v_lote));
    v_ms := extract(epoch from clock_timestamp() - v_t) * 1000; v_max := greatest(v_max, v_ms); v_tot := v_tot + v_ms;
    if v_r like 'X:%' then raise exception 'FALHOU T5: %', v_r; end if;
    v_x := v_r::jsonb;
    if jsonb_array_length(v_x) <> cardinality(v_lote) then raise exception 'FALHOU T5 (quantidade de GCs)'; end if;
    for v_g in select value from jsonb_array_elements(v_x) loop
      v_gcs := v_gcs + 1;
      v_r := pg_temp.g_como(v_au, format('select app.list_gc_meetings(%L::uuid)::text', v_g ->> 'gcId'));
      if v_r like 'X:%' then
        if (v_g ->> 'erro') is distinct from 'true' then raise exception 'FALHOU T6 (lote abriu o que a lista nega)'; end if;
        continue;
      end if;
      v_old := v_r::jsonb -> 'items';
      if jsonb_array_length(v_old) <> jsonb_array_length(v_g -> 'meetings') then raise exception 'FALHOU T7 (quantidade de encontros)'; end if;
      for v_m in select value from jsonb_array_elements(v_old) loop
        v_r := pg_temp.g_como(v_au, format('select app.get_gc_meeting(%L::uuid)::text', v_m ->> 'id'));
        v_det := v_r::jsonb;
        if not exists (select 1 from jsonb_array_elements(v_g -> 'meetings') e where e.value = v_det) then raise exception 'FALHOU T8 (encontro diferente)'; end if;
        v_enc := v_enc + 1;
      end loop;
      v_r := pg_temp.g_como(v_au, format('select app.v39_gc_escalas(%L::uuid)::text', v_g ->> 'gcId'));
      if v_r::jsonb is distinct from v_g -> 'escalas' then raise exception 'FALHOU T9 (escala diferente)'; end if;
    end loop;
  end loop;

  raise exception 'TESTE SYNC_LOTE_1 CONCLUIDO (nada foi gravado): % GCs e % encontros iguais; % chamadas em lote, maior % ms, total % ms', v_gcs, v_enc, v_i, round(v_max), round(v_tot);
end
$t$;
